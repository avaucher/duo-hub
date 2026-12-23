import { getGoogleAccessToken } from './google-auth.ts';
import type {
  AppConfig,
  Env,
  Expense,
  GroceryItem,
  HistoryAction,
  HistoryActor,
  HistoryEntityType,
  HistoryEntry,
  ItemStatus,
  NoteItem,
  PartnerId,
  Priority,
  SplitType,
  TaskAssignee,
  TaskItem,
} from './types.ts';

export const SHEETS_SCOPE = 'https://www.googleapis.com/auth/spreadsheets';

export const TAB_NAMES = {
  expenses: 'Expenses',
  groceries: 'Groceries',
  tasks: 'Tasks',
  notes: 'Notes',
  history: 'History',
  config: 'Config',
  summary: 'Summary',
  archive: 'Archive',
} as const;

export const DEFAULT_CONFIG: AppConfig = {
  latest_version: '1.0.0',
  apk_download_url: '/download/latest.apk',
  home_currency: 'CHF',
  partner_a_name: 'Partner A',
  partner_b_name: 'Partner B',
  stores: ['Migros', 'Coop', 'Denner', 'Pharmacy', 'Hardware'],
  aisles: ['Produce', 'Bakery', 'Dairy & Eggs', 'Meat & Fish', 'Pantry', 'Frozen', 'Household', 'Other'],
  expense_categories: ['Groceries', 'Dining', 'Rent & Utilities', 'Transport', 'Travel', 'Home', 'Health', 'Fun', 'Other'],
  note_tags: ['Restaurants', 'Movies', 'Trips', 'Household Info', 'Ideas'],
};

export interface SheetSnapshotData {
  config: AppConfig;
  expenses: Expense[];
  groceries: GroceryItem[];
  tasks: TaskItem[];
  notes: NoteItem[];
  history: HistoryEntry[];
}

export interface SheetsRepository {
  readAll(): Promise<SheetSnapshotData>;
  upsertExpense(expense: Expense): Promise<void>;
  deleteExpense(id: string): Promise<boolean>;
  upsertGrocery(item: GroceryItem): Promise<void>;
  deleteGrocery(id: string): Promise<boolean>;
  upsertTask(task: TaskItem): Promise<void>;
  deleteTask(id: string): Promise<boolean>;
  upsertNote(note: NoteItem): Promise<void>;
  deleteNote(id: string): Promise<boolean>;
  appendHistory(entries: HistoryEntry[]): Promise<void>;
  setConfigValue(key: string, value: string): Promise<void>;
  archiveOldDoneItems(olderThanDays: number, now?: Date): Promise<{ archivedGroceries: number; archivedTasks: number }>;
}

function asString(v: unknown, fallback = ''): string {
  if (v === undefined || v === null) return fallback;
  return String(v).trim();
}

/**
 * Converts either an ISO YYYY-MM-DD string or a Google Sheets date serial number
 * (days since 1899-12-30, e.g. 46377 -> "2026-12-21") into YYYY-MM-DD.
 */
export function asDateString(v: unknown): string {
  if (v === undefined || v === null || v === '') return '';
  if (typeof v === 'number' && Number.isFinite(v) && v >= 1 && v <= 200000) {
    const ms = Date.UTC(1899, 11, 30) + Math.round(v) * 86_400_000;
    return new Date(ms).toISOString().slice(0, 10);
  }
  const s = String(v).trim();
  if (/^\d{4,6}(\.\d+)?$/.test(s)) {
    const serial = Number(s);
    if (serial >= 1 && serial <= 200000) {
      const ms = Date.UTC(1899, 11, 30) + Math.round(serial) * 86_400_000;
      return new Date(ms).toISOString().slice(0, 10);
    }
  }
  return s;
}

function asNumber(v: unknown, fallback = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) return v;
  const n = Number(String(v ?? '').replace(',', '.').trim());
  return Number.isFinite(n) ? n : fallback;
}

function asBool(v: unknown): boolean {
  if (typeof v === 'boolean') return v;
  const s = String(v ?? '').trim().toLowerCase();
  return s === 'true' || s === '1' || s === 'yes';
}

function asPartner(v: unknown): PartnerId {
  return String(v ?? '').trim().toLowerCase() === 'p2' ? 'p2' : 'p1';
}

function asAssignee(v: unknown): TaskAssignee {
  const s = String(v ?? '').trim().toLowerCase();
  if (s === 'p1' || s === 'p2' || s === 'both' || s === 'either') return s;
  return 'either';
}

function asPriority(v: unknown): Priority {
  const s = String(v ?? '').trim().toLowerCase();
  if (s === 'high' || s === 'low') return s;
  return 'normal';
}

function asStatus(v: unknown): ItemStatus {
  return String(v ?? '').trim().toLowerCase() === 'done' ? 'done' : 'todo';
}

function asSplitType(v: unknown): SplitType {
  const s = String(v ?? '').trim().toLowerCase();
  if (s === 'exact' || s === 'percent' || s === 'full_other' || s === 'transfer' || s === 'settlement') {
    return s;
  }
  return '50/50';
}

export function parseConfigList(raw: string | undefined, fallback: string[]): string[] {
  if (!raw || !raw.trim()) return [...fallback];
  const trimmed = raw.trim();
  if (trimmed.startsWith('[')) {
    try {
      const parsed = JSON.parse(trimmed);
      if (Array.isArray(parsed)) {
        const cleaned = parsed.map((x) => String(x).trim()).filter(Boolean);
        if (cleaned.length > 0) return cleaned;
      }
    } catch {
      // fall through to CSV parsing
    }
  }
  const items = trimmed.split(',').map((s) => s.trim()).filter(Boolean);
  return items.length > 0 ? items : [...fallback];
}

export function serializeConfigList(items: string[]): string {
  const deduped: string[] = [];
  const seen = new Set<string>();
  for (const item of items) {
    const clean = item.trim();
    if (!clean) continue;
    const key = clean.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      deduped.push(clean);
    }
  }
  return JSON.stringify(deduped);
}

export function rowToExpense(row: unknown[]): Expense | null {
  const id = asString(row[0]);
  if (!id) return null;
  return {
    id,
    date: asDateString(row[1]),
    title: asString(row[2]),
    orig_amount: asNumber(row[3]),
    orig_currency: asString(row[4], 'CHF').toUpperCase(),
    fx_rate: asNumber(row[5], 1),
    amount_chf: asNumber(row[6]),
    paid_by: asPartner(row[7]),
    split_type: asSplitType(row[8]),
    p1_share_chf: asNumber(row[9]),
    p2_share_chf: asNumber(row[10]),
    category: asString(row[11], 'Other'),
    notes: asString(row[12]),
    created_at: asString(row[13]),
  };
}

export function expenseToRow(e: Expense): (string | number)[] {
  return [
    e.id,
    e.date,
    e.title,
    e.orig_amount,
    e.orig_currency,
    e.fx_rate,
    e.amount_chf,
    e.paid_by,
    e.split_type,
    e.p1_share_chf,
    e.p2_share_chf,
    e.category,
    e.notes,
    e.created_at,
  ];
}

export function rowToGrocery(row: unknown[]): GroceryItem | null {
  const id = asString(row[0]);
  if (!id) return null;
  return {
    id,
    item: asString(row[1]),
    qty: asString(row[2]),
    priority: asPriority(row[3]),
    aisle: asString(row[4]),
    store: asString(row[5]),
    notes: asString(row[6]),
    status: asStatus(row[7]),
    added_by: asPartner(row[8]),
    updated_at: asString(row[9]),
  };
}

export function groceryToRow(g: GroceryItem): string[] {
  return [
    g.id,
    g.item,
    g.qty,
    g.priority,
    g.aisle,
    g.store,
    g.notes,
    g.status,
    g.added_by,
    g.updated_at,
  ];
}

export function rowToTask(row: unknown[]): TaskItem | null {
  const id = asString(row[0]);
  if (!id) return null;
  return {
    id,
    title: asString(row[1]),
    assignee: asAssignee(row[2]),
    due_date: asDateString(row[3]),
    priority: asPriority(row[4]),
    status: asStatus(row[5]),
    notes: asString(row[6]),
    created_by: asPartner(row[7]),
    updated_at: asString(row[8]),
  };
}

export function taskToRow(t: TaskItem): string[] {
  return [
    t.id,
    t.title,
    t.assignee,
    t.due_date,
    t.priority,
    t.status,
    t.notes,
    t.created_by,
    t.updated_at,
  ];
}

export function rowToNote(row: unknown[]): NoteItem | null {
  const id = asString(row[0]);
  if (!id) return null;
  return {
    id,
    title: asString(row[1]),
    body: asString(row[2]),
    tag: asString(row[3], 'Ideas'),
    pinned: asBool(row[4]),
    updated_by: asPartner(row[5]),
    updated_at: asString(row[6]),
  };
}

export function noteToRow(n: NoteItem): (string | boolean)[] {
  return [
    n.id,
    n.title,
    n.body,
    n.tag,
    n.pinned ? 'TRUE' : 'FALSE',
    n.updated_by,
    n.updated_at,
  ];
}

function asHistoryEntityType(v: unknown): HistoryEntityType {
  return String(v ?? '').trim().toLowerCase() === 'expense' ? 'expense' : 'task';
}

function asHistoryAction(v: unknown): HistoryAction {
  const s = String(v ?? '').trim().toLowerCase();
  if (
    s === 'created' ||
    s === 'edited' ||
    s === 'completed' ||
    s === 'reopened' ||
    s === 'archived' ||
    s === 'deleted' ||
    s === 'comment'
  ) {
    return s;
  }
  return 'comment';
}

function asHistoryActor(v: unknown): HistoryActor {
  const s = String(v ?? '').trim().toLowerCase();
  if (s === 'p1' || s === 'p2' || s === 'system') return s;
  return 'system';
}

export function rowToHistory(row: unknown[]): HistoryEntry | null {
  const id = asString(row[0]);
  if (!id) return null;
  return {
    id,
    entity_type: asHistoryEntityType(row[1]),
    entity_id: asString(row[2]),
    action: asHistoryAction(row[3]),
    actor: asHistoryActor(row[4]),
    message: asString(row[5]),
    created_at: asString(row[6]),
  };
}

export function historyToRow(h: HistoryEntry): string[] {
  return [
    h.id,
    h.entity_type,
    h.entity_id,
    h.action,
    h.actor,
    h.message,
    h.created_at,
  ];
}

export function rowsToConfig(rows: unknown[][]): AppConfig {
  const map = new Map<string, string>();
  for (const row of rows) {
    const k = asString(row[0]);
    if (k) map.set(k, asString(row[1]));
  }
  return {
    latest_version: map.get('latest_version') || DEFAULT_CONFIG.latest_version,
    apk_download_url: map.get('apk_download_url') || DEFAULT_CONFIG.apk_download_url,
    home_currency: (map.get('home_currency') || DEFAULT_CONFIG.home_currency).toUpperCase(),
    partner_a_name: map.get('partner_a_name') || DEFAULT_CONFIG.partner_a_name,
    partner_b_name: map.get('partner_b_name') || DEFAULT_CONFIG.partner_b_name,
    stores: parseConfigList(map.get('stores'), DEFAULT_CONFIG.stores),
    aisles: parseConfigList(map.get('aisles'), DEFAULT_CONFIG.aisles),
    expense_categories: parseConfigList(map.get('expense_categories'), DEFAULT_CONFIG.expense_categories),
    note_tags: parseConfigList(map.get('note_tags'), DEFAULT_CONFIG.note_tags),
  };
}

export function isOlderThanDays(isoTimestamp: string, days: number, now: Date): boolean {
  if (!isoTimestamp) return false;
  const parsed = Date.parse(isoTimestamp);
  if (!Number.isFinite(parsed)) return false;
  const cutoffMs = now.getTime() - days * 24 * 60 * 60 * 1000;
  return parsed < cutoffMs;
}

const sheetIdCache = new Map<string, Map<string, number>>();

export class GoogleSheetsRepository implements SheetsRepository {
  private readonly spreadsheetId: string;
  private readonly serviceAccountJson: string;
  private readonly fetchImpl: typeof fetch;

  constructor(
    env: Pick<Env, 'SPREADSHEET_ID' | 'GOOGLE_SERVICE_ACCOUNT_JSON'>,
    fetchImpl: typeof fetch = (input, init) => globalThis.fetch(input, init),
  ) {
    this.spreadsheetId = env.SPREADSHEET_ID;
    this.serviceAccountJson = env.GOOGLE_SERVICE_ACCOUNT_JSON;
    this.fetchImpl = fetchImpl;
  }

  private async authHeaders(): Promise<Record<string, string>> {
    const token = await getGoogleAccessToken(
      this.serviceAccountJson,
      [SHEETS_SCOPE],
      this.fetchImpl,
    );
    return {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    };
  }

  private baseUrl(): string {
    return `https://sheets.googleapis.com/v4/spreadsheets/${encodeURIComponent(this.spreadsheetId)}`;
  }

  private async requestJson<T>(url: string, init?: RequestInit): Promise<T> {
    const headers = await this.authHeaders();
    const doFetch = this.fetchImpl;
    const resp = await doFetch(url, {
      ...init,
      headers: { ...headers, ...(init?.headers ?? {}) },
    });
    if (!resp.ok) {
      const text = await resp.text();
      throw new Error(`Google Sheets API error (${resp.status}): ${text}`);
    }
    return (await resp.json()) as T;
  }

  async readAll(): Promise<SheetSnapshotData> {
    const ranges = [
      `${TAB_NAMES.expenses}!A2:N`,
      `${TAB_NAMES.groceries}!A2:J`,
      `${TAB_NAMES.tasks}!A2:I`,
      `${TAB_NAMES.notes}!A2:G`,
      `${TAB_NAMES.config}!A2:B`,
      `${TAB_NAMES.history}!A2:G`,
    ];
    const query = ranges.map((r) => `ranges=${encodeURIComponent(r)}`).join('&');
    const url = `${this.baseUrl()}/values:batchGet?${query}&valueRenderOption=UNFORMATTED_VALUE`;
    const data = await this.requestJson<{ valueRanges?: Array<{ values?: unknown[][] }> }>(url);
    const vr = data.valueRanges ?? [];

    const expenses = (vr[0]?.values ?? []).map(rowToExpense).filter((x): x is Expense => x !== null);
    const groceries = (vr[1]?.values ?? []).map(rowToGrocery).filter((x): x is GroceryItem => x !== null);
    const tasks = (vr[2]?.values ?? []).map(rowToTask).filter((x): x is TaskItem => x !== null);
    const notes = (vr[3]?.values ?? []).map(rowToNote).filter((x): x is NoteItem => x !== null);
    const config = rowsToConfig(vr[4]?.values ?? []);
    const history = (vr[5]?.values ?? []).map(rowToHistory).filter((x): x is HistoryEntry => x !== null);

    return { config, expenses, groceries, tasks, notes, history };
  }

  private async findRowNumberByKey(tab: string, key: string): Promise<number | null> {
    const range = encodeURIComponent(`${tab}!A2:A`);
    const url = `${this.baseUrl()}/values/${range}?valueRenderOption=UNFORMATTED_VALUE`;
    const data = await this.requestJson<{ values?: unknown[][] }>(url);
    const rows = data.values ?? [];
    for (let i = 0; i < rows.length; i++) {
      if (asString(rows[i]?.[0]) === key) {
        return i + 2; // 1-based sheet row index (row 1 is header)
      }
    }
    return null;
  }

  private async upsertRow(
    tab: string,
    endCol: string,
    id: string,
    values: (string | number | boolean)[],
  ): Promise<void> {
    const existingRow = await this.findRowNumberByKey(tab, id);
    if (existingRow !== null) {
      const range = encodeURIComponent(`${tab}!A${existingRow}:${endCol}${existingRow}`);
      const url = `${this.baseUrl()}/values/${range}?valueInputOption=RAW`;
      await this.requestJson(url, {
        method: 'PUT',
        body: JSON.stringify({ values: [values] }),
      });
    } else {
      const range = encodeURIComponent(`${tab}!A:${endCol}`);
      const url = `${this.baseUrl()}/values/${range}:append?valueInputOption=RAW&insertDataOption=OVERWRITE`;
      await this.requestJson(url, {
        method: 'POST',
        body: JSON.stringify({ values: [values] }),
      });
    }
  }

  private async getTabSheetId(tabName: string): Promise<number> {
    let map = sheetIdCache.get(this.spreadsheetId);
    if (!map) {
      const url = `${this.baseUrl()}?fields=sheets.properties(sheetId,title)`;
      const meta = await this.requestJson<{
        sheets?: Array<{ properties?: { sheetId?: number; title?: string } }>;
      }>(url);
      map = new Map<string, number>();
      for (const s of meta.sheets ?? []) {
        if (s.properties?.title && s.properties.sheetId !== undefined) {
          map.set(s.properties.title, s.properties.sheetId);
        }
      }
      sheetIdCache.set(this.spreadsheetId, map);
    }
    const id = map.get(tabName);
    if (id === undefined) {
      throw new Error(`Tab "${tabName}" not found in spreadsheet.`);
    }
    return id;
  }

  private async deleteRowsByNumbers(tabName: string, rowNumbers1Based: number[]): Promise<void> {
    if (rowNumbers1Based.length === 0) return;
    const sheetId = await this.getTabSheetId(tabName);
    // Delete bottom-up so earlier row indices remain valid
    const sortedDesc = [...rowNumbers1Based].sort((a, b) => b - a);
    const requests = sortedDesc.map((rowNum) => ({
      deleteDimension: {
        range: {
          sheetId,
          dimension: 'ROWS',
          startIndex: rowNum - 1,
          endIndex: rowNum,
        },
      },
    }));

    await this.requestJson(`${this.baseUrl()}:batchUpdate`, {
      method: 'POST',
      body: JSON.stringify({ requests }),
    });
  }

  private async deleteRowById(tabName: string, id: string): Promise<boolean> {
    const rowNum = await this.findRowNumberByKey(tabName, id);
    if (rowNum === null) return false;
    await this.deleteRowsByNumbers(tabName, [rowNum]);
    return true;
  }

  async upsertExpense(expense: Expense): Promise<void> {
    await this.upsertRow(TAB_NAMES.expenses, 'N', expense.id, expenseToRow(expense));
  }

  async deleteExpense(id: string): Promise<boolean> {
    return this.deleteRowById(TAB_NAMES.expenses, id);
  }

  async upsertGrocery(item: GroceryItem): Promise<void> {
    await this.upsertRow(TAB_NAMES.groceries, 'J', item.id, groceryToRow(item));
  }

  async deleteGrocery(id: string): Promise<boolean> {
    return this.deleteRowById(TAB_NAMES.groceries, id);
  }

  async upsertTask(task: TaskItem): Promise<void> {
    await this.upsertRow(TAB_NAMES.tasks, 'I', task.id, taskToRow(task));
  }

  async deleteTask(id: string): Promise<boolean> {
    return this.deleteRowById(TAB_NAMES.tasks, id);
  }

  async upsertNote(note: NoteItem): Promise<void> {
    await this.upsertRow(TAB_NAMES.notes, 'G', note.id, noteToRow(note));
  }

  async deleteNote(id: string): Promise<boolean> {
    return this.deleteRowById(TAB_NAMES.notes, id);
  }

  async appendHistory(entries: HistoryEntry[]): Promise<void> {
    if (entries.length === 0) return;
    const range = encodeURIComponent(`${TAB_NAMES.history}!A:G`);
    const url = `${this.baseUrl()}/values/${range}:append?valueInputOption=RAW&insertDataOption=OVERWRITE`;
    await this.requestJson(url, {
      method: 'POST',
      body: JSON.stringify({ values: entries.map(historyToRow) }),
    });
  }

  async setConfigValue(key: string, value: string): Promise<void> {
    await this.upsertRow(TAB_NAMES.config, 'B', key, [key, value]);
  }

  async archiveOldDoneItems(
    olderThanDays: number,
    now = new Date(),
  ): Promise<{ archivedGroceries: number; archivedTasks: number }> {
    const ranges = [`${TAB_NAMES.groceries}!A2:J`, `${TAB_NAMES.tasks}!A2:I`];
    const query = ranges.map((r) => `ranges=${encodeURIComponent(r)}`).join('&');
    const url = `${this.baseUrl()}/values:batchGet?${query}&valueRenderOption=UNFORMATTED_VALUE`;
    const data = await this.requestJson<{ valueRanges?: Array<{ values?: unknown[][] }> }>(url);

    const groceryRows = data.valueRanges?.[0]?.values ?? [];
    const taskRows = data.valueRanges?.[1]?.values ?? [];

    const nowIso = now.toISOString();
    const archiveRows: string[][] = [];
    const groceryRowNumsToDelete: number[] = [];
    const taskRowNumsToDelete: number[] = [];

    groceryRows.forEach((raw, idx) => {
      const g = rowToGrocery(raw);
      if (g && g.status === 'done' && isOlderThanDays(g.updated_at, olderThanDays, now)) {
        groceryRowNumsToDelete.push(idx + 2);
        archiveRows.push([
          TAB_NAMES.groceries,
          nowIso,
          g.id,
          `${g.item}${g.qty ? ` (${g.qty})` : ''}${g.store ? ` [${g.store}]` : ''}`,
          JSON.stringify(g),
        ]);
      }
    });

    const archivedTaskHistory: HistoryEntry[] = [];

    taskRows.forEach((raw, idx) => {
      const t = rowToTask(raw);
      if (t && t.status === 'done' && isOlderThanDays(t.updated_at, olderThanDays, now)) {
        taskRowNumsToDelete.push(idx + 2);
        archiveRows.push([
          TAB_NAMES.tasks,
          nowIso,
          t.id,
          `${t.title} (${t.assignee})`,
          JSON.stringify(t),
        ]);
        archivedTaskHistory.push({
          id: crypto.randomUUID(),
          entity_type: 'task',
          entity_id: t.id,
          action: 'archived',
          actor: 'system',
          message: `Archived after ${olderThanDays} days completed`,
          created_at: nowIso,
        });
      }
    });

    if (archiveRows.length > 0) {
      const appendRange = encodeURIComponent(`${TAB_NAMES.archive}!A:E`);
      await this.requestJson(
        `${this.baseUrl()}/values/${appendRange}:append?valueInputOption=RAW&insertDataOption=OVERWRITE`,
        {
          method: 'POST',
          body: JSON.stringify({ values: archiveRows }),
        },
      );
      await this.deleteRowsByNumbers(TAB_NAMES.groceries, groceryRowNumsToDelete);
      await this.deleteRowsByNumbers(TAB_NAMES.tasks, taskRowNumsToDelete);
      if (archivedTaskHistory.length > 0) {
        await this.appendHistory(archivedTaskHistory);
      }
    }

    return {
      archivedGroceries: groceryRowNumsToDelete.length,
      archivedTasks: taskRowNumsToDelete.length,
    };
  }
}
