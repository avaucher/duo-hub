import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(duoHubProvider);
    final snap = state.snapshot;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (snap != null) ...[
            Card.outlined(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(snap.config.partnerName(snap.me)),
                subtitle: Text(
                  'Role: ${snap.me.toUpperCase()} · Currency: ${snap.config.homeCurrency}\n'
                  'Last synced: ${snap.syncedAt}',
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Notifications',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            ...NotificationRuleDescriptor.defaults.map((rule) {
              final enabled = snap.notificationPrefs[rule.id] ?? false;
              return SwitchListTile(
                title: Text(rule.label),
                subtitle: Text(rule.description),
                value: enabled,
                onChanged: (v) =>
                    ref.read(duoHubProvider.notifier).setNotificationPref(rule.id, v),
              );
            }),
            const Divider(height: 28),
            Text(
              'Customizable Lists (Synced to Sheet)',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            _EditableListSection(
              title: 'Stores',
              configKey: 'stores',
              items: snap.config.stores,
            ),
            _EditableListSection(
              title: 'Expense Categories',
              configKey: 'expense_categories',
              items: snap.config.expenseCategories,
            ),
            _EditableListSection(
              title: 'Note Tags',
              configKey: 'note_tags',
              items: snap.config.noteTags,
            ),
            const Divider(height: 28),
            ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: const Text('Archive completed items (>30 days)'),
              subtitle: const Text('Moves old checked-off groceries & tasks to the Archive tab'),
              onTap: () async {
                final msg = await ref.read(duoHubProvider.notifier).runArchiveNow();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                }
              },
            ),
          ],
          ListTile(
            leading: const Icon(Icons.system_update_alt),
            title: Text('App Version: v${state.appVersion}'),
            subtitle: Text(
              snap != null
                  ? 'Latest in Google Sheet: v${snap.config.latestVersion}'
                  : 'Sync to check latest version',
            ),
            trailing: state.downloadProgress != null
                ? SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(value: state.downloadProgress),
                  )
                : TextButton(
                    onPressed: () =>
                        ref.read(duoHubProvider.notifier).downloadAndInstallUpdate(),
                    child: const Text('Install APK'),
                  ),
          ),
          const Divider(height: 28),
          ListTile(
            leading: Icon(Icons.logout, color: cs.error),
            title: Text('Unpair This Phone', style: TextStyle(color: cs.error)),
            subtitle: const Text('Clears stored token and local cache on this device'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Unpair Phone?'),
                  content: const Text(
                    'You will need your pairing token or QR code to reconnect.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Unpair'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await ref.read(duoHubProvider.notifier).unpair();
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _EditableListSection extends ConsumerWidget {
  const _EditableListSection({
    required this.title,
    required this.configKey,
    required this.items,
  });

  final String title;
  final String configKey;
  final List<String> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add'),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final value = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Add to $title'),
                      content: TextField(
                        controller: ctrl,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(border: OutlineInputBorder()),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                          child: const Text('Add'),
                        ),
                      ],
                    ),
                  );
                  if (value != null && value.isNotEmpty) {
                    await ref.read(duoHubProvider.notifier).addConfigListItem(configKey, value);
                  }
                },
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: items
                .map(
                  (item) => InputChip(
                    label: Text(item),
                    onDeleted: items.length > 1
                        ? () => ref
                            .read(duoHubProvider.notifier)
                            .removeConfigListItem(configKey, item)
                        : null,
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}
