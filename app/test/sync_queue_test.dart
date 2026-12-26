import 'dart:async';
import 'package:duo_hub/models/models.dart';
import 'package:duo_hub/services/api_client.dart';
import 'package:duo_hub/services/local_store.dart';
import 'package:duo_hub/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryLocalStore extends LocalStore {
  _MemoryLocalStore({
    this.creds,
    this.snapshot,
    List<PendingMutation>? queue,
  }) : queue = List<PendingMutation>.from(queue ?? const []);

  PairingCredentials? creds;
  SyncSnapshot? snapshot;
  List<PendingMutation> queue;

  @override
  Future<PairingCredentials?> readCredentials() async => creds;

  @override
  Future<void> saveCredentials(PairingCredentials creds) async {
    this.creds = creds;
  }

  @override
  Future<void> clearAll() async {
    creds = null;
    snapshot = null;
    queue = [];
  }

  @override
  Future<SyncSnapshot?> readSnapshot() async => snapshot;

  @override
  Future<void> saveSnapshot(SyncSnapshot snapshot) async {
    // Small async turn to exercise interleaving between rapid taps.
    await Future<void>.delayed(Duration.zero);
    this.snapshot = snapshot;
  }

  @override
  Future<List<PendingMutation>> readQueue() async => List<PendingMutation>.from(queue);

  @override
  Future<void> saveQueue(List<PendingMutation> queue) async {
    await Future<void>.delayed(Duration.zero);
    this.queue = List<PendingMutation>.from(queue);
  }
}

class _FakeApiClient extends DuoHubApiClient {
  _FakeApiClient({
    required this.serverTasks,
    this.onSendMutation,
    this.onSync,
  }) : super(baseUrl: 'https://example.test', token: 'tok', appVersion: '1.1.3');

  final Map<String, TaskItem> serverTasks;
  final Future<void> Function(PendingMutation m)? onSendMutation;
  final Future<void> Function()? onSync;
  final List<PendingMutation> sentMutations = [];
  int syncCalls = 0;

  @override
  Future<Map<String, dynamic>> sendMutation(PendingMutation m) async {
    sentMutations.add(m);
    if (onSendMutation != null) {
      await onSendMutation!(m);
    }
    if (m.path == '/api/tasks' && m.body != null) {
      final id = m.body!['id'].toString();
      final prev = serverTasks[id];
      if (prev != null) {
        serverTasks[id] = prev.copyWith(
          status: (m.body!['status'] ?? prev.status).toString(),
        );
      }
    }
    return {'ok': true};
  }

  @override
  Future<SyncSnapshot> sync() async {
    syncCalls++;
    // Snapshot server state at request start (simulating in-flight stale response)
    final capturedTasks = serverTasks.values.toList();
    if (onSync != null) {
      await onSync!();
    }
    return _buildSnapshot(capturedTasks);
  }
}

SyncSnapshot _buildSnapshot(List<TaskItem> tasks) => SyncSnapshot(
      me: 'p1',
      syncedAt: '2026-12-23T18:00:00Z',
      version: const VersionCheckResult(
        status: VersionGateStatus.upToDate,
        currentVersion: '1.1.3',
        latestVersion: '1.1.3',
        downloadUrl: '',
        message: '',
      ),
      config: AppConfig.defaults,
      balance: const BalanceSummary(
        netP1Chf: 0,
        totalSpentChf: 0,
        p1PaidChf: 0,
        p2PaidChf: 0,
        homeCurrency: 'CHF',
      ),
      expenses: const [],
      groceries: const [],
      tasks: tasks,
      notes: const [],
      history: const [],
      fxRates: const {'CHF': 1.0},
      notificationPrefs: const {},
    );

TaskItem _task(String id, String title) => TaskItem(
      id: id,
      title: title,
      assignee: 'p1',
      dueDate: '',
      priority: 'normal',
      status: 'todo',
      notes: '',
      createdBy: 'p1',
      updatedAt: '2026-12-23T17:00:00Z',
    );

void main() {
  group('DuoHubController rapid mutation queue', () {
    test('completes two tasks toggled back-to-back without dropping either', () async {
      final t1 = _task('t1', 'First task');
      final t2 = _task('t2', 'Second task');
      final firstMutationStarted = Completer<void>();
      final releaseFirstMutation = Completer<void>();

      final store = _MemoryLocalStore(
        creds: const PairingCredentials(baseUrl: 'https://example.test', token: 'tok'),
        snapshot: _buildSnapshot([t1, t2]),
      );
      final api = _FakeApiClient(
        serverTasks: {'t1': t1, 't2': t2},
        onSendMutation: (m) async {
          if (m.body?['id'] == 't1') {
            firstMutationStarted.complete();
            await releaseFirstMutation.future;
          }
        },
      );

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          apiClientFactoryProvider.overrideWithValue((_, __, ___) => api),
        ],
      );
      addTearDown(container.dispose);

      // Let bootstrap complete initial sync.
      container.read(duoHubProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = container.read(duoHubProvider.notifier);

      // Tap Task 1, wait until its HTTP request is in flight, then tap Task 2.
      final f1 = ctrl.toggleTask(t1);
      await firstMutationStarted.future;
      final f2 = ctrl.toggleTask(t2);

      // Both tasks should already be optimistically done and queued.
      expect(container.read(duoHubProvider).pendingQueue.length, 2);
      expect(
        container.read(duoHubProvider).snapshot!.tasks.every((t) => t.isDone),
        isTrue,
      );

      releaseFirstMutation.complete();
      await Future.wait([f1, f2]);

      expect(api.sentMutations.map((m) => m.body?['id']).toList(), ['t1', 't2']);
      expect(container.read(duoHubProvider).pendingQueue, isEmpty);
      expect(store.queue, isEmpty);
      expect(
        container.read(duoHubProvider).snapshot!.tasks.every((t) => t.isDone),
        isTrue,
      );
    });

    test('does not drop or clobber a task toggled while api.sync() is in flight', () async {
      final t1 = _task('t1', 'First task');
      final t2 = _task('t2', 'Second task');
      final secondSyncStarted = Completer<void>();
      final releaseSecondSync = Completer<void>();
      var syncCount = 0;

      final store = _MemoryLocalStore(
        creds: const PairingCredentials(baseUrl: 'https://example.test', token: 'tok'),
        snapshot: _buildSnapshot([t1, t2]),
      );
      final api = _FakeApiClient(
        serverTasks: {'t1': t1, 't2': t2},
        onSync: () async {
          syncCount++;
          // Sync #1 is bootstrap, Sync #2 happens right after mut1 finishes.
          if (syncCount == 2) {
            secondSyncStarted.complete();
            await releaseSecondSync.future;
          }
        },
      );

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          apiClientFactoryProvider.overrideWithValue((_, __, ___) => api),
        ],
      );
      addTearDown(container.dispose);

      container.read(duoHubProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = container.read(duoHubProvider.notifier);

      // Complete Task 1; once its post-write sync() is in flight, complete Task 2.
      final f1 = ctrl.toggleTask(t1);
      await secondSyncStarted.future;
      final f2 = ctrl.toggleTask(t2);

      // Release the stale sync #2 (which only has t1=done, t2=todo).
      releaseSecondSync.complete();
      await Future.wait([f1, f2]);

      expect(api.sentMutations.map((m) => m.body?['id']).toList(), ['t1', 't2']);
      expect(container.read(duoHubProvider).pendingQueue, isEmpty);
      expect(
        container.read(duoHubProvider).snapshot!.tasks.every((t) => t.isDone),
        isTrue,
      );
    });

    test('handles two taps fired in the same synchronous turn before storage awaits finish', () async {
      final t1 = _task('t1', 'First task');
      final t2 = _task('t2', 'Second task');

      final store = _MemoryLocalStore(
        creds: const PairingCredentials(baseUrl: 'https://example.test', token: 'tok'),
        snapshot: _buildSnapshot([t1, t2]),
      );
      final api = _FakeApiClient(serverTasks: {'t1': t1, 't2': t2});

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          apiClientFactoryProvider.overrideWithValue((_, __, ___) => api),
        ],
      );
      addTearDown(container.dispose);

      container.read(duoHubProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = container.read(duoHubProvider.notifier);

      // Fire both toggles synchronously without awaiting the first.
      final f1 = ctrl.toggleTask(t1);
      final f2 = ctrl.toggleTask(t2);
      await Future.wait([f1, f2]);

      expect(api.sentMutations.map((m) => m.body?['id']).toList(), ['t1', 't2']);
      expect(container.read(duoHubProvider).pendingQueue, isEmpty);
      expect(
        container.read(duoHubProvider).snapshot!.tasks.every((t) => t.isDone),
        isTrue,
      );
    });

    test('editing an expense preserves createdAt and same-day sort order optimistically', () async {
      const earlier = Expense(
        id: 'e1',
        date: '2026-12-26',
        title: 'Migros',
        origAmount: 55,
        origCurrency: 'CHF',
        fxRate: 1,
        amountChf: 55,
        paidBy: 'p1',
        splitType: '50/50',
        p1ShareChf: 27.5,
        p2ShareChf: 27.5,
        category: 'Groceries',
        notes: '',
        createdAt: '2026-12-26T10:29:59.501Z',
      );
      const later = Expense(
        id: 'e2',
        date: '2026-12-26',
        title: 'Cake knife',
        origAmount: 5.5,
        origCurrency: 'CHF',
        fxRate: 1,
        amountChf: 5.5,
        paidBy: 'p2',
        splitType: 'percent',
        p1ShareChf: 0.55,
        p2ShareChf: 4.95,
        category: 'Groceries',
        notes: '',
        createdAt: '2026-12-26T10:48:29.602Z',
      );

      final store = _MemoryLocalStore(
        creds: null,
        snapshot: _buildSnapshot(const []).copyWith(expenses: const [earlier, later]),
      );

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      container.read(duoHubProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = container.read(duoHubProvider.notifier);
      await ctrl.saveExpense(
        id: earlier.id,
        date: earlier.date,
        title: 'Migros edited',
        origAmount: 55,
        origCurrency: 'CHF',
        paidBy: 'p1',
        splitType: 'percent',
        p1Percent: 10,
        category: 'Groceries',
      );

      final expenses = container.read(duoHubProvider).snapshot!.expenses;
      expect(expenses.map((e) => e.id).toList(), ['e1', 'e2']);
      expect(expenses.first.createdAt, earlier.createdAt);
      expect(expenses.first.p1ShareChf, 5.5);
      expect(sortExpenses(expenses).map((e) => e.id).toList(), ['e2', 'e1']);
    });
  });
}
