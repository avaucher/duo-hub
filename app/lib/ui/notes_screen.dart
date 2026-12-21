import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  String _selectedTag = 'All';
  String _query = '';

  Future<void> _promptAddTag() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Note Tag'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Tag name',
            hintText: 'e.g. Gifts, Recipes, Books',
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
      await ref.read(duoHubProvider.notifier).addConfigListItem('note_tags', name);
      if (mounted) setState(() => _selectedTag = name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(duoHubProvider).snapshot;
    if (snap == null) return const Center(child: CircularProgressIndicator());

    final tags = snap.config.noteTags;
    final filtered = snap.notes.where((n) {
      if (_selectedTag != 'All' && n.tag.toLowerCase() != _selectedTag.toLowerCase()) {
        return false;
      }
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return n.title.toLowerCase().contains(q) || n.body.toLowerCase().contains(q);
      }
      return true;
    }).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });

    return RefreshIndicator(
      onRefresh: () => ref.read(duoHubProvider.notifier).syncNow(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          SearchBar(
            hintText: 'Search notes & lists...',
            leading: const Icon(Icons.search),
            onChanged: (v) => setState(() => _query = v.trim()),
            elevation: const WidgetStatePropertyAll(0),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: const Text('All'),
                  selected: _selectedTag == 'All',
                  onSelected: (_) => setState(() => _selectedTag = 'All'),
                ),
                const SizedBox(width: 8),
                ...tags.map(
                  (t) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(t),
                      selected: _selectedTag == t,
                      onSelected: (_) => setState(() => _selectedTag = t),
                    ),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('New tag'),
                  onPressed: _promptAddTag,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('No notes yet. Tap + to add restaurants, ideas, or info.')),
            )
          else
            ...filtered.map(
              (n) => Card.outlined(
                child: ListTile(
                  leading: Icon(
                    n.pinned ? Icons.push_pin : Icons.sticky_note_2_outlined,
                    color: n.pinned ? Theme.of(context).colorScheme.primary : null,
                  ),
                  title: Text(n.title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (n.body.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 4),
                          child: Text(n.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                        ),
                      Text(
                        n.tag,
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: Theme.of(context).colorScheme.primary),
                      ),
                    ],
                  ),
                  onTap: () => showNoteEditorSheet(context, ref, existing: n),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showNoteEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  NoteItem? existing,
}) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final cfg = snap.config;

  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final bodyCtrl = TextEditingController(text: existing?.body ?? '');
  final customTagCtrl = TextEditingController();
  var tag = existing?.tag ?? cfg.noteTags.first;
  var pinned = existing?.pinned ?? false;
  var addingCustomTag = false;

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
                    existing == null ? 'New Shared Note' : 'Edit Note',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: pinned ? 'Unpin' : 'Pin to Today dashboard',
                    icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
                    onPressed: () => setModalState(() => pinned = !pinned),
                  ),
                  if (existing != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await ref.read(duoHubProvider.notifier).deleteNote(existing.id);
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
                  labelText: 'Title',
                  hintText: 'e.g. Ristorante Da Luigi or Wi-Fi Guest Password',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: cfg.noteTags.contains(tag) ? tag : cfg.noteTags.first,
                decoration: const InputDecoration(
                  labelText: 'Tag',
                  border: OutlineInputBorder(),
                ),
                items: [
                  ...cfg.noteTags.map((t) => DropdownMenuItem(value: t, child: Text(t))),
                  const DropdownMenuItem(value: '__new__', child: Text('+ Add new tag...')),
                ],
                onChanged: (v) => setModalState(() {
                  if (v == '__new__') {
                    addingCustomTag = true;
                  } else if (v != null) {
                    addingCustomTag = false;
                    tag = v;
                  }
                }),
              ),
              if (addingCustomTag) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: customTagCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'New tag name',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: bodyCtrl,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Details',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  if (titleCtrl.text.trim().isEmpty) return;
                  final finalTag = addingCustomTag && customTagCtrl.text.trim().isNotEmpty
                      ? customTagCtrl.text.trim()
                      : tag;
                  Navigator.pop(ctx);
                  await ref.read(duoHubProvider.notifier).saveNote(
                        id: existing?.id,
                        title: titleCtrl.text.trim(),
                        body: bodyCtrl.text.trim(),
                        tag: finalTag,
                        pinned: pinned,
                      );
                },
                child: const Text('Save Note'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
