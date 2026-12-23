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
}
