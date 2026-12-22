import type {
  BalanceSummary,
  Expense,
  ExpenseInput,
  PartnerId,
  SplitType,
  VersionCheckResult,
} from './types.ts';

export interface ParsedSemver {
  major: number;
  minor: number;
  patch: number;
}

export function parseSemver(version: string): ParsedSemver | null {
  const cleaned = version.trim().replace(/^v/i, '').split('+')[0].split('-')[0];
  const parts = cleaned.split('.');
  if (parts.length !== 3) return null;
  const nums = parts.map((p) => (/^\d+$/.test(p) ? Number(p) : NaN));
  if (nums.some((n) => !Number.isFinite(n))) return null;
  return { major: nums[0], minor: nums[1], patch: nums[2] };
}

/**
 * Evaluates app version against Config.latest_version from the Google Sheet:
 * - Major or minor behind -> 'update_required' (app blocks and prompts update)
 * - Only patch behind -> 'update_available' (app works normally, shows update banner)
 * - Same or newer -> 'up_to_date'
 */
export function evaluateVersionGate(
  currentVersion: string | null | undefined,
  latestVersion: string,
  downloadUrl: string,
): VersionCheckResult {
  const latest = parseSemver(latestVersion);
  const current = currentVersion ? parseSemver(currentVersion) : null;

  if (!latest || !current) {
    return {
      status: 'up_to_date',
      current_version: currentVersion ?? 'unknown',
      latest_version: latestVersion,
      download_url: downloadUrl,
      message: 'Version check skipped.',
    };
  }

  if (
    current.major < latest.major ||
    (current.major === latest.major && current.minor < latest.minor)
  ) {
    return {
      status: 'update_required',
      current_version: `${current.major}.${current.minor}.${current.patch}`,
      latest_version: `${latest.major}.${latest.minor}.${latest.patch}`,
      download_url: downloadUrl,
      message: `Version ${latest.major}.${latest.minor}.${latest.patch} is required to stay compatible with the spreadsheet.`,
    };
  }

  if (
    current.major === latest.major &&
    current.minor === latest.minor &&
    current.patch < latest.patch
  ) {
    return {
      status: 'update_available',
      current_version: `${current.major}.${current.minor}.${current.patch}`,
      latest_version: `${latest.major}.${latest.minor}.${latest.patch}`,
      download_url: downloadUrl,
      message: `Patch update ${latest.major}.${latest.minor}.${latest.patch} is available.`,
    };
  }

  return {
    status: 'up_to_date',
    current_version: `${current.major}.${current.minor}.${current.patch}`,
    latest_version: `${latest.major}.${latest.minor}.${latest.patch}`,
    download_url: downloadUrl,
    message: 'App is up to date.',
  };
}

export function roundMoney(value: number): number {
  return Math.round(value * 100) / 100;
}

export function toRappen(amount: number): number {
  return Math.round(amount * 100);
}

export function fromRappen(rappen: number): number {
  return Math.round(rappen) / 100;
}

export interface ComputedSplit {
  amount_chf: number;
  p1_share_chf: number;
  p2_share_chf: number;
}

/**
 * Computes exact Rappen-accurate shares in CHF so p1_share_chf + p2_share_chf === amount_chf.
 */
export function computeExpenseSplit(params: {
  amountChf: number;
  paidBy: PartnerId;
  splitType: SplitType;
  p1ShareChf?: number;
  p2ShareChf?: number;
  p1Percent?: number;
}): ComputedSplit {
  const totalRappen = toRappen(params.amountChf);
  if (!Number.isFinite(totalRappen) || totalRappen <= 0) {
    throw new Error('Expense amount must be greater than 0.');
  }

  let p1Rappen: number;
  let p2Rappen: number;

  switch (params.splitType) {
    case '50/50': {
      const half = Math.floor(totalRappen / 2);
      const remainder = totalRappen - half * 2;
      if (params.paidBy === 'p1') {
        p1Rappen = half + remainder;
        p2Rappen = half;
      } else {
        p1Rappen = half;
        p2Rappen = half + remainder;
      }
      break;
    }

    case 'percent': {
      const pct = params.p1Percent;
      if (pct === undefined || !Number.isFinite(pct) || pct < 0 || pct > 100) {
        throw new Error('p1_percent must be between 0 and 100 for percent splits.');
      }
      p1Rappen = Math.round((totalRappen * pct) / 100);
      p2Rappen = totalRappen - p1Rappen;
      break;
    }

    case 'exact': {
      if (params.p1ShareChf === undefined && params.p2ShareChf === undefined) {
        throw new Error('Exact split requires p1_share_chf and/or p2_share_chf.');
      }
      if (params.p1ShareChf !== undefined && params.p2ShareChf !== undefined) {
        p1Rappen = toRappen(params.p1ShareChf);
        p2Rappen = toRappen(params.p2ShareChf);
        if (p1Rappen < 0 || p2Rappen < 0) {
          throw new Error('Split shares cannot be negative.');
        }
        const diff = Math.abs(p1Rappen + p2Rappen - totalRappen);
        if (diff > 2) {
          throw new Error(
            `Exact shares (${fromRappen(p1Rappen)} + ${fromRappen(p2Rappen)}) must sum to ${fromRappen(totalRappen)} CHF.`,
          );
        }
        // Absorb at most 1-2 Rappen rounding drift into p2
        p2Rappen = totalRappen - p1Rappen;
      } else if (params.p1ShareChf !== undefined) {
        p1Rappen = toRappen(params.p1ShareChf);
        if (p1Rappen < 0 || p1Rappen > totalRappen) {
          throw new Error('p1_share_chf must be between 0 and total CHF amount.');
        }
        p2Rappen = totalRappen - p1Rappen;
      } else {
        p2Rappen = toRappen(params.p2ShareChf!);
        if (p2Rappen < 0 || p2Rappen > totalRappen) {
          throw new Error('p2_share_chf must be between 0 and total CHF amount.');
        }
        p1Rappen = totalRappen - p2Rappen;
      }
      break;
    }

    case 'full_other':
    case 'transfer':
    case 'settlement': {
      if (params.paidBy === 'p1') {
        p1Rappen = 0;
        p2Rappen = totalRappen;
      } else {
        p1Rappen = totalRappen;
        p2Rappen = 0;
      }
      break;
    }

    default:
      throw new Error(`Unsupported split_type: ${String(params.splitType)}`);
  }

  return {
    amount_chf: fromRappen(totalRappen),
    p1_share_chf: fromRappen(p1Rappen),
    p2_share_chf: fromRappen(p2Rappen),
  };
}

export function buildExpenseRecord(
  input: ExpenseInput,
  fxRate: number,
  homeCurrency = 'CHF',
  nowIso = new Date().toISOString(),
): Expense {
  const title = input.title?.trim();
  if (!title) throw new Error('Expense title is required.');
  if (!Number.isFinite(input.orig_amount) || input.orig_amount <= 0) {
    throw new Error('orig_amount must be a positive number.');
  }
  if (!Number.isFinite(fxRate) || fxRate <= 0) {
    throw new Error('fx_rate must be a positive number.');
  }

  const origCurrency = (input.orig_currency || homeCurrency).toUpperCase().trim();
  const effectiveRate = origCurrency === homeCurrency ? 1 : fxRate;
  const amountChf = roundMoney(input.orig_amount * effectiveRate);

  const split = computeExpenseSplit({
    amountChf,
    paidBy: input.paid_by,
    splitType: input.split_type,
    p1ShareChf: input.p1_share_chf,
    p2ShareChf: input.p2_share_chf,
    p1Percent: input.p1_percent,
  });

  return {
    id: input.id?.trim() || crypto.randomUUID(),
    date: input.date?.trim() || nowIso.slice(0, 10),
    title,
    orig_amount: roundMoney(input.orig_amount),
    orig_currency: origCurrency,
    fx_rate: Math.round(effectiveRate * 1000000) / 1000000,
    amount_chf: split.amount_chf,
    paid_by: input.paid_by,
    split_type: input.split_type,
    p1_share_chf: split.p1_share_chf,
    p2_share_chf: split.p2_share_chf,
    category:
      input.split_type === 'settlement'
        ? 'Settlement'
        : input.split_type === 'transfer'
          ? 'Transfer'
          : input.category?.trim() || 'Other',
    notes: input.notes?.trim() || '',
    created_at: nowIso,
  };
}

/**
 * Calculates live net CHF balance across all expenses & settlements.
 * Matches the native Google Sheet formula:
 *   =SUMIF(Expenses!H2:H, "p1", Expenses!G2:G) - SUM(Expenses!J2:J)
 */
export function calculateBalance(
  expenses: Expense[],
  homeCurrency = 'CHF',
): BalanceSummary {
  let p1PaidRappen = 0;
  let p2PaidRappen = 0;
  let p1ShareRappen = 0;
  let totalSpentRappen = 0;

  for (const exp of expenses) {
    const amt = toRappen(exp.amount_chf);
    const p1Share = toRappen(exp.p1_share_chf);
    if (exp.paid_by === 'p1') {
      p1PaidRappen += amt;
    } else {
      p2PaidRappen += amt;
    }
    p1ShareRappen += p1Share;
    if (exp.split_type !== 'settlement' && exp.split_type !== 'transfer') {
      totalSpentRappen += amt;
    }
  }

  const netP1Rappen = p1PaidRappen - p1ShareRappen;

  return {
    net_p1_chf: fromRappen(netP1Rappen),
    total_spent_chf: fromRappen(totalSpentRappen),
    p1_paid_chf: fromRappen(p1PaidRappen),
    p2_paid_chf: fromRappen(p2PaidRappen),
    home_currency: homeCurrency,
  };
}
