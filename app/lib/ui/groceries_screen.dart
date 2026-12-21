import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class GroceriesScreen extends ConsumerStatefulWidget {
  const GroceriesScreen({super.key});

  @override
  ConsumerState<GroceriesScreen> createState() => _GroceriesScreenState();
}

class _GroceriesScreenState extends ConsumerState<GroceriesScreen> {
  String _selectedStore = 'All';
  bool _showDone = false;

  Future<void> _promptAddStore() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add New Store'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Store name',
            hintText: 'e.g. Lidl, Aldi, Bio Shop',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(duoHubProvider.notifier).addConfigListItem('stores', name);
      if (mounted) setState(() => _selectedStore = name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(duoHubProvider).snapshot;
    if (snap == null) return const Center(child: CircularProgressIndicator());

    final cs = Theme.of(context).colorScheme;
    final stores = snap.config.stores;
    final filtered = snap.groceries.where((g) {
      if (_selectedStore != 'All' && g.store.toLowerCase() != _selectedStore.toLowerCase()) {
        return false;
      }
      return true;
    }).toList();

    final todo = filtered.where((g) => !g.isDone).toList()
      ..sort((a, b) {
        final pCmp = _prioRank(a.priority).compareTo(_prioRank(b.priority));
        if (pCmp != 0) return pCmp;
        return a.aisle.compareTo(b.aisle);
      });
    final done = filtered.where((g) => g.isDone).toList();

    // Group active items by aisle
    final byAisle = <String, List<GroceryItem>>{};
    for (final g in todo) {
      byAisle.putIfAbsent(g.aisle, () => []).add(g);
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(duoHubProvider.notifier).syncNow(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: const Text('All'),
                  selected: _selectedStore == 'All',
                  onSelected: (_) => setState(() => _selectedStore = 'All'),
                ),
                const SizedBox(width: 8),
                ...stores.map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(s),
                      selected: _selectedStore == s,
                      onSelected: (_) => setState(() => _selectedStore = s),
                    ),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('New store'),
                  onPressed: _promptAddStore,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (todo.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('Nothing to buy here. Tap + to add an item.')),
            )
          else
            for (final entry in byAisle.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4, left: 4),
                child: Text(
                  entry.key,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              ...entry.value.map(
                (g) => Card.outlined(
                  child: ListTile(
                    onTap: () => showGroceryDetailSheet(context, ref, g),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(g.qty.isNotEmpty ? '${g.item} · ${g.qty}' : g.item),
                        ),
                        if (g.priority == 'high')
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: cs.errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Urgent',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: cs.onErrorContainer),
                            ),
                          ),
                      ],
                    ),
                    subtitle: Text(
                      g.notes.isNotEmpty ? '${g.store} · ${g.notes}' : g.store,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Checkbox(
                      value: g.isDone,
                      onChanged: (_) => ref.read(duoHubProvider.notifier).toggleGrocery(g),
                    ),
                  ),
                ),
              ),
            ],
          if (done.isNotEmpty) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => setState(() => _showDone = !_showDone),
              icon: Icon(_showDone ? Icons.expand_less : Icons.expand_more),
              label: Text('Checked off (${done.length})'),
            ),
            if (_showDone)
              ...done.map(
                (g) => Card.outlined(
                  child: ListTile(
                    onTap: () => showGroceryDetailSheet(context, ref, g),
                    title: Text(
                      g.item,
                      style: const TextStyle(decoration: TextDecoration.lineThrough),
                    ),
                    subtitle: Text('${g.store} · ${g.aisle}'),
                    trailing: Checkbox(
                      value: true,
                      onChanged: (_) => ref.read(duoHubProvider.notifier).toggleGrocery(g),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static int _prioRank(String p) => switch (p) {
        'high' => 0,
        'normal' => 1,
        _ => 2,
      };
}

Future<void> showGroceryDetailSheet(
  BuildContext context,
  WidgetRef ref,
  GroceryItem g,
) async {
  final snap = ref.read(duoHubProvider).snapshot;
  final cfg = snap?.config ?? AppConfig.defaults;
  final cs = Theme.of(context).colorScheme;
  final priorityLabel = switch (g.priority) {
    'high' => 'Urgent',
    'low' => 'Whenever',
    _ => 'Normal',
  };

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    g.item,
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Delete item',
                  icon: Icon(Icons.delete_outline, color: cs.error),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await ref.read(duoHubProvider.notifier).deleteGrocery(g.id);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(Icons.storefront_outlined, size: 16),
                  label: Text(g.store),
                ),
                Chip(
                  avatar: const Icon(Icons.category_outlined, size: 16),
                  label: Text(g.aisle),
                ),
                Chip(
                  backgroundColor: g.priority == 'high' ? cs.errorContainer : null,
                  label: Text(
                    priorityLabel,
                    style: g.priority == 'high' ? TextStyle(color: cs.onErrorContainer) : null,
                  ),
                ),
                if (g.qty.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.numbers, size: 16),
                    label: Text(g.qty),
                  ),
              ],
            ),
            if (g.notes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Notes',
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              SelectableText(g.notes, style: Theme.of(ctx).textTheme.bodyLarge),
            ],
            const SizedBox(height: 14),
            Text(
              'Added by ${cfg.partnerName(g.addedBy)} · Status: ${g.isDone ? 'Checked off' : 'To buy'}',
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await ref.read(duoHubProvider.notifier).toggleGrocery(g);
                    },
                    icon: Icon(g.isDone ? Icons.undo : Icons.check),
                    label: Text(g.isDone ? 'Mark To Buy' : 'Mark Done'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      showGroceryEditorSheet(context, ref, existing: g);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showGroceryEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  GroceryItem? existing,
}) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final cfg = snap.config;

  final itemCtrl = TextEditingController(text: existing?.item ?? '');
  final qtyCtrl = TextEditingController(text: existing?.qty ?? '');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');
  final customStoreCtrl = TextEditingController();

  var priority = existing?.priority ?? 'normal';
  var aisle = existing?.aisle ?? cfg.aisles.first;
  var store = existing?.store ?? cfg.stores.first;
  var addingCustomStore = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    existing == null ? 'Add Grocery Item' : 'Edit Grocery Item',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  if (existing != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await ref.read(duoHubProvider.notifier).deleteGrocery(existing.id);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: itemCtrl,
                      autofocus: existing == null,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Item',
                        hintText: 'e.g. Oat milk',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Qty',
                        hintText: '2x / 500g',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'high', label: Text('Urgent')),
                  ButtonSegment(value: 'normal', label: Text('Normal')),
                  ButtonSegment(value: 'low', label: Text('Whenever')),
                ],
                selected: {priority},
                onSelectionChanged: (s) => setModalState(() => priority = s.first),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: cfg.stores.contains(store) ? store : cfg.stores.first,
                      decoration: const InputDecoration(
                        labelText: 'Store',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        ...cfg.stores.map((s) => DropdownMenuItem(value: s, child: Text(s))),
                        const DropdownMenuItem(value: '__new__', child: Text('+ Add new store...')),
                      ],
                      onChanged: (v) => setModalState(() {
                        if (v == '__new__') {
                          addingCustomStore = true;
                        } else if (v != null) {
                          addingCustomStore = false;
                          store = v;
                        }
                      }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: cfg.aisles.contains(aisle) ? aisle : cfg.aisles.first,
                      decoration: const InputDecoration(
                        labelText: 'Aisle / Category',
                        border: OutlineInputBorder(),
                      ),
                      items: cfg.aisles
                          .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                          .toList(),
                      onChanged: (v) => setModalState(() => aisle = v ?? aisle),
                    ),
                  ),
                ],
              ),
              if (addingCustomStore) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: customStoreCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'New store name',
                    hintText: 'e.g. Aldi, Bakery, Bio Shop',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'e.g. Blue carton, bio if available',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  if (itemCtrl.text.trim().isEmpty) return;
                  final finalStore =
                      addingCustomStore && customStoreCtrl.text.trim().isNotEmpty
                          ? customStoreCtrl.text.trim()
                          : store;
                  Navigator.pop(ctx);
                  await ref.read(duoHubProvider.notifier).saveGrocery(
                        id: existing?.id,
                        item: itemCtrl.text.trim(),
                        qty: qtyCtrl.text.trim(),
                        priority: priority,
                        aisle: aisle,
                        store: finalStore,
                        notes: notesCtrl.text.trim(),
                        status: existing?.status ?? 'todo',
                      );
                },
                child: const Text('Save Item'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
