import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'history_section.dart';

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  String _filter = 'all'; // 'all' | 'mine' | 'theirs' | 'overdue'
  bool _showDone = false;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(duoHubProvider).snapshot;
    if (snap == null) return const Center(child: CircularProgressIndicator());

    final cs = Theme.of(context).colorScheme;
    final cfg = snap.config;
    final me = snap.me;
    final other = me == 'p1' ? 'p2' : 'p1';
    final todayYmd = DateFormat('yyyy-MM-dd').format(DateTime.now());

    final filtered = snap.tasks.where((t) {
      switch (_filter) {
        case 'mine':
          return t.assignee == me || t.assignee == 'both' || t.assignee == 'either';
        case 'theirs':
          return t.assignee == other || t.assignee == 'both';
        case 'overdue':
          return t.isOverdue(todayYmd);
        default:
          return true;
      }
    }).toList();

    final todo = filtered.where((t) => !t.isDone).toList()
      ..sort((a, b) {
        if (a.dueDate.isEmpty && b.dueDate.isEmpty) return a.title.compareTo(b.title);
        if (a.dueDate.isEmpty) return 1;
        if (b.dueDate.isEmpty) return -1;
        return a.dueDate.compareTo(b.dueDate);
      });
    final done = filtered.where((t) => t.isDone).toList();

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
                  selected: _filter == 'all',
                  onSelected: (_) => setState(() => _filter = 'all'),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Mine'),
                  selected: _filter == 'mine',
                  onSelected: (_) => setState(() => _filter = 'mine'),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: Text(cfg.partnerName(other)),
                  selected: _filter == 'theirs',
                  onSelected: (_) => setState(() => _filter = 'theirs'),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Overdue'),
                  selected: _filter == 'overdue',
                  onSelected: (_) => setState(() => _filter = 'overdue'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (todo.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('No open tasks for this filter.')),
            )
          else
            ...todo.map((t) {
              final overdue = t.isOverdue(todayYmd);
              final dueToday = t.isDueToday(todayYmd);
              final assigneeText = switch (t.assignee) {
                'p1' => cfg.partnerAName,
                'p2' => cfg.partnerBName,
                'both' => 'Both',
                _ => 'Either',
              };
              final datePart = t.dueDate.isEmpty
                  ? 'No due date'
                  : overdue
                      ? 'Overdue (${t.dueDate})'
                      : dueToday
                          ? 'Due today'
                          : 'Due ${t.dueDate}';

              return Card.outlined(
                child: ListTile(
                  onTap: () => showTaskDetailSheet(context, ref, t),
                  title: Row(
                    children: [
                      Expanded(child: Text(t.title)),
                      if (t.priority == 'high')
                        Icon(Icons.flag_rounded, size: 18, color: cs.error),
                    ],
                  ),
                  subtitle: Text(
                    '$assigneeText · $datePart${t.notes.isNotEmpty ? '\n${t.notes}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: overdue ? TextStyle(color: cs.error) : null,
                  ),
                  isThreeLine: t.notes.isNotEmpty,
                  trailing: Checkbox(
                    value: false,
                    onChanged: (_) => ref.read(duoHubProvider.notifier).toggleTask(t),
                  ),
                ),
              );
            }),
          if (done.isNotEmpty) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => setState(() => _showDone = !_showDone),
              icon: Icon(_showDone ? Icons.expand_less : Icons.expand_more),
              label: Text('Completed (${done.length})'),
            ),
            if (_showDone)
              ...done.map(
                (t) => Card.outlined(
                  child: ListTile(
                    onTap: () => showTaskDetailSheet(context, ref, t),
                    title: Text(
                      t.title,
                      style: const TextStyle(decoration: TextDecoration.lineThrough),
                    ),
                    subtitle: Text(t.dueDate.isNotEmpty ? 'Due ${t.dueDate}' : 'Done'),
                    trailing: Checkbox(
                      value: true,
                      onChanged: (_) => ref.read(duoHubProvider.notifier).toggleTask(t),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

Future<void> showTaskDetailSheet(
  BuildContext context,
  WidgetRef ref,
  TaskItem t,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (ctx, sheetRef, _) {
        final snap = sheetRef.watch(duoHubProvider).snapshot;
        final cfg = snap?.config ?? AppConfig.defaults;
        final cs = Theme.of(ctx).colorScheme;
        final matches = snap?.tasks.where((x) => x.id == t.id);
        final current = (matches != null && matches.isNotEmpty) ? matches.first : t;
        final todayYmd = DateFormat('yyyy-MM-dd').format(DateTime.now());
        final overdue = current.isOverdue(todayYmd);

        final assigneeText = switch (current.assignee) {
          'p1' => cfg.partnerAName,
          'p2' => cfg.partnerBName,
          'both' => 'Both',
          _ => 'Either',
        };
        final priorityLabel = switch (current.priority) {
          'high' => 'High priority',
          'low' => 'Low priority',
          _ => 'Normal priority',
        };

        return SafeArea(
          child: Padding(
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
                      Expanded(
                        child: Text(
                          current.title,
                          style: Theme.of(ctx)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete task',
                        icon: Icon(Icons.delete_outline, color: cs.error),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await sheetRef
                              .read(duoHubProvider.notifier)
                              .deleteTask(current.id);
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
                        avatar: const Icon(Icons.person_outline, size: 16),
                        label: Text(assigneeText),
                      ),
                      Chip(
                        avatar: Icon(
                          Icons.event,
                          size: 16,
                          color: overdue ? cs.onErrorContainer : null,
                        ),
                        backgroundColor: overdue ? cs.errorContainer : null,
                        label: Text(
                          current.dueDate.isEmpty
                              ? 'No due date'
                              : overdue
                                  ? 'Overdue (${current.dueDate})'
                                  : 'Due ${current.dueDate}',
                          style: overdue ? TextStyle(color: cs.onErrorContainer) : null,
                        ),
                      ),
                      Chip(
                        avatar: Icon(
                          Icons.flag_outlined,
                          size: 16,
                          color: current.priority == 'high' ? cs.onErrorContainer : null,
                        ),
                        backgroundColor:
                            current.priority == 'high' ? cs.errorContainer : null,
                        label: Text(
                          priorityLabel,
                          style: current.priority == 'high'
                              ? TextStyle(color: cs.onErrorContainer)
                              : null,
                        ),
                      ),
                    ],
                  ),
                  if (current.notes.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Notes',
                      style: Theme.of(ctx)
                          .textTheme
                          .labelMedium
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(current.notes, style: Theme.of(ctx).textTheme.bodyLarge),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'Created by ${cfg.partnerName(current.createdBy)} · Status: ${current.isDone ? 'Completed' : 'Open'}',
                    style: Theme.of(ctx)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await sheetRef
                                .read(duoHubProvider.notifier)
                                .toggleTask(current);
                          },
                          icon: Icon(current.isDone ? Icons.undo : Icons.check),
                          label: Text(current.isDone ? 'Reopen' : 'Mark Done'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            showTaskEditorSheet(context, ref, existing: current);
                          },
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit'),
                        ),
                      ),
                    ],
                  ),
                  HistorySection(
                    entityType: 'task',
                    entityId: current.id,
                    fallbackCreatedAt: current.updatedAt,
                    fallbackCreatedBy: current.createdBy,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

Future<void> showTaskEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  TaskItem? existing,
}) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final cfg = snap.config;

  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');
  var assignee = existing?.assignee ?? snap.me;
  var dueDate = existing?.dueDate ?? '';
  var priority = existing?.priority ?? 'normal';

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
                    existing == null ? 'New Shared Task' : 'Edit Task',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  if (existing != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await ref.read(duoHubProvider.notifier).deleteTask(existing.id);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                autofocus: existing == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Task',
                  hintText: 'e.g. Call landlord about heating',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(cfg.partnerAName),
                    selected: assignee == 'p1',
                    onSelected: (_) => setModalState(() => assignee = 'p1'),
                  ),
                  ChoiceChip(
                    label: Text(cfg.partnerBName),
                    selected: assignee == 'p2',
                    onSelected: (_) => setModalState(() => assignee = 'p2'),
                  ),
                  ChoiceChip(
                    label: const Text('Both'),
                    selected: assignee == 'both',
                    onSelected: (_) => setModalState(() => assignee = 'both'),
                  ),
                  ChoiceChip(
                    label: const Text('Either'),
                    selected: assignee == 'either',
                    onSelected: (_) => setModalState(() => assignee = 'either'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(dueDate) ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setModalState(() => dueDate = DateFormat('yyyy-MM-dd').format(picked));
                        }
                      },
                      icon: const Icon(Icons.event),
                      label: Text(dueDate.isEmpty ? 'Set due date (optional)' : 'Due: $dueDate'),
                    ),
                  ),
                  if (dueDate.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear date',
                      icon: const Icon(Icons.close),
                      onPressed: () => setModalState(() => dueDate = ''),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'high', label: Text('High')),
                  ButtonSegment(value: 'normal', label: Text('Normal')),
                  ButtonSegment(value: 'low', label: Text('Low')),
                ],
                selected: {priority},
                onSelectionChanged: (s) => setModalState(() => priority = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  if (titleCtrl.text.trim().isEmpty) return;
                  Navigator.pop(ctx);
                  await ref.read(duoHubProvider.notifier).saveTask(
                        id: existing?.id,
                        title: titleCtrl.text.trim(),
                        assignee: assignee,
                        dueDate: dueDate,
                        priority: priority,
                        status: existing?.status ?? 'todo',
                        notes: notesCtrl.text.trim(),
                      );
                },
                child: const Text('Save Task'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
