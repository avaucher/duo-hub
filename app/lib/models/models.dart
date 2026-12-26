import 'dart:convert';

enum VersionGateStatus { upToDate, updateAvailable, updateRequired }

class VersionCheckResult {
  const VersionCheckResult({
    required this.status,
    required this.currentVersion,
    required this.latestVersion,
    required this.downloadUrl,
    required this.message,
  });

  final VersionGateStatus status;
  final String currentVersion;
  final String latestVersion;
  final String downloadUrl;
  final String message;

  factory VersionCheckResult.fromJson(Map<String, dynamic> json) {
    final rawStatus = (json['status'] ?? 'up_to_date').toString();
    final status = switch (rawStatus) {
      'update_required' => VersionGateStatus.updateRequired,
      'update_available' => VersionGateStatus.updateAvailable,
      _ => VersionGateStatus.upToDate,
    };
    return VersionCheckResult(
      status: status,
      currentVersion: (json['current_version'] ?? '1.0.0').toString(),
      latestVersion: (json['latest_version'] ?? '1.0.0').toString(),
      downloadUrl: (json['download_url'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'status': switch (status) {
          VersionGateStatus.updateRequired => 'update_required',
          VersionGateStatus.updateAvailable => 'update_available',
          VersionGateStatus.upToDate => 'up_to_date',
        },
        'current_version': currentVersion,
        'latest_version': latestVersion,
        'download_url': downloadUrl,
        'message': message,
      };
}

class AppConfig {
  const AppConfig({
    required this.latestVersion,
    required this.apkDownloadUrl,
    required this.homeCurrency,
    required this.partnerAName,
    required this.partnerBName,
    required this.stores,
    required this.aisles,
    required this.expenseCategories,
    required this.noteTags,
  });

  final String latestVersion;
  final String apkDownloadUrl;
  final String homeCurrency;
  final String partnerAName;
  final String partnerBName;
  final List<String> stores;
  final List<String> aisles;
  final List<String> expenseCategories;
  final List<String> noteTags;

  static const defaults = AppConfig(
    latestVersion: '1.0.0',
    apkDownloadUrl: '',
    homeCurrency: 'CHF',
    partnerAName: 'Alain',
    partnerBName: 'Partner',
    stores: ['Migros', 'Coop', 'Denner', 'Pharmacy', 'Hardware'],
    aisles: [
      'Produce',
      'Bakery',
      'Dairy & Eggs',
      'Meat & Fish',
      'Pantry',
      'Frozen',
      'Household',
      'Other',
    ],
    expenseCategories: [
      'Groceries',
      'Dining',
      'Rent & Utilities',
      'Transport',
      'Travel',
      'Home',
      'Health',
      'Fun',
      'Other',
    ],
    noteTags: ['Restaurants', 'Movies', 'Trips', 'Household Info', 'Ideas'],
  );

  String partnerName(String id) => id == 'p1' ? partnerAName : partnerBName;

  AppConfig copyWith({
    List<String>? stores,
    List<String>? aisles,
    List<String>? expenseCategories,
    List<String>? noteTags,
  }) {
    return AppConfig(
      latestVersion: latestVersion,
      apkDownloadUrl: apkDownloadUrl,
      homeCurrency: homeCurrency,
      partnerAName: partnerAName,
      partnerBName: partnerBName,
      stores: stores ?? this.stores,
      aisles: aisles ?? this.aisles,
      expenseCategories: expenseCategories ?? this.expenseCategories,
      noteTags: noteTags ?? this.noteTags,
    );
  }

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    List<String> listOf(String key, List<String> fallback) {
      final raw = json[key];
      if (raw is List) {
        final cleaned = raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
        if (cleaned.isNotEmpty) return cleaned;
      }
      return fallback;
    }

    return AppConfig(
      latestVersion: (json['latest_version'] ?? '1.0.0').toString(),
      apkDownloadUrl: (json['apk_download_url'] ?? '').toString(),
      homeCurrency: (json['home_currency'] ?? 'CHF').toString(),
      partnerAName: (json['partner_a_name'] ?? 'Alain').toString(),
      partnerBName: (json['partner_b_name'] ?? 'Partner').toString(),
      stores: listOf('stores', defaults.stores),
      aisles: listOf('aisles', defaults.aisles),
      expenseCategories: listOf('expense_categories', defaults.expenseCategories),
      noteTags: listOf('note_tags', defaults.noteTags),
    );
  }

  Map<String, dynamic> toJson() => {
        'latest_version': latestVersion,
        'apk_download_url': apkDownloadUrl,
        'home_currency': homeCurrency,
        'partner_a_name': partnerAName,
        'partner_b_name': partnerBName,
        'stores': stores,
        'aisles': aisles,
        'expense_categories': expenseCategories,
        'note_tags': noteTags,
      };
}

class Expense {
  const Expense({
    required this.id,
    required this.date,
    required this.title,
    required this.origAmount,
    required this.origCurrency,
    required this.fxRate,
    required this.amountChf,
    required this.paidBy,
    required this.splitType,
    required this.p1ShareChf,
    required this.p2ShareChf,
    required this.category,
    required this.notes,
    required this.createdAt,
  });

  final String id;
  final String date;
  final String title;
  final double origAmount;
  final String origCurrency;
  final double fxRate;
  final double amountChf;
  final String paidBy; // 'p1' | 'p2'
  final String splitType; // '50/50' | 'exact' | 'percent' | 'full_other' | 'settlement'
  final double p1ShareChf;
  final double p2ShareChf;
  final String category;
  final String notes;
  final String createdAt;

  factory Expense.fromJson(Map<String, dynamic> json) {
    double numVal(dynamic v, [double fallback = 0]) =>
        v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? fallback;

    return Expense(
      id: (json['id'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      origAmount: numVal(json['orig_amount']),
      origCurrency: (json['orig_currency'] ?? 'CHF').toString(),
      fxRate: numVal(json['fx_rate'], 1),
      amountChf: numVal(json['amount_chf']),
      paidBy: (json['paid_by'] ?? 'p1').toString(),
      splitType: (json['split_type'] ?? '50/50').toString(),
      p1ShareChf: numVal(json['p1_share_chf']),
      p2ShareChf: numVal(json['p2_share_chf']),
      category: (json['category'] ?? 'Other').toString(),
      notes: (json['notes'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }

  double shareFor(String partnerId) => partnerId == 'p1' ? p1ShareChf : p2ShareChf;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'title': title,
        'orig_amount': origAmount,
        'orig_currency': origCurrency,
        'fx_rate': fxRate,
        'amount_chf': amountChf,
        'paid_by': paidBy,
        'split_type': splitType,
        'p1_share_chf': p1ShareChf,
        'p2_share_chf': p2ShareChf,
        'category': category,
        'notes': notes,
        'created_at': createdAt,
      };
}

/// Sorts expenses newest-first by [Expense.date], breaking same-day ties by
/// parsed [Expense.createdAt] descending and finally reverse sheet order
/// (newer rows are appended at the bottom of the sheet).
List<Expense> sortExpenses(List<Expense> expenses) {
  final indexed = <(int, Expense)>[
    for (var i = 0; i < expenses.length; i++) (i, expenses[i]),
  ];
  indexed.sort((a, b) {
    final ea = a.$2;
    final eb = b.$2;
    final byDate = eb.date.trim().compareTo(ea.date.trim());
    if (byDate != 0) return byDate;

    final ta = DateTime.tryParse(ea.createdAt.trim())?.toUtc().microsecondsSinceEpoch;
    final tb = DateTime.tryParse(eb.createdAt.trim())?.toUtc().microsecondsSinceEpoch;
    if (ta != null && tb != null && ta != tb) {
      return tb.compareTo(ta);
    }

    // Fall back to reverse original order (later sheet rows appear first).
    return b.$1.compareTo(a.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

String formatExpensePercent(double percent) {
  final clamped = percent.clamp(0.0, 100.0);
  final fixed = clamped.toStringAsFixed(2);
  if (!fixed.contains('.')) return fixed;
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Computes the initial Partner A percentage string to prefill when opening the
/// expense editor (preserving the saved split instead of always resetting to 50).
String initialP1PercentText(Expense? existing) {
  if (existing == null || existing.splitType == '50/50') return '50';
  if (existing.splitType == 'full_other' ||
      existing.splitType == 'transfer' ||
      existing.splitType == 'settlement') {
    return existing.paidBy == 'p1' ? '0' : '100';
  }
  if (existing.amountChf > 0) {
    return formatExpensePercent((existing.p1ShareChf / existing.amountChf) * 100.0);
  }
  return '50';
}

class GroceryItem {
  const GroceryItem({
    required this.id,
    required this.item,
    required this.qty,
    required this.priority,
    required this.aisle,
    required this.store,
    required this.notes,
    required this.status,
    required this.addedBy,
    required this.updatedAt,
  });

  final String id;
  final String item;
  final String qty;
  final String priority; // 'high' | 'normal' | 'low'
  final String aisle;
  final String store;
  final String notes;
  final String status; // 'todo' | 'done'
  final String addedBy;
  final String updatedAt;

  bool get isDone => status == 'done';

  GroceryItem copyWith({
    String? item,
    String? qty,
    String? priority,
    String? aisle,
    String? store,
    String? notes,
    String? status,
    String? updatedAt,
  }) {
    return GroceryItem(
      id: id,
      item: item ?? this.item,
      qty: qty ?? this.qty,
      priority: priority ?? this.priority,
      aisle: aisle ?? this.aisle,
      store: store ?? this.store,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      addedBy: addedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory GroceryItem.fromJson(Map<String, dynamic> json) => GroceryItem(
        id: (json['id'] ?? '').toString(),
        item: (json['item'] ?? '').toString(),
        qty: (json['qty'] ?? '').toString(),
        priority: (json['priority'] ?? 'normal').toString(),
        aisle: (json['aisle'] ?? '').toString(),
        store: (json['store'] ?? '').toString(),
        notes: (json['notes'] ?? '').toString(),
        status: (json['status'] ?? 'todo').toString(),
        addedBy: (json['added_by'] ?? 'p1').toString(),
        updatedAt: (json['updated_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'item': item,
        'qty': qty,
        'priority': priority,
        'aisle': aisle,
        'store': store,
        'notes': notes,
        'status': status,
        'added_by': addedBy,
        'updated_at': updatedAt,
      };
}

class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    required this.assignee,
    required this.dueDate,
    required this.priority,
    required this.status,
    required this.notes,
    required this.createdBy,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String assignee; // 'p1' | 'p2' | 'both' | 'either'
  final String dueDate; // YYYY-MM-DD or ''
  final String priority; // 'high' | 'normal' | 'low'
  final String status; // 'todo' | 'done'
  final String notes;
  final String createdBy;
  final String updatedAt;

  bool get isDone => status == 'done';

  bool isOverdue(String todayYmd) =>
      !isDone && dueDate.isNotEmpty && dueDate.compareTo(todayYmd) < 0;

  bool isDueToday(String todayYmd) => !isDone && dueDate == todayYmd;

  TaskItem copyWith({
    String? title,
    String? assignee,
    String? dueDate,
    String? priority,
    String? status,
    String? notes,
    String? updatedAt,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      assignee: assignee ?? this.assignee,
      dueDate: dueDate ?? this.dueDate,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      createdBy: createdBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        assignee: (json['assignee'] ?? 'either').toString(),
        dueDate: (json['due_date'] ?? '').toString(),
        priority: (json['priority'] ?? 'normal').toString(),
        status: (json['status'] ?? 'todo').toString(),
        notes: (json['notes'] ?? '').toString(),
        createdBy: (json['created_by'] ?? 'p1').toString(),
        updatedAt: (json['updated_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'assignee': assignee,
        'due_date': dueDate,
        'priority': priority,
        'status': status,
        'notes': notes,
        'created_by': createdBy,
        'updated_at': updatedAt,
      };
}

class NoteItem {
  const NoteItem({
    required this.id,
    required this.title,
    required this.body,
    required this.tag,
    required this.pinned,
    required this.updatedBy,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String body;
  final String tag;
  final bool pinned;
  final String updatedBy;
  final String updatedAt;

  NoteItem copyWith({
    String? title,
    String? body,
    String? tag,
    bool? pinned,
    String? updatedBy,
    String? updatedAt,
  }) {
    return NoteItem(
      id: id,
      title: title ?? this.title,
      body: body ?? this.body,
      tag: tag ?? this.tag,
      pinned: pinned ?? this.pinned,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory NoteItem.fromJson(Map<String, dynamic> json) => NoteItem(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        body: (json['body'] ?? '').toString(),
        tag: (json['tag'] ?? 'Ideas').toString(),
        pinned: json['pinned'] == true || json['pinned']?.toString().toLowerCase() == 'true',
        updatedBy: (json['updated_by'] ?? 'p1').toString(),
        updatedAt: (json['updated_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'tag': tag,
        'pinned': pinned,
        'updated_by': updatedBy,
        'updated_at': updatedAt,
      };
}

class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.actor,
    required this.message,
    required this.createdAt,
  });

  final String id;
  final String entityType; // 'expense' | 'task'
  final String entityId;
  final String action; // 'created' | 'edited' | 'completed' | 'reopened' | 'archived' | 'deleted' | 'comment'
  final String actor; // 'p1' | 'p2' | 'system'
  final String message;
  final String createdAt;

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        id: (json['id'] ?? '').toString(),
        entityType: (json['entity_type'] ?? 'task').toString(),
        entityId: (json['entity_id'] ?? '').toString(),
        action: (json['action'] ?? 'comment').toString(),
        actor: (json['actor'] ?? 'system').toString(),
        message: (json['message'] ?? '').toString(),
        createdAt: (json['created_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'entity_type': entityType,
        'entity_id': entityId,
        'action': action,
        'actor': actor,
        'message': message,
        'created_at': createdAt,
      };
}

class BalanceSummary {
  const BalanceSummary({
    required this.netP1Chf,
    required this.totalSpentChf,
    required this.p1PaidChf,
    required this.p2PaidChf,
    required this.homeCurrency,
  });

  /// Positive = Partner B (p2) owes Partner A (p1).
  final double netP1Chf;
  final double totalSpentChf;
  final double p1PaidChf;
  final double p2PaidChf;
  final String homeCurrency;

  static BalanceSummary computeFromExpenses(List<Expense> expenses, {String currency = 'CHF'}) {
    var p1Paid = 0;
    var p2Paid = 0;
    var p1Share = 0;
    var totalSpent = 0;
    for (final e in expenses) {
      final amt = (e.amountChf * 100).round();
      final s1 = (e.p1ShareChf * 100).round();
      if (e.paidBy == 'p1') {
        p1Paid += amt;
      } else {
        p2Paid += amt;
      }
      p1Share += s1;
      if (e.splitType != 'settlement' && e.splitType != 'transfer') {
        totalSpent += amt;
      }
    }
    return BalanceSummary(
      netP1Chf: (p1Paid - p1Share) / 100.0,
      totalSpentChf: totalSpent / 100.0,
      p1PaidChf: p1Paid / 100.0,
      p2PaidChf: p2Paid / 100.0,
      homeCurrency: currency,
    );
  }

  factory BalanceSummary.fromJson(Map<String, dynamic> json) {
    double n(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return BalanceSummary(
      netP1Chf: n(json['net_p1_chf']),
      totalSpentChf: n(json['total_spent_chf']),
      p1PaidChf: n(json['p1_paid_chf']),
      p2PaidChf: n(json['p2_paid_chf']),
      homeCurrency: (json['home_currency'] ?? 'CHF').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'net_p1_chf': netP1Chf,
        'total_spent_chf': totalSpentChf,
        'p1_paid_chf': p1PaidChf,
        'p2_paid_chf': p2PaidChf,
        'home_currency': homeCurrency,
      };
}

class SyncSnapshot {
  const SyncSnapshot({
    required this.me,
    required this.syncedAt,
    required this.version,
    required this.config,
    required this.balance,
    required this.expenses,
    required this.groceries,
    required this.tasks,
    required this.notes,
    this.history = const [],
    required this.fxRates,
    required this.notificationPrefs,
  });

  final String me; // 'p1' | 'p2'
  final String syncedAt;
  final VersionCheckResult version;
  final AppConfig config;
  final BalanceSummary balance;
  final List<Expense> expenses;
  final List<GroceryItem> groceries;
  final List<TaskItem> tasks;
  final List<NoteItem> notes;
  final List<HistoryEntry> history;
  final Map<String, double> fxRates;
  final Map<String, bool> notificationPrefs;

  SyncSnapshot copyWith({
    String? syncedAt,
    VersionCheckResult? version,
    AppConfig? config,
    BalanceSummary? balance,
    List<Expense>? expenses,
    List<GroceryItem>? groceries,
    List<TaskItem>? tasks,
    List<NoteItem>? notes,
    List<HistoryEntry>? history,
    Map<String, double>? fxRates,
    Map<String, bool>? notificationPrefs,
  }) {
    final nextExpenses = expenses ?? this.expenses;
    final nextConfig = config ?? this.config;
    return SyncSnapshot(
      me: me,
      syncedAt: syncedAt ?? this.syncedAt,
      version: version ?? this.version,
      config: nextConfig,
      balance: balance ??
          BalanceSummary.computeFromExpenses(nextExpenses, currency: nextConfig.homeCurrency),
      expenses: nextExpenses,
      groceries: groceries ?? this.groceries,
      tasks: tasks ?? this.tasks,
      notes: notes ?? this.notes,
      history: history ?? this.history,
      fxRates: fxRates ?? this.fxRates,
      notificationPrefs: notificationPrefs ?? this.notificationPrefs,
    );
  }

  factory SyncSnapshot.fromJson(Map<String, dynamic> json) {
    final fxRaw = (json['fx_rates'] as Map<String, dynamic>?) ?? const {};
    final fx = <String, double>{
      for (final e in fxRaw.entries)
        e.key: (e.value is num ? (e.value as num).toDouble() : double.tryParse('${e.value}') ?? 1.0),
    };
    final prefsRaw = (json['notification_prefs'] as Map<String, dynamic>?) ?? const {};
    final prefs = <String, bool>{
      for (final e in prefsRaw.entries) e.key: e.value == true,
    };

    return SyncSnapshot(
      me: (json['me'] ?? 'p1').toString(),
      syncedAt: (json['synced_at'] ?? '').toString(),
      version: VersionCheckResult.fromJson(
        (json['version'] as Map<String, dynamic>?) ?? const {},
      ),
      config: AppConfig.fromJson(
        (json['config'] as Map<String, dynamic>?) ?? const {},
      ),
      balance: BalanceSummary.fromJson(
        (json['balance'] as Map<String, dynamic>?) ?? const {},
      ),
      expenses: ((json['expenses'] as List?) ?? const [])
          .map((e) => Expense.fromJson(e as Map<String, dynamic>))
          .toList(),
      groceries: ((json['groceries'] as List?) ?? const [])
          .map((e) => GroceryItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      tasks: ((json['tasks'] as List?) ?? const [])
          .map((e) => TaskItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      notes: ((json['notes'] as List?) ?? const [])
          .map((e) => NoteItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      history: ((json['history'] as List?) ?? const [])
          .map((e) => HistoryEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      fxRates: fx,
      notificationPrefs: prefs,
    );
  }

  Map<String, dynamic> toJson() => {
        'me': me,
        'synced_at': syncedAt,
        'version': version.toJson(),
        'config': config.toJson(),
        'balance': balance.toJson(),
        'expenses': expenses.map((e) => e.toJson()).toList(),
        'groceries': groceries.map((e) => e.toJson()).toList(),
        'tasks': tasks.map((e) => e.toJson()).toList(),
        'notes': notes.map((e) => e.toJson()).toList(),
        'history': history.map((e) => e.toJson()).toList(),
        'fx_rates': fxRates,
        'notification_prefs': notificationPrefs,
      };

  String encode() => jsonEncode(toJson());
  static SyncSnapshot decode(String raw) =>
      SyncSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

class PendingMutation {
  const PendingMutation({
    required this.id,
    required this.method,
    required this.path,
    this.body,
    required this.createdAt,
  });

  final String id;
  final String method; // 'POST' | 'PUT' | 'DELETE'
  final String path;
  final Map<String, dynamic>? body;
  final String createdAt;

  factory PendingMutation.fromJson(Map<String, dynamic> json) => PendingMutation(
        id: (json['id'] ?? '').toString(),
        method: (json['method'] ?? 'POST').toString(),
        path: (json['path'] ?? '').toString(),
        body: json['body'] as Map<String, dynamic>?,
        createdAt: (json['created_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'method': method,
        'path': path,
        'body': body,
        'created_at': createdAt,
      };
}

class PairingCredentials {
  const PairingCredentials({required this.baseUrl, required this.token});
  final String baseUrl;
  final String token;
}

class NotificationRuleDescriptor {
  const NotificationRuleDescriptor({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;

  static const defaults = [
    NotificationRuleDescriptor(
      id: 'task_due_reminder',
      label: 'Daily task reminders',
      description: 'Morning reminder for tasks assigned to you due today or overdue.',
    ),
    NotificationRuleDescriptor(
      id: 'task_assigned',
      label: 'Task assigned to you',
      description: 'Notify when your partner assigns a task to you, both, or either.',
    ),
    NotificationRuleDescriptor(
      id: 'task_completed',
      label: 'Task completed',
      description: 'Notify when your partner checks off a shared task.',
    ),
    NotificationRuleDescriptor(
      id: 'expense_added',
      label: 'New expense logged',
      description: 'Notify when your partner adds a shared expense.',
    ),
    NotificationRuleDescriptor(
      id: 'expense_settled',
      label: 'Balance settled up',
      description: 'Notify when your partner records a settlement.',
    ),
    NotificationRuleDescriptor(
      id: 'grocery_added_high',
      label: 'Urgent grocery item',
      description: 'Notify when your partner adds a High-priority grocery item.',
    ),
    NotificationRuleDescriptor(
      id: 'grocery_added_any',
      label: 'Any grocery item added',
      description: 'Notify on every new grocery item (even normal/low priority).',
    ),
    NotificationRuleDescriptor(
      id: 'note_added',
      label: 'New shared note',
      description: 'Notify when your partner creates a shared note or list entry.',
    ),
    NotificationRuleDescriptor(
      id: 'comment_added',
      label: 'New comment on expense or task',
      description: 'Notify when your partner comments on a shared expense or task.',
    ),
    NotificationRuleDescriptor(
      id: 'app_update_available',
      label: 'App update available',
      description: 'Notify when a new Duo Hub APK release is ready to install.',
    ),
  ];
}
