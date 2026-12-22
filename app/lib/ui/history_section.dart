import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class HistorySection extends ConsumerStatefulWidget {
  const HistorySection({
    super.key,
    required this.entityType,
    required this.entityId,
    this.fallbackCreatedAt,
    this.fallbackCreatedBy,
  });

  final String entityType; // 'expense' | 'task'
  final String entityId;
  final String? fallbackCreatedAt;
  final String? fallbackCreatedBy;

  @override
  ConsumerState<HistorySection> createState() => _HistorySectionState();
}

class _HistorySectionState extends ConsumerState<HistorySection> {
  final _commentCtrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _commentCtrl.clear();
    try {
      await ref.read(duoHubProvider.notifier).addComment(
            entityType: widget.entityType,
            entityId: widget.entityId,
            message: text,
          );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  static String _formatTimestamp(String iso) {
    if (iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('d MMM yyyy, HH:mm').format(dt);
  }

  static String _actorName(String actor, AppConfig cfg) => switch (actor) {
        'p1' => cfg.partnerAName,
        'p2' => cfg.partnerBName,
        _ => 'System',
      };

  static IconData _actionIcon(String action) => switch (action) {
        'created' => Icons.add_circle_outline,
        'edited' => Icons.edit_outlined,
        'completed' => Icons.check_circle_outline,
        'reopened' => Icons.replay,
        'archived' => Icons.archive_outlined,
        'deleted' => Icons.delete_outline,
        _ => Icons.chat_bubble_outline,
      };

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(duoHubProvider).snapshot;
    final cfg = snap?.config ?? AppConfig.defaults;
    final cs = Theme.of(context).colorScheme;

    final entries = (snap?.history ?? const <HistoryEntry>[])
        .where((h) => h.entityType == widget.entityType && h.entityId == widget.entityId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final hasCreatedEvent = entries.any((e) => e.action == 'created');
    final showFallbackCreated =
        !hasCreatedEvent && widget.fallbackCreatedAt != null && widget.fallbackCreatedAt!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Row(
          children: [
            Icon(Icons.history, size: 18, color: cs.primary),
            const SizedBox(width: 6),
            Text(
              'History & Comments',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            Text(
              '${entries.length + (showFallbackCreated ? 1 : 0)}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (showFallbackCreated)
          _TimelineEventRow(
            icon: Icons.add_circle_outline,
            actor: widget.fallbackCreatedBy != null
                ? _actorName(widget.fallbackCreatedBy!, cfg)
                : 'Recorded',
            timestamp: _formatTimestamp(widget.fallbackCreatedAt!),
            message: 'Created before detailed history was enabled',
          ),
        if (entries.isEmpty && !showFallbackCreated)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No activity or comments yet.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          )
        else
          ...entries.map((entry) {
            final actor = _actorName(entry.actor, cfg);
            final ts = _formatTimestamp(entry.createdAt);
            if (entry.action == 'comment') {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.chat_bubble_outline, size: 14, color: cs.primary),
                        const SizedBox(width: 6),
                        Text(
                          actor,
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        Text(
                          ts,
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      entry.message,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              );
            }
            return _TimelineEventRow(
              icon: _actionIcon(entry.action),
              actor: actor,
              timestamp: ts,
              message: entry.message,
            );
          }),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _commentCtrl,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _submitComment(),
                decoration: const InputDecoration(
                  hintText: 'Add a comment...',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Post comment',
              onPressed: _sending ? null : _submitComment,
              icon: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}

class _TimelineEventRow extends StatelessWidget {
  const _TimelineEventRow({
    required this.icon,
    required this.actor,
    required this.timestamp,
    required this.message,
  });

  final IconData icon;
  final String actor;
  final String timestamp;
  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: cs.onSurfaceVariant),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$actor · $timestamp',
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 1),
                Text(message, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
