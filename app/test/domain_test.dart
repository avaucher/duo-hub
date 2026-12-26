import 'package:duo_hub/models/models.dart';
import 'package:duo_hub/services/version_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VersionGate', () {
    test('patch mismatch returns non-blocking updateAvailable', () {
      final res = evaluateLocalVersionGate(
        currentVersion: '1.2.0',
        latestVersion: '1.2.4',
        downloadUrl: 'https://example.test/download/latest.apk',
      );
      expect(res.status, VersionGateStatus.updateAvailable);
    });

    test('minor or major mismatch returns blocking updateRequired', () {
      final minorBehind = evaluateLocalVersionGate(
        currentVersion: '1.1.9',
        latestVersion: '1.2.0',
        downloadUrl: 'https://example.test/download/latest.apk',
      );
      expect(minorBehind.status, VersionGateStatus.updateRequired);

      final majorBehind = evaluateLocalVersionGate(
        currentVersion: '1.9.9',
        latestVersion: '2.0.0',
        downloadUrl: 'https://example.test/download/latest.apk',
      );
      expect(majorBehind.status, VersionGateStatus.updateRequired);
    });
  });

  group('BalanceSummary', () {
    test('computes CHF balance accurately across expenses and settlements', () {
      const e1 = Expense(
        id: '1',
        date: '2026-12-20',
        title: 'Migros',
        origAmount: 100,
        origCurrency: 'CHF',
        fxRate: 1,
        amountChf: 100,
        paidBy: 'p1',
        splitType: '50/50',
        p1ShareChf: 50,
        p2ShareChf: 50,
        category: 'Groceries',
        notes: '',
        createdAt: '2026-12-20T10:00:00Z',
      );
      const settle = Expense(
        id: '2',
        date: '2026-12-21',
        title: 'Settlement',
        origAmount: 50,
        origCurrency: 'CHF',
        fxRate: 1,
        amountChf: 50,
        paidBy: 'p2',
        splitType: 'settlement',
        p1ShareChf: 50,
        p2ShareChf: 0,
        category: 'Settlement',
        notes: '',
        createdAt: '2026-12-21T10:00:00Z',
      );

      final before = BalanceSummary.computeFromExpenses([e1]);
      expect(before.netP1Chf, 50.0);
      expect(before.totalSpentChf, 100.0);

      final after = BalanceSummary.computeFromExpenses([e1, settle]);
      expect(after.netP1Chf, 0.0);
      expect(after.totalSpentChf, 100.0);
    });
  });

  group('HistoryEntry', () {
    test('round-trips history entry JSON cleanly', () {
      const entry = HistoryEntry(
        id: 'h1',
        entityType: 'task',
        entityId: 't1',
        action: 'comment',
        actor: 'p1',
        message: 'Done and verified!',
        createdAt: '2026-12-22T21:15:00Z',
      );
      final parsed = HistoryEntry.fromJson(entry.toJson());
      expect(parsed.id, 'h1');
      expect(parsed.entityType, 'task');
      expect(parsed.action, 'comment');
      expect(parsed.message, 'Done and verified!');
    });
  });

  group('GroceryItem', () {
    test('defaults store and aisle to empty when omitted or blank', () {
      final parsed = GroceryItem.fromJson({
        'id': 'g1',
        'item': 'Tofu',
        'status': 'todo',
      });
      expect(parsed.store, '');
      expect(parsed.aisle, '');

      final roundTripped = GroceryItem.fromJson(parsed.toJson());
      expect(roundTripped.store, '');
      expect(roundTripped.aisle, '');
    });
  });

  group('Expense helpers', () {
    Expense makeExpense({
      required String id,
      required String date,
      required String createdAt,
      double amountChf = 10,
      String paidBy = 'p1',
      String splitType = '50/50',
      double p1ShareChf = 5,
      double p2ShareChf = 5,
    }) =>
        Expense(
          id: id,
          date: date,
          title: id,
          origAmount: amountChf,
          origCurrency: 'CHF',
          fxRate: 1,
          amountChf: amountChf,
          paidBy: paidBy,
          splitType: splitType,
          p1ShareChf: p1ShareChf,
          p2ShareChf: p2ShareChf,
          category: 'Groceries',
          notes: '',
          createdAt: createdAt,
        );

    test('sortExpenses orders newest date first and same-day by parsed timestamp descending', () {
      final items = [
        makeExpense(id: 'older-day', date: '2026-12-22', createdAt: '2026-12-22T22:40:45.120Z'),
        makeExpense(id: 'same-day-first', date: '2026-12-26', createdAt: '2026-12-26T10:29:59Z'),
        makeExpense(
          id: 'same-day-half-sec-later',
          date: '2026-12-26',
          createdAt: '2026-12-26T10:29:59.501Z',
        ),
        makeExpense(id: 'same-day-latest', date: '2026-12-26', createdAt: '2026-12-26T10:48:29.602Z'),
      ];

      final sorted = sortExpenses(items);
      expect(
        sorted.map((e) => e.id).toList(),
        ['same-day-latest', 'same-day-half-sec-later', 'same-day-first', 'older-day'],
      );
    });

    test('sortExpenses falls back to reverse sheet order when createdAt is empty or equal', () {
      final items = [
        makeExpense(id: 'row-1', date: '2026-12-26', createdAt: ''),
        makeExpense(id: 'row-2', date: '2026-12-26', createdAt: ''),
        makeExpense(id: 'row-3', date: '2026-12-26', createdAt: ''),
      ];
      final sorted = sortExpenses(items);
      expect(sorted.map((e) => e.id).toList(), ['row-3', 'row-2', 'row-1']);
    });

    test('initialP1PercentText preserves saved percentage on edit', () {
      expect(initialP1PercentText(null), '50');
      expect(
        initialP1PercentText(
          makeExpense(
            id: 'pct10',
            date: '2026-12-26',
            createdAt: '',
            amountChf: 5.50,
            paidBy: 'p2',
            splitType: 'percent',
            p1ShareChf: 0.55,
            p2ShareChf: 4.95,
          ),
        ),
        '10',
      );
      expect(
        initialP1PercentText(
          makeExpense(
            id: 'pct125',
            date: '2026-12-26',
            createdAt: '',
            amountChf: 80.0,
            splitType: 'percent',
            p1ShareChf: 10.0,
            p2ShareChf: 70.0,
          ),
        ),
        '12.5',
      );
      expect(
        initialP1PercentText(
          makeExpense(
            id: 'full-other',
            date: '2026-12-26',
            createdAt: '',
            amountChf: 10.0,
            paidBy: 'p2',
            splitType: 'full_other',
            p1ShareChf: 10.0,
            p2ShareChf: 0.0,
          ),
        ),
        '100',
      );
    });

    test('shareFor returns correct share per partner', () {
      final e = makeExpense(
        id: 'e1',
        date: '2026-12-26',
        createdAt: '',
        amountChf: 5.50,
        splitType: 'percent',
        p1ShareChf: 0.55,
        p2ShareChf: 4.95,
      );
      expect(e.shareFor('p1'), 0.55);
      expect(e.shareFor('p2'), 4.95);
    });
  });
}
