import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';
import 'expenses_screen.dart';
import 'groceries_screen.dart';
import 'home_screen.dart';
import 'notes_screen.dart';
import 'settings_screen.dart';
import 'tasks_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(duoHubProvider.notifier).syncNow();
    }
  }

  void _openQuickAdd() {
    switch (_tabIndex) {
      case 1:
        showExpenseEditorSheet(context, ref);
        break;
      case 2:
        showGroceryEditorSheet(context, ref);
        break;
      case 3:
        showTaskEditorSheet(context, ref);
        break;
      case 4:
        showNoteEditorSheet(context, ref);
        break;
      default:
        showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: const Text('Add Expense'),
                  onTap: () {
                    Navigator.pop(ctx);
                    showExpenseEditorSheet(context, ref);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: const Text('Give / Transfer Money'),
                  onTap: () {
                    Navigator.pop(ctx);
                    showTransferSheet(context, ref);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.shopping_cart_outlined),
                  title: const Text('Add Grocery Item'),
                  onTap: () {
                    Navigator.pop(ctx);
                    showGroceryEditorSheet(context, ref);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: const Text('Add Shared Task'),
                  onTap: () {
                    Navigator.pop(ctx);
                    showTaskEditorSheet(context, ref);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.sticky_note_2_outlined),
                  title: const Text('Add Shared Note'),
                  onTap: () {
                    Navigator.pop(ctx);
                    showNoteEditorSheet(context, ref);
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(duoHubProvider);

    // Blocking update gate when Major or Minor version in Google Sheet is ahead of this APK
    if (state.isUpdateBlocked) {
      return _BlockingUpdateScreen(state: state);
    }

    final titles = ['Today', 'Expenses', 'Groceries', 'Tasks', 'Notes'];
    final screens = [
      HomeScreen(onJumpToTab: (idx) => setState(() => _tabIndex = idx)),
      const ExpensesScreen(),
      const GroceriesScreen(),
      const TasksScreen(),
      const NotesScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
        actions: [
          if (state.pendingQueue.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Chip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.cloud_upload_outlined, size: 16),
                label: Text('${state.pendingQueue.length}'),
              ),
            ),
          IconButton(
            tooltip: 'Sync with Google Sheet',
            onPressed: state.isSyncing ? null : () => ref.read(duoHubProvider.notifier).syncNow(),
            icon: state.isSyncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(state.isOffline ? Icons.cloud_off : Icons.sync),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          if (state.showPatchBanner) _PatchUpdateBanner(state: state),
          if (state.isOffline)
            MaterialBanner(
              content: Text(
                state.pendingQueue.isEmpty
                    ? 'Offline mode — showing cached data.'
                    : 'Offline mode — ${state.pendingQueue.length} change(s) queued to sync.',
              ),
              leading: const Icon(Icons.wifi_off),
              actions: [
                TextButton(
                  onPressed: () => ref.read(duoHubProvider.notifier).syncNow(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(child: screens[_tabIndex]),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openQuickAdd,
        tooltip: 'Quick Add',
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Today'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Expenses',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_bag_outlined),
            selectedIcon: Icon(Icons.shopping_bag),
            label: 'Groceries',
          ),
          NavigationDestination(
            icon: Icon(Icons.task_alt_outlined),
            selectedIcon: Icon(Icons.task_alt),
            label: 'Tasks',
          ),
          NavigationDestination(
            icon: Icon(Icons.notes_outlined),
            selectedIcon: Icon(Icons.notes),
            label: 'Notes',
          ),
        ],
      ),
    );
  }
}

class _PatchUpdateBanner extends ConsumerWidget {
  const _PatchUpdateBanner({required this.state});
  final DuoHubState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ver = state.effectiveVersion!;
    final downloading = state.downloadProgress != null;
    return MaterialBanner(
      leading: const Icon(Icons.system_update_alt),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Patch update ${ver.latestVersion} available (current: ${ver.currentVersion}).'),
          if (downloading) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: state.downloadProgress),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: downloading ? null : () => ref.read(duoHubProvider.notifier).dismissPatchBanner(),
          child: const Text('Later'),
        ),
        FilledButton.tonal(
          onPressed: downloading
              ? null
              : () => ref.read(duoHubProvider.notifier).downloadAndInstallUpdate(),
          child: const Text('Update'),
        ),
      ],
    );
  }
}

class _BlockingUpdateScreen extends ConsumerWidget {
  const _BlockingUpdateScreen({required this.state});
  final DuoHubState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ver = state.effectiveVersion!;
    final cs = Theme.of(context).colorScheme;
    final downloading = state.downloadProgress != null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.system_update_rounded, size: 72, color: cs.primary),
                const SizedBox(height: 18),
                Text(
                  'Update Required',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  ver.message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Text(
                  'Installed: v${ver.currentVersion}  →  Latest: v${ver.latestVersion}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 24),
                if (downloading) ...[
                  LinearProgressIndicator(value: state.downloadProgress),
                  const SizedBox(height: 12),
                  Text('Downloading APK (${((state.downloadProgress ?? 0) * 100).round()}%)...'),
                ] else
                  FilledButton.icon(
                    onPressed: () => ref.read(duoHubProvider.notifier).downloadAndInstallUpdate(),
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Download & Install Update'),
                  ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: state.isSyncing ? null : () => ref.read(duoHubProvider.notifier).syncNow(),
                  child: const Text('Re-check Version'),
                ),
                if (state.lastError != null) ...[
                  const SizedBox(height: 10),
                  Text(state.lastError!, textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
