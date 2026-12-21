import type { KVStore } from './types.ts';

const FX_CACHE_KEY = 'fx_rates_to_chf_v1';
const FX_TTL_SECONDS = 24 * 60 * 60;

/**
 * Fallback approximate rates (1 unit of currency -> CHF) used only if the live
 * Frankfurter/ECB API is unreachable and KV has no cached snapshot yet.
 */
export const FALLBACK_RATES_TO_CHF: Record<string, number> = {
  CHF: 1,
  EUR: 0.94,
  USD: 0.88,
  GBP: 1.12,
  JPY: 0.0059,
  CAD: 0.63,
  AUD: 0.56,
  SEK: 0.084,
  NOK: 0.081,
  DKK: 0.126,
  PLN: 0.22,
};

interface CachedFxPayload {
  updated_at: string;
  rates: Record<string, number>;
}

/**
 * Fetches latest exchange rates converted to: 1 <CURRENCY> = X CHF.
 * Frankfurter returns 1 CHF = Y <CURRENCY>, so we invert each rate.
 */
export async function refreshFxRatesToChf(
  kv: KVStore,
  fetchImpl: typeof fetch = (input, init) => globalThis.fetch(input, init),
): Promise<Record<string, number>> {
  const resp = await fetchImpl('https://api.frankfurter.app/latest?from=CHF');
  if (!resp.ok) {
    throw new Error(`FX API failed (${resp.status})`);
  }
  const data = (await resp.json()) as { rates?: Record<string, number> };
  const rawRates = data.rates ?? {};
  const toChf: Record<string, number> = { CHF: 1 };

  for (const [code, perChf] of Object.entries(rawRates)) {
    if (typeof perChf === 'number' && perChf > 0) {
      toChf[code.toUpperCase()] = Math.round((1 / perChf) * 1_000_000) / 1_000_000;
    }
  }

  const payload: CachedFxPayload = {
    updated_at: new Date().toISOString(),
    rates: toChf,
  };
  await kv.put(FX_CACHE_KEY, JSON.stringify(payload), { expirationTtl: FX_TTL_SECONDS });
  return toChf;
}

export async function getFxRatesToChf(
  kv: KVStore,
  fetchImpl: typeof fetch = (input, init) => globalThis.fetch(input, init),
): Promise<Record<string, number>> {
  const cachedRaw = await kv.get(FX_CACHE_KEY);
  if (cachedRaw) {
    try {
      const parsed = JSON.parse(cachedRaw) as CachedFxPayload;
      if (parsed.rates && parsed.rates.CHF === 1) {
        return parsed.rates;
      }
    } catch {
      // ignore corrupted cache
    }
  }

  try {
    return await refreshFxRatesToChf(kv, fetchImpl);
  } catch {
    return { ...FALLBACK_RATES_TO_CHF };
  }
}

export async function resolveFxRateToChf(
  currency: string,
  manualRate: number | undefined,
  kv: KVStore,
  homeCurrency = 'CHF',
  fetchImpl: typeof fetch = (input, init) => globalThis.fetch(input, init),
): Promise<number> {
  const code = currency.toUpperCase().trim();
  if (code === homeCurrency.toUpperCase()) return 1;
  if (manualRate !== undefined && Number.isFinite(manualRate) && manualRate > 0) {
    return manualRate;
  }
  const rates = await getFxRatesToChf(kv, fetchImpl);
  const found = rates[code];
  if (found && found > 0) return found;
  throw new Error(`Unknown exchange rate for currency "${code}". Provide fx_rate manually.`);
}
