import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  buildExpenseRecord,
  calculateBalance,
  computeExpenseSplit,
  evaluateVersionGate,
  parseSemver,
} from '../src/domain.ts';
import { asDateString } from '../src/sheets.ts';

describe('parseSemver & evaluateVersionGate', () => {
  it('parses standard semver strings with optional v prefix and build metadata', () => {
    assert.deepEqual(parseSemver('1.2.3'), { major: 1, minor: 2, patch: 3 });
    assert.deepEqual(parseSemver('v2.0.15+42'), { major: 2, minor: 0, patch: 15 });
    assert.equal(parseSemver('invalid'), null);
  });

  it('returns up_to_date when current equals or exceeds latest', () => {
    assert.equal(evaluateVersionGate('1.2.3', '1.2.3', '/dl').status, 'up_to_date');
    assert.equal(evaluateVersionGate('1.2.4', '1.2.3', '/dl').status, 'up_to_date');
    assert.equal(evaluateVersionGate('2.0.0', '1.9.9', '/dl').status, 'up_to_date');
  });

  it('returns update_available (non-blocking) when only patch is behind', () => {
    const res = evaluateVersionGate('1.2.0', '1.2.3', '/download/latest.apk');
    assert.equal(res.status, 'update_available');
    assert.equal(res.download_url, '/download/latest.apk');
  });

  it('returns update_required (blocking) when minor or major is behind', () => {
    assert.equal(evaluateVersionGate('1.1.9', '1.2.0', '/dl').status, 'update_required');
    assert.equal(evaluateVersionGate('1.9.9', '2.0.0', '/dl').status, 'update_required');
  });
});

describe('computeExpenseSplit & calculateBalance', () => {
  it('splits 50/50 cleanly including odd Rappen remainder assigned to payer', () => {
    const even = computeExpenseSplit({ amountChf: 50, paidBy: 'p1', splitType: '50/50' });
    assert.deepEqual(even, { amount_chf: 50, p1_share_chf: 25, p2_share_chf: 25 });

    const oddP1 = computeExpenseSplit({ amountChf: 10.01, paidBy: 'p1', splitType: '50/50' });
    assert.deepEqual(oddP1, { amount_chf: 10.01, p1_share_chf: 5.01, p2_share_chf: 5.0 });

    const oddP2 = computeExpenseSplit({ amountChf: 10.01, paidBy: 'p2', splitType: '50/50' });
    assert.deepEqual(oddP2, { amount_chf: 10.01, p1_share_chf: 5.0, p2_share_chf: 5.01 });
  });

  it('splits by percentage accurately', () => {
    const res = computeExpenseSplit({
      amountChf: 100,
      paidBy: 'p1',
      splitType: 'percent',
      p1Percent: 60,
    });
    assert.deepEqual(res, { amount_chf: 100, p1_share_chf: 60, p2_share_chf: 40 });
  });

  it('validates and computes exact splits', () => {
    const res = computeExpenseSplit({
      amountChf: 45.5,
      paidBy: 'p2',
      splitType: 'exact',
      p1ShareChf: 15.5,
      p2ShareChf: 30.0,
    });
    assert.deepEqual(res, { amount_chf: 45.5, p1_share_chf: 15.5, p2_share_chf: 30.0 });

    assert.throws(() =>
      computeExpenseSplit({
        amountChf: 50,
        paidBy: 'p1',
        splitType: 'exact',
        p1ShareChf: 10,
        p2ShareChf: 10,
      }),
    );
  });

  it('converts foreign currencies to CHF and tracks live net balance + settlement', () => {
    // Partner A pays EUR 100 at 0.94 -> CHF 94.00 split 50/50 => p2 owes p1 CHF 47.00
    const e1 = buildExpenseRecord(
      {
        id: 'e1',
        title: 'Dinner in Milan',
        orig_amount: 100,
        orig_currency: 'EUR',
        paid_by: 'p1',
        split_type: '50/50',
        category: 'Dining',
      },
      0.94,
    );
    assert.equal(e1.amount_chf, 94);
    assert.equal(e1.p1_share_chf, 47);
    assert.equal(e1.p2_share_chf, 47);

    // Partner B pays CHF 20.00 100% for Partner A => p1 owes p2 CHF 20.00 => net p2 owes p1 CHF 27.00
    const e2 = buildExpenseRecord(
      {
        id: 'e2',
        title: 'Pharmacy',
        orig_amount: 20,
        orig_currency: 'CHF',
        paid_by: 'p2',
        split_type: 'full_other',
      },
      1,
    );

    const beforeSettle = calculateBalance([e1, e2]);
    assert.equal(beforeSettle.net_p1_chf, 27);
    assert.equal(beforeSettle.total_spent_chf, 114);

    // Partner B settles CHF 27.00 -> net balance returns to 0.00, total_spent stays 114
    const settlement = buildExpenseRecord(
      {
        id: 's1',
        title: 'Settle up',
        orig_amount: 27,
        orig_currency: 'CHF',
        paid_by: 'p2',
        split_type: 'settlement',
      },
      1,
    );
    const afterSettle = calculateBalance([e1, e2, settlement]);
    assert.equal(afterSettle.net_p1_chf, 0);
    assert.equal(afterSettle.total_spent_chf, 114);

    // Direct transfer from Partner A to Partner B adjusts balance without inflating total_spent
    const transfer = buildExpenseRecord(
      {
        id: 'tr1',
        title: 'Transfer: Alain → Cris',
        orig_amount: 50,
        orig_currency: 'CHF',
        paid_by: 'p1',
        split_type: 'transfer',
      },
      1,
    );
    assert.equal(transfer.category, 'Transfer');
    const afterTransfer = calculateBalance([e1, e2, settlement, transfer]);
    assert.equal(afterTransfer.net_p1_chf, 50);
    assert.equal(afterTransfer.total_spent_chf, 114);
  });
});

describe('asDateString', () => {
  it('converts Google Sheets date serial numbers and preserves ISO strings', () => {
    assert.equal(asDateString(46377), '2026-12-21');
    assert.equal(asDateString('46377'), '2026-12-21');
    assert.equal(asDateString('2026-12-21'), '2026-12-21');
    assert.equal(asDateString(''), '');
  });
});
