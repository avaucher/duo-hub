import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../state/app_state.dart';
import 'expenses_screen.dart';
import 'groceries_screen.dart';
import 'tasks_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onJumpToTab});
  final void Function(int tabIndex) onJumpToTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(duoHubProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final cs = Theme.of(context).colorScheme;
    final todayYmd = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final cfg = snap.config;
    final bal = snap.balance;

    // Positive netP1Chf means p2 owes p1
    final absAmt = bal.netP1Chf.abs();
    final String balanceHeadline;
    if (absAmt < 0.01) {
      balanceHeadline = 'All settled up!';
    } else if (bal.netP1Chf > 0) {
      balanceHeadline = snap.me == 'p1'
          ? '${cfg.partnerBName} owes you ${cfg.homeCurrency} ${absAmt.toStringAsFixed(2)}'
          : 'You owe ${cfg.partnerAName} ${cfg.homeCurrency} ${absAmt.toStringAsFixed(2)}';
    } else {
      balanceHeadline = snap.me == 'p2'
          ? '${cfg.partnerAName} owes you ${cfg.homeCurrency} ${absAmt.toStringAsFixed(2)}'
          : 'You owe ${cfg.partnerBName} ${cfg.homeCurrency} ${absAmt.toStringAsFixed(2)}';
    }

    final urgentGroceries =
        snap.groceries.where((g) => !g.isDone && g.priority == 'high').toList();
    final openGroceriesCount = snap.groceries.where((g) => !g.isDone).length;

    final dueTasks = snap.tasks
        .where((t) => !t.isDone && (t.isOverdue(todayYmd) || t.isDueToday(todayYmd)))
        .toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

    final pinnedNotes = snap.notes.where((n) => n.pinned).toList();

    return RefreshIndicator(
      onRefresh: () => ref.read(duoHubProvider.notifier).syncNow(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          // Balance Card
          Card.filled(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.account_balance_wallet, color: cs.onPrimaryContainer),
                      const SizedBox(width: 8),
                      Text(
                        'Shared Balance',
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(color: cs.onPrimaryContainer),
                      ),
                      const Spacer(),
                      Text(
                        'Total: ${cfg.homeCurrency} ${bal.totalSpentChf.toStringAsFixed(0)}',
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(color: cs.onPrimaryContainer),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    balanceHeadline,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.onPrimaryContainer,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => onJumpToTab(1),
                        child: const Text('Expenses'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => showTransferSheet(context, ref),
                        icon: const Icon(Icons.swap_horiz, size: 18),
                        label: const Text('Give / Transfer'),
                      ),
                      if (absAmt >= 0.01)
                        FilledButton(
                          onPressed: () => showSettleUpDialog(context, ref),
                          child: const Text('Settle Up'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Tasks Due Today / Overdue
          _SectionHeader(
            title: 'Tasks Due & Overdue',
            badge: '${dueTasks.length}',
            onSeeAll: () => onJumpToTab(3),
          ),
          if (dueTasks.isEmpty)
            const Card.outlined(
              child: ListTile(
                leading: Icon(Icons.celebration_outlined),
                title: Text('Nothing due today or overdue'),
              ),
            )
          else
            ...dueTasks.take(5).map((t) {
              final overdue = t.isOverdue(todayYmd);
              return Card.outlined(
                child: ListTile(
                  onTap: () => showTaskDetailSheet(context, ref, t),
                  title: Text(t.title),
                  subtitle: Text(
                    '${_assigneeLabel(t.assignee, cfg.partnerAName, cfg.partnerBName)} · ${overdue ? 'Overdue (${t.dueDate})' : 'Due today'}',
                    style: overdue ? TextStyle(color: cs.error, fontWeight: FontWeight.w600) : null,
                  ),
                  trailing: Checkbox(
                    value: t.isDone,
                    onChanged: (_) => ref.read(duoHubProvider.notifier).toggleTask(t),
                  ),
                ),
              );
            }),

          const SizedBox(height: 14),

          // Urgent Groceries
          _SectionHeader(
            title: 'Urgent Groceries',
            badge: '${urgentGroceries.length} urgent · $openGroceriesCount total',
            onSeeAll: () => onJumpToTab(2),
          ),
          if (urgentGroceries.isEmpty)
            Card.outlined(
              child: ListTile(
                leading: const Icon(Icons.shopping_basket_outlined),
                title: Text(openGroceriesCount == 0
                    ? 'Grocery list is empty'
                    : '$openGroceriesCount normal/low items waiting'),
                onTap: () => onJumpToTab(2),
              ),
            )
          else
            ...urgentGroceries.take(5).map((g) {
              final subtitleParts = [
                if (g.store.isNotEmpty) g.store,
                if (g.aisle.isNotEmpty) g.aisle,
                if (g.store.isEmpty && g.aisle.isEmpty && g.notes.isNotEmpty) g.notes,
              ];
              return Card.outlined(
                child: ListTile(
                  onTap: () => showGroceryDetailSheet(context, ref, g),
                  leading: Icon(Icons.priority_high, color: cs.error),
                  title: Text(g.qty.isNotEmpty ? '${g.item} (${g.qty})' : g.item),
                  subtitle: subtitleParts.isNotEmpty ? Text(subtitleParts.join(' · ')) : null,
                  trailing: Checkbox(
                    value: g.isDone,
                    onChanged: (_) => ref.read(duoHubProvider.notifier).toggleGrocery(g),
                  ),
                ),
              );
            }),

          if (pinnedNotes.isNotEmpty) ...[
            const SizedBox(height: 14),
            _SectionHeader(
              title: 'Pinned Notes',
              badge: '${pinnedNotes.length}',
              onSeeAll: () => onJumpToTab(4),
            ),
            ...pinnedNotes.take(3).map(
              (n) => Card.outlined(
                child: ListTile(
                  leading: const Icon(Icons.push_pin_outlined),
                  title: Text(n.title),
                  subtitle: n.body.isNotEmpty
                      ? Text(n.body, maxLines: 2, overflow: TextOverflow.ellipsis)
                      : Text(n.tag),
                  onTap: () => onJumpToTab(4),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _assigneeLabel(String assignee, String p1, String p2) => switch (assignee) {
        'p1' => p1,
        'p2' => p2,
        'both' => 'Both',
        _ => 'Either',
      };
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.badge, required this.onSeeAll});
  final String title;
  final String badge;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 8),
          Text(
            badge,
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const Spacer(),
          TextButton(onPressed: onSeeAll, child: const Text('See all')),
        ],
      ),
    );
  }
}
