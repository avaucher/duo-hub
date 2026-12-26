import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/local_store.dart';
import '../services/push_service.dart';
import '../services/version_gate.dart';

class DuoHubState {
  const DuoHubState({
    this.initialized = false,
    this.credentials,
    this.appVersion = '1.0.0',
    this.snapshot,
    this.pendingQueue = const [],
    this.isSyncing = false,
    this.isOffline = false,
    this.lastError,
    this.dismissedPatchBanner = false,
    this.downloadProgress,
    this.blockedVersion,
  });

  final bool initialized;
  final PairingCredentials? credentials;
  final String appVersion;
  final SyncSnapshot? snapshot;
  final List<PendingMutation> pendingQueue;
  final bool isSyncing;
  final bool isOffline;
  final String? lastError;
  final bool dismissedPatchBanner;
  final double? downloadProgress;
  final VersionCheckResult? blockedVersion;

  bool get isPaired => credentials != null;

  VersionCheckResult? get effectiveVersion {
    if (blockedVersion != null) return blockedVersion;
    if (snapshot == null) return null;
    return evaluateLocalVersionGate(
      currentVersion: appVersion,
      latestVersion: snapshot!.config.latestVersion,
      downloadUrl: snapshot!.version.downloadUrl.isNotEmpty
          ? snapshot!.version.downloadUrl
          : snapshot!.config.apkDownloadUrl,
    );
  }

  bool get isUpdateBlocked => effectiveVersion?.status == VersionGateStatus.updateRequired;

  bool get showPatchBanner =>
      !dismissedPatchBanner && effectiveVersion?.status == VersionGateStatus.updateAvailable;

  DuoHubState copyWith({
    bool? initialized,
    PairingCredentials? credentials,
    bool clearCredentials = false,
    String? appVersion,
    SyncSnapshot? snapshot,
    bool clearSnapshot = false,
    List<PendingMutation>? pendingQueue,
    bool? isSyncing,
    bool? isOffline,
    String? lastError,
    bool clearError = false,
    bool? dismissedPatchBanner,
    double? downloadProgress,
    bool clearDownloadProgress = false,
    VersionCheckResult? blockedVersion,
    bool clearBlockedVersion = false,
  }) {
    return DuoHubState(
      initialized: initialized ?? this.initialized,
      credentials: clearCredentials ? null : (credentials ?? this.credentials),
      appVersion: appVersion ?? this.appVersion,
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      pendingQueue: pendingQueue ?? this.pendingQueue,
      isSyncing: isSyncing ?? this.isSyncing,
      isOffline: isOffline ?? this.isOffline,
      lastError: clearError ? null : (lastError ?? this.lastError),
      dismissedPatchBanner: dismissedPatchBanner ?? this.dismissedPatchBanner,
      downloadProgress:
          clearDownloadProgress ? null : (downloadProgress ?? this.downloadProgress),
      blockedVersion: clearBlockedVersion ? null : (blockedVersion ?? this.blockedVersion),
    );
  }
}

final localStoreProvider = Provider<LocalStore>((ref) => LocalStore());

final apiClientFactoryProvider = Provider<
    DuoHubApiClient Function(String baseUrl, String token, String appVersion)>(
  (ref) => (baseUrl, token, appVersion) => DuoHubApiClient(
        baseUrl: baseUrl,
        token: token,
        appVersion: appVersion,
      ),
);

final duoHubProvider = NotifierProvider<DuoHubController, DuoHubState>(DuoHubController.new);

class DuoHubController extends Notifier<DuoHubState> {
  final Uuid _uuid = const Uuid();
  Future<void>? _inFlightSync;
  bool _syncAgainRequested = false;

  LocalStore get _store => ref.read(localStoreProvider);

  @override
  DuoHubState build() {
    Future.microtask(_bootstrap);
    return const DuoHubState();
  }

  DuoHubApiClient? get _api {
    final creds = state.credentials;
    if (creds == null) return null;
    return ref.read(apiClientFactoryProvider)(creds.baseUrl, creds.token, state.appVersion);
  }

  Future<void> _bootstrap() async {
    var version = '1.0.0';
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) version = info.version;
    } catch (_) {}

    final creds = await _store.readCredentials();
    final cached = await _store.readSnapshot();
    final queue = await _store.readQueue();

    state = state.copyWith(
      initialized: true,
      appVersion: version,
      credentials: creds,
      snapshot: cached,
      pendingQueue: queue,
    );

    if (creds != null) {
      await syncNow();
      final api = _api;
      if (api != null) {
        await PushService.syncDeviceToken(api);
      }
    }
  }

  Future<void> pair(String baseUrl, String token) async {
    final cleanedUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanedToken = token.trim();
    final api = ref.read(apiClientFactoryProvider)(cleanedUrl, cleanedToken, state.appVersion);

    // Verify credentials immediately via /api/sync before persisting.
    final snap = await api.sync();
    final creds = PairingCredentials(baseUrl: cleanedUrl, token: cleanedToken);
    await _store.saveCredentials(creds);
    await _store.saveSnapshot(snap);

    state = state.copyWith(
      credentials: creds,
      snapshot: snap,
      isOffline: false,
      clearError: true,
      clearBlockedVersion: true,
    );

    await PushService.syncDeviceToken(api);
  }

  Future<void> unpair() async {
    _syncAgainRequested = false;
    await _store.clearAll();
    state = DuoHubState(
      initialized: true,
      appVersion: state.appVersion,
    );
  }

  void dismissPatchBanner() {
    state = state.copyWith(dismissedPatchBanner: true);
  }

  Future<void> syncNow() async {
    final api = _api;
    if (api == null) return;
    if (_inFlightSync != null) {
      _syncAgainRequested = true;
      return _inFlightSync!;
    }

    final future = _runSyncLoop(api);
    _inFlightSync = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    }
  }

  Future<void> _runSyncLoop(DuoHubApiClient api) async {
    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      while (true) {
        // 1. Drain all queued offline/in-flight mutations sequentially, always reading
        //    the live state.pendingQueue so mutations added mid-flight are never dropped.
        while (state.pendingQueue.isNotEmpty) {
          final next = state.pendingQueue.first;
          await api.sendMutation(next);
          if (state.credentials == null) return;
          final remaining = state.pendingQueue.where((m) => m.id != next.id).toList();
          state = state.copyWith(pendingQueue: remaining);
          await _store.saveQueue(remaining);
        }

        // Reset before api.sync() so any mutation or manual refresh triggered while
        // the sync request is in flight causes another pass instead of clobbering UI.
        _syncAgainRequested = false;

        // 2. Fetch authoritative snapshot from Google Sheet
        final snap = await api.sync();
        if (state.credentials == null) return;
        if (state.pendingQueue.isNotEmpty || _syncAgainRequested) {
          continue;
        }

        await _store.saveSnapshot(snap);
        if (state.credentials == null) return;
        if (state.pendingQueue.isNotEmpty || _syncAgainRequested) {
          continue;
        }

        state = state.copyWith(
          snapshot: snap,
          isSyncing: false,
          isOffline: false,
          blockedVersion:
              snap.version.status == VersionGateStatus.updateRequired ? snap.version : null,
          clearBlockedVersion: snap.version.status != VersionGateStatus.updateRequired,
        );
        return;
      }
    } on UpgradeRequiredException catch (e) {
      _syncAgainRequested = false;
      state = state.copyWith(
        isSyncing: false,
        isOffline: false,
        blockedVersion: e.version,
        lastError: e.version.message,
      );
    } catch (e) {
      _syncAgainRequested = false;
      state = state.copyWith(
        isSyncing: false,
        isOffline: true,
        lastError: e.toString(),
      );
    }
  }

  Future<void> _enqueueAndFlush(
    PendingMutation mutation,
    SyncSnapshot Function(SyncSnapshot current) optimisticUpdate,
  ) async {
    final snap = state.snapshot;
    final updatedSnap = snap != null ? optimisticUpdate(snap) : null;
    final nextQueue = [...state.pendingQueue, mutation];

    // Update in-memory state synchronously before any await so rapid taps never
    // read a stale snapshot or drop each other from pendingQueue.
    state = state.copyWith(
      snapshot: updatedSnap ?? state.snapshot,
      pendingQueue: nextQueue,
    );

    if (updatedSnap != null) {
      await _store.saveSnapshot(state.snapshot ?? updatedSnap);
    }
    await _store.saveQueue(state.pendingQueue);

    await syncNow();
  }

  // --- EXPENSES ---

  Future<void> saveExpense({
    String? id,
    required String date,
    required String title,
    required double origAmount,
    required String origCurrency,
    double? manualFxRate,
    required String paidBy,
    required String splitType,
    double? p1ShareChf,
    double? p2ShareChf,
    double? p1Percent,
    required String category,
    String notes = '',
  }) async {
    final snap = state.snapshot;
    final home = snap?.config.homeCurrency ?? 'CHF';
    final currency = origCurrency.toUpperCase();
    final fxRate = currency == home
        ? 1.0
        : (manualFxRate ?? snap?.fxRates[currency] ?? 1.0);
    final amountChf = ((origAmount * fxRate) * 100).round() / 100.0;
    final split = _computeLocalSplit(
      amountChf: amountChf,
      paidBy: paidBy,
      splitType: splitType,
      p1ShareChf: p1ShareChf,
      p2ShareChf: p2ShareChf,
      p1Percent: p1Percent,
    );

    final recordId = id ?? _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    Expense? existing;
    if (id != null && snap != null) {
      for (final e in snap.expenses) {
        if (e.id == id) {
          existing = e;
          break;
        }
      }
    }
    final optimistic = Expense(
      id: recordId,
      date: date,
      title: title.trim(),
      origAmount: origAmount,
      origCurrency: currency,
      fxRate: fxRate,
      amountChf: amountChf,
      paidBy: paidBy,
      splitType: splitType,
      p1ShareChf: split.$1,
      p2ShareChf: split.$2,
      category: splitType == 'settlement'
          ? 'Settlement'
          : splitType == 'transfer'
              ? 'Transfer'
              : category,
      notes: notes.trim(),
      createdAt: (existing != null && existing.createdAt.isNotEmpty)
          ? existing.createdAt
          : nowIso,
    );

    final body = <String, dynamic>{
      'id': recordId,
      'date': date,
      'title': title.trim(),
      'orig_amount': origAmount,
      'orig_currency': currency,
      if (manualFxRate != null) 'fx_rate': manualFxRate,
      'paid_by': paidBy,
      'split_type': splitType,
      if (p1ShareChf != null) 'p1_share_chf': p1ShareChf,
      if (p2ShareChf != null) 'p2_share_chf': p2ShareChf,
      if (p1Percent != null) 'p1_percent': p1Percent,
      'category': category,
      'notes': notes.trim(),
    };

    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/expenses',
        body: body,
        createdAt: nowIso,
      ),
      (cur) {
        final idx = cur.expenses.indexWhere((e) => e.id == recordId);
        final next = idx >= 0
            ? [
                ...cur.expenses.sublist(0, idx),
                optimistic,
                ...cur.expenses.sublist(idx + 1),
              ]
            : [...cur.expenses, optimistic];
        return cur.copyWith(expenses: next);
      },
    );
  }

  Future<void> deleteExpense(String id) async {
    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'DELETE',
        path: '/api/expenses/${Uri.encodeComponent(id)}',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (cur) => cur.copyWith(expenses: cur.expenses.where((e) => e.id != id).toList()),
    );
  }

  // --- GROCERIES ---

  Future<void> saveGrocery({
    String? id,
    required String item,
    String qty = '',
    String priority = 'normal',
    String aisle = '',
    String store = '',
    String notes = '',
    String status = 'todo',
  }) async {
    final recordId = id ?? _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final me = state.snapshot?.me ?? 'p1';
    final cleanStore = store.trim();
    final cleanAisle = aisle.trim();
    final optimistic = GroceryItem(
      id: recordId,
      item: item.trim(),
      qty: qty.trim(),
      priority: priority,
      aisle: cleanAisle,
      store: cleanStore,
      notes: notes.trim(),
      status: status,
      addedBy: me,
      updatedAt: nowIso,
    );

    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/groceries',
        body: {
          'id': recordId,
          'item': optimistic.item,
          'qty': optimistic.qty,
          'priority': optimistic.priority,
          'aisle': optimistic.aisle,
          'store': optimistic.store,
          'notes': optimistic.notes,
          'status': optimistic.status,
        },
        createdAt: nowIso,
      ),
      (cur) {
        final nextItems = [...cur.groceries.where((g) => g.id != recordId), optimistic];
        final hasStore = cleanStore.isEmpty ||
            cur.config.stores.any((s) => s.toLowerCase() == cleanStore.toLowerCase());
        final nextConfig = hasStore
            ? cur.config
            : cur.config.copyWith(stores: [...cur.config.stores, cleanStore]);
        return cur.copyWith(groceries: nextItems, config: nextConfig);
      },
    );
  }

  Future<void> toggleGrocery(GroceryItem g) async {
    final nextStatus = g.isDone ? 'todo' : 'done';
    await saveGrocery(
      id: g.id,
      item: g.item,
      qty: g.qty,
      priority: g.priority,
      aisle: g.aisle,
      store: g.store,
      notes: g.notes,
      status: nextStatus,
    );
  }

  Future<void> deleteGrocery(String id) async {
    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'DELETE',
        path: '/api/groceries/${Uri.encodeComponent(id)}',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (cur) => cur.copyWith(groceries: cur.groceries.where((g) => g.id != id).toList()),
    );
  }

  // --- TASKS ---

  Future<void> saveTask({
    String? id,
    required String title,
    required String assignee,
    String dueDate = '',
    String priority = 'normal',
    String status = 'todo',
    String notes = '',
  }) async {
    final recordId = id ?? _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final me = state.snapshot?.me ?? 'p1';
    final optimistic = TaskItem(
      id: recordId,
      title: title.trim(),
      assignee: assignee,
      dueDate: dueDate.trim(),
      priority: priority,
      status: status,
      notes: notes.trim(),
      createdBy: me,
      updatedAt: nowIso,
    );

    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/tasks',
        body: {
          'id': recordId,
          'title': optimistic.title,
          'assignee': optimistic.assignee,
          'due_date': optimistic.dueDate,
          'priority': optimistic.priority,
          'status': optimistic.status,
          'notes': optimistic.notes,
        },
        createdAt: nowIso,
      ),
      (cur) {
        final next = [...cur.tasks.where((t) => t.id != recordId), optimistic];
        return cur.copyWith(tasks: next);
      },
    );
  }

  Future<void> toggleTask(TaskItem t) async {
    await saveTask(
      id: t.id,
      title: t.title,
      assignee: t.assignee,
      dueDate: t.dueDate,
      priority: t.priority,
      status: t.isDone ? 'todo' : 'done',
      notes: t.notes,
    );
  }

  Future<void> deleteTask(String id) async {
    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'DELETE',
        path: '/api/tasks/${Uri.encodeComponent(id)}',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (cur) => cur.copyWith(tasks: cur.tasks.where((t) => t.id != id).toList()),
    );
  }

  // --- NOTES ---

  Future<void> saveNote({
    String? id,
    required String title,
    String body = '',
    required String tag,
    bool pinned = false,
  }) async {
    final recordId = id ?? _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final me = state.snapshot?.me ?? 'p1';
    final cleanTag = tag.trim();
    final optimistic = NoteItem(
      id: recordId,
      title: title.trim(),
      body: body.trim(),
      tag: cleanTag,
      pinned: pinned,
      updatedBy: me,
      updatedAt: nowIso,
    );

    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/notes',
        body: {
          'id': recordId,
          'title': optimistic.title,
          'body': optimistic.body,
          'tag': optimistic.tag,
          'pinned': optimistic.pinned,
        },
        createdAt: nowIso,
      ),
      (cur) {
        final next = [...cur.notes.where((n) => n.id != recordId), optimistic];
        final hasTag = cur.config.noteTags.any((t) => t.toLowerCase() == cleanTag.toLowerCase());
        final nextConfig = hasTag
            ? cur.config
            : cur.config.copyWith(noteTags: [...cur.config.noteTags, cleanTag]);
        return cur.copyWith(notes: next, config: nextConfig);
      },
    );
  }

  Future<void> deleteNote(String id) async {
    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'DELETE',
        path: '/api/notes/${Uri.encodeComponent(id)}',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (cur) => cur.copyWith(notes: cur.notes.where((n) => n.id != id).toList()),
    );
  }

  // --- HISTORY COMMENTS (Expenses & Tasks) ---

  Future<void> addComment({
    required String entityType,
    required String entityId,
    required String message,
  }) async {
    final clean = message.trim();
    if (clean.isEmpty) return;

    final entryId = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final me = state.snapshot?.me ?? 'p1';
    final optimistic = HistoryEntry(
      id: entryId,
      entityType: entityType,
      entityId: entityId,
      action: 'comment',
      actor: me,
      message: clean,
      createdAt: nowIso,
    );

    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/history/comment',
        body: {
          'id': entryId,
          'entity_type': entityType,
          'entity_id': entityId,
          'message': clean,
        },
        createdAt: nowIso,
      ),
      (cur) => cur.copyWith(history: [...cur.history, optimistic]),
    );
  }

  // --- EXTENSIBLE CONFIG LISTS (stores, aisles, expense_categories, note_tags) ---

  Future<void> addConfigListItem(String key, String value) async {
    final clean = value.trim();
    if (clean.isEmpty) return;

    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/config/list',
        body: {'key': key, 'add': clean},
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (cur) {
        List<String> addUnique(List<String> list) =>
            list.any((x) => x.toLowerCase() == clean.toLowerCase()) ? list : [...list, clean];
        final nextConfig = switch (key) {
          'stores' => cur.config.copyWith(stores: addUnique(cur.config.stores)),
          'aisles' => cur.config.copyWith(aisles: addUnique(cur.config.aisles)),
          'expense_categories' =>
            cur.config.copyWith(expenseCategories: addUnique(cur.config.expenseCategories)),
          'note_tags' => cur.config.copyWith(noteTags: addUnique(cur.config.noteTags)),
          _ => cur.config,
        };
        return cur.copyWith(config: nextConfig);
      },
    );
  }

  Future<void> removeConfigListItem(String key, String value) async {
    await _enqueueAndFlush(
      PendingMutation(
        id: _uuid.v4(),
        method: 'POST',
        path: '/api/config/list',
        body: {'key': key, 'remove': value},
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (cur) {
        List<String> removeItem(List<String> list) =>
            list.where((x) => x.toLowerCase() != value.toLowerCase()).toList();
        final nextConfig = switch (key) {
          'stores' => cur.config.copyWith(stores: removeItem(cur.config.stores)),
          'aisles' => cur.config.copyWith(aisles: removeItem(cur.config.aisles)),
          'expense_categories' =>
            cur.config.copyWith(expenseCategories: removeItem(cur.config.expenseCategories)),
          'note_tags' => cur.config.copyWith(noteTags: removeItem(cur.config.noteTags)),
          _ => cur.config,
        };
        return cur.copyWith(config: nextConfig);
      },
    );
  }

  // --- NOTIFICATIONS, ARCHIVE & 1-TAP APK UPDATE ---

  Future<void> setNotificationPref(String ruleId, bool enabled) async {
    final snap = state.snapshot;
    if (snap != null) {
      final updatedPrefs = Map<String, bool>.from(snap.notificationPrefs)..[ruleId] = enabled;
      final updated = snap.copyWith(notificationPrefs: updatedPrefs);
      await _store.saveSnapshot(updated);
      state = state.copyWith(snapshot: updated);
    }

    final api = _api;
    if (api != null) {
      try {
        final serverPrefs = await api.updateNotificationPrefs({ruleId: enabled});
        if (state.snapshot != null) {
          final updated = state.snapshot!.copyWith(notificationPrefs: serverPrefs);
          await _store.saveSnapshot(updated);
          state = state.copyWith(snapshot: updated);
        }
      } catch (e) {
        state = state.copyWith(lastError: e.toString());
      }
    }
  }

  Future<String> runArchiveNow() async {
    final api = _api;
    if (api == null) return 'Not paired.';
    final res = await api.triggerArchive();
    await syncNow();
    return 'Archived ${res['archivedGroceries'] ?? 0} groceries and ${res['archivedTasks'] ?? 0} tasks.';
  }

  Future<void> downloadAndInstallUpdate() async {
    final api = _api;
    final ver = state.effectiveVersion;
    if (api == null || ver == null || ver.downloadUrl.isEmpty) return;

    state = state.copyWith(downloadProgress: 0.0, clearError: true);
    try {
      await api.downloadAndInstallApk(
        ver.downloadUrl,
        onProgress: (p) => state = state.copyWith(downloadProgress: p),
      );
    } catch (e) {
      state = state.copyWith(lastError: e.toString());
    } finally {
      state = state.copyWith(clearDownloadProgress: true);
    }
  }

  static (double, double) _computeLocalSplit({
    required double amountChf,
    required String paidBy,
    required String splitType,
    double? p1ShareChf,
    double? p2ShareChf,
    double? p1Percent,
  }) {
    final total = (amountChf * 100).round();
    int p1;
    int p2;
    switch (splitType) {
      case '50/50':
        final half = total ~/ 2;
        final rem = total - half * 2;
        if (paidBy == 'p1') {
          p1 = half + rem;
          p2 = half;
        } else {
          p1 = half;
          p2 = half + rem;
        }
        break;
      case 'percent':
        p1 = ((total * (p1Percent ?? 50)) / 100).round();
        p2 = total - p1;
        break;
      case 'exact':
        p1 = ((p1ShareChf ?? 0) * 100).round();
        p2 = p2ShareChf != null ? ((p2ShareChf) * 100).round() : (total - p1);
        break;
      case 'full_other':
      case 'transfer':
      case 'settlement':
        if (paidBy == 'p1') {
          p1 = 0;
          p2 = total;
        } else {
          p1 = total;
          p2 = 0;
        }
        break;
      default:
        p1 = total ~/ 2;
        p2 = total - p1;
    }
    return (p1 / 100.0, p2 / 100.0);
  }
}
