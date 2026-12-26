import 'package:duo_hub/models/models.dart';
import 'package:duo_hub/state/app_state.dart';
import 'package:duo_hub/ui/expenses_screen.dart';
import 'package:duo_hub/ui/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _StaticDuoHubController extends DuoHubController {
  _StaticDuoHubController(this._snapshot);
  final SyncSnapshot _snapshot;

  @override
  DuoHubState build() => DuoHubState(
        initialized: true,
        appVersion: '1.1.4',
        snapshot: _snapshot,
      );
}

SyncSnapshot _sampleSnapshot({
  String me = 'p1',
  List<Expense> expenses = const [],
  List<GroceryItem> groceries = const [],
  List<TaskItem> tasks = const [],
}) {
  return SyncSnapshot(
    me: me,
    syncedAt: '2026-12-26T10:50:00Z',
    version: const VersionCheckResult(
      status: VersionGateStatus.upToDate,
      currentVersion: '1.1.4',
      latestVersion: '1.1.4',
      downloadUrl: '',
      message: '',
    ),
    config: const AppConfig(
      latestVersion: '1.1.4',
      apkDownloadUrl: '',
      homeCurrency: 'CHF',
      partnerAName: 'Alain',
      partnerBName: 'Cris',
      stores: ['Migros', 'Coop'],
      aisles: ['Produce', 'Other'],
      expenseCategories: ['Groceries', 'Dining', 'Other'],
      noteTags: ['Ideas'],
    ),
    balance: BalanceSummary.computeFromExpenses(expenses),
    expenses: expenses,
    groceries: groceries,
    tasks: tasks,
    notes: const [],
    history: const [],
    fxRates: const {'CHF': 1.0, 'EUR': 0.93},
    notificationPrefs: const {},
  );
}

void main() {
  group('HomeScreen (Summary)', () {
    testWidgets('shows Tasks and Groceries (not only due/urgent) and opens Expenses on balance tap',
        (tester) async {
      final snap = _sampleSnapshot(
        expenses: const [
          Expense(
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
          ),
        ],
        tasks: const [
          TaskItem(
            id: 't1',
            title: 'Book flights',
            assignee: 'p1',
            dueDate: '',
            priority: 'normal',
            status: 'todo',
            notes: '',
            createdBy: 'p1',
            updatedAt: '2026-12-26T09:00:00Z',
          ),
          TaskItem(
            id: 't2',
            title: 'Already done task',
            assignee: 'p1',
            dueDate: '',
            priority: 'normal',
            status: 'done',
            notes: '',
            createdBy: 'p1',
            updatedAt: '2026-12-26T09:00:00Z',
          ),
        ],
        groceries: const [
          GroceryItem(
            id: 'g1',
            item: 'Oat milk',
            qty: '2x',
            priority: 'normal',
            aisle: '',
            store: 'Migros',
            notes: '',
            status: 'todo',
            addedBy: 'p1',
            updatedAt: '2026-12-26T09:00:00Z',
          ),
          GroceryItem(
            id: 'g2',
            item: 'Done item',
            qty: '',
            priority: 'high',
            aisle: '',
            store: '',
            notes: '',
            status: 'done',
            addedBy: 'p1',
            updatedAt: '2026-12-26T09:00:00Z',
          ),
        ],
      );

      int? jumpedTab;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            duoHubProvider.overrideWith(() => _StaticDuoHubController(snap)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: HomeScreen(onJumpToTab: (idx) => jumpedTab = idx),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Section headers are Tasks and Groceries (not Tasks Due & Overdue / Urgent Groceries).
      expect(find.text('Tasks'), findsOneWidget);
      expect(find.text('Tasks Due & Overdue'), findsNothing);
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Urgent Groceries'), findsNothing);

      // Non-due task and normal-priority grocery appear; done items do not.
      expect(find.text('Book flights'), findsOneWidget);
      expect(find.text('Already done task'), findsNothing);
      expect(find.text('Oat milk (2x)'), findsOneWidget);
      expect(find.text('Done item'), findsNothing);

      // Total spent is not shown on the Shared Balance card.
      expect(find.textContaining('Total:'), findsNothing);

      // Tapping on the Shared Balance card jumps directly to the Expenses tab (index 1).
      await tester.tap(find.text('Shared Balance'));
      await tester.pumpAndSettle();
      expect(jumpedTab, 1);
    });
  });

  group('ExpensesScreen', () {
    testWidgets('hides Total spent, sorts same-day items newest-first, and shows user share',
        (tester) async {
      final snap = _sampleSnapshot(
        me: 'p2',
        expenses: const [
          Expense(
            id: 'e-earlier',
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
          ),
          Expense(
            id: 'e-later',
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
          ),
          Expense(
            id: 'e-transfer',
            date: '2026-12-22',
            title: 'Transfer: Alain → Cris',
            origAmount: 20,
            origCurrency: 'CHF',
            fxRate: 1,
            amountChf: 20,
            paidBy: 'p1',
            splitType: 'transfer',
            p1ShareChf: 0,
            p2ShareChf: 20,
            category: 'Transfer',
            notes: '',
            createdAt: '2026-12-22T22:40:45.120Z',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            duoHubProvider.overrideWith(() => _StaticDuoHubController(snap)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ExpensesScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Total spent is removed.
      expect(find.textContaining('Total spent'), findsNothing);

      // Same-day items appear newest-first: Cake knife above Migros.
      final cakeY = tester.getTopLeft(find.text('Cake knife')).dy;
      final migrosY = tester.getTopLeft(find.text('Migros')).dy;
      expect(cakeY, lessThan(migrosY));

      // Shows p2's share directly on regular expenses, and not on transfers.
      expect(find.text('Your share: CHF 4.95'), findsOneWidget);
      expect(find.text('Your share: CHF 27.50'), findsOneWidget);
      expect(find.text('Your share: CHF 20.00'), findsNothing);

      // Tapping Cake knife -> Edit Expense prefills 10% (not 50%).
      await tester.tap(find.text('Cake knife'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Expense'));
      await tester.pumpAndSettle();

      final pctField = tester.widget<TextField>(
        find.widgetWithText(TextField, "Alain's percentage (0–100)"),
      );
      expect(pctField.controller?.text, '10');
    });
  });
}
