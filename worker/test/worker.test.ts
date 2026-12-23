import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { createWorker } from '../src/index.ts';
import type { PushMessage, PushTransport } from '../src/notifications.ts';
import {
  DEFAULT_CONFIG,
  isOlderThanDays,
  parseConfigList,
  rowToGrocery,
  type SheetSnapshotData,
  type SheetsRepository,
} from '../src/sheets.ts';
import type {
  Env,
  Expense,
  GroceryItem,
  HistoryEntry,
  KVStore,
  NoteItem,
  SyncSnapshot,
  TaskItem,
} from '../src/types.ts';

function createMemoryKv(): KVStore {
  const map = new Map<string, string>();
  return {
    async get(k) {
      return map.get(k) ?? null;
    },
    async put(k, v) {
      map.set(k, v);
    },
    async delete(k) {
      map.delete(k);
    },
  };
}

class MemorySheetsRepository implements SheetsRepository {
  data: SheetSnapshotData = {
    config: { ...DEFAULT_CONFIG, stores: [...DEFAULT_CONFIG.stores], note_tags: [...DEFAULT_CONFIG.note_tags] },
    expenses: [],
    groceries: [],
    tasks: [],
    notes: [],
    history: [],
  };

  async readAll(): Promise<SheetSnapshotData> {
    return structuredClone(this.data);
  }

  async upsertExpense(e: Expense): Promise<void> {
    const idx = this.data.expenses.findIndex((x) => x.id === e.id);
    if (idx >= 0) this.data.expenses[idx] = e;
    else this.data.expenses.push(e);
  }

  async deleteExpense(id: string): Promise<boolean> {
    const before = this.data.expenses.length;
    this.data.expenses = this.data.expenses.filter((x) => x.id !== id);
    return this.data.expenses.length < before;
  }

  async upsertGrocery(g: GroceryItem): Promise<void> {
    const idx = this.data.groceries.findIndex((x) => x.id === g.id);
    if (idx >= 0) this.data.groceries[idx] = g;
    else this.data.groceries.push(g);
  }

  async deleteGrocery(id: string): Promise<boolean> {
    const before = this.data.groceries.length;
    this.data.groceries = this.data.groceries.filter((x) => x.id !== id);
    return this.data.groceries.length < before;
  }

  async upsertTask(t: TaskItem): Promise<void> {
    const idx = this.data.tasks.findIndex((x) => x.id === t.id);
    if (idx >= 0) this.data.tasks[idx] = t;
    else this.data.tasks.push(t);
  }

  async deleteTask(id: string): Promise<boolean> {
    const before = this.data.tasks.length;
    this.data.tasks = this.data.tasks.filter((x) => x.id !== id);
    return this.data.tasks.length < before;
  }

  async upsertNote(n: NoteItem): Promise<void> {
    const idx = this.data.notes.findIndex((x) => x.id === n.id);
    if (idx >= 0) this.data.notes[idx] = n;
    else this.data.notes.push(n);
  }

  async deleteNote(id: string): Promise<boolean> {
    const before = this.data.notes.length;
    this.data.notes = this.data.notes.filter((x) => x.id !== id);
    return this.data.notes.length < before;
  }

  async appendHistory(entries: HistoryEntry[]): Promise<void> {
    this.data.history.push(...entries);
  }

  async setConfigValue(key: string, value: string): Promise<void> {
    if (key === 'latest_version') this.data.config.latest_version = value;
    else if (key === 'apk_download_url') this.data.config.apk_download_url = value;
    else if (key === 'stores') this.data.config.stores = parseConfigList(value, DEFAULT_CONFIG.stores);
    else if (key === 'note_tags') this.data.config.note_tags = parseConfigList(value, DEFAULT_CONFIG.note_tags);
    else if (key === 'aisles') this.data.config.aisles = parseConfigList(value, DEFAULT_CONFIG.aisles);
    else if (key === 'expense_categories') {
      this.data.config.expense_categories = parseConfigList(value, DEFAULT_CONFIG.expense_categories);
    }
  }

  async archiveOldDoneItems(olderThanDays: number, now = new Date()) {
    const keepGroceries: GroceryItem[] = [];
    let archivedGroceries = 0;
    for (const g of this.data.groceries) {
      if (g.status === 'done' && isOlderThanDays(g.updated_at, olderThanDays, now)) {
        archivedGroceries++;
      } else {
        keepGroceries.push(g);
      }
    }
    this.data.groceries = keepGroceries;

    const keepTasks: TaskItem[] = [];
    let archivedTasks = 0;
    for (const t of this.data.tasks) {
      if (t.status === 'done' && isOlderThanDays(t.updated_at, olderThanDays, now)) {
        archivedTasks++;
        this.data.history.push({
          id: crypto.randomUUID(),
          entity_type: 'task',
          entity_id: t.id,
          action: 'archived',
          actor: 'system',
          message: `Archived after ${olderThanDays} days completed`,
          created_at: now.toISOString(),
        });
      } else {
        keepTasks.push(t);
      }
    }
    this.data.tasks = keepTasks;
    return { archivedGroceries, archivedTasks };
  }
}

describe('Duo Hub Worker E2E', () => {
  it('handles sync, CRUD, extensible stores, version gating, notifications, and archive cron', async () => {
    const kv = createMemoryKv();
    const sheets = new MemorySheetsRepository();
    const pushed: PushMessage[] = [];
    const transport: PushTransport = {
      async send(_token, msg) {
        pushed.push(msg);
      },
    };

    const mockFetch: typeof fetch = async (input) => {
      const url = String(input);
      if (url.includes('frankfurter.app')) {
        return new Response(JSON.stringify({ rates: { EUR: 1.06383, USD: 1.13636 } }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' },
        });
      }
      return new Response('not mocked', { status: 404 });
    };

    const worker = createWorker({
      createSheets: () => sheets,
      createPushTransport: () => transport,
      fetchImpl: mockFetch,
      now: () => new Date('2026-12-21T10:00:00Z'),
    });

    const env: Env = {
      DUO_HUB_KV: kv,
      SPREADSHEET_ID: 'sheet-1',
      GOOGLE_SERVICE_ACCOUNT_JSON: '{}',
      PARTNER_A_TOKEN: 'tok-a',
      PARTNER_B_TOKEN: 'tok-b',
      ADMIN_TOKEN: 'tok-admin',
      TIMEZONE: 'Europe/Zurich',
    };

    // Register Partner B's FCM token
    const fcmResp = await worker.fetch(
      new Request('https://api.example/api/devices/fcm', {
        method: 'POST',
        headers: { Authorization: 'Bearer tok-b', 'Content-Type': 'application/json' },
        body: JSON.stringify({ fcm_token: 'device-b-fcm' }),
      }),
      env,
    );
    assert.equal(fcmResp.status, 200);

    // Partner A adds a EUR expense -> converts to CHF & pushes notification to Partner B
    const expResp = await worker.fetch(
      new Request('https://api.example/api/expenses', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-a',
          'Content-Type': 'application/json',
          'X-App-Version': '1.0.0',
        },
        body: JSON.stringify({
          title: 'Ski tickets',
          orig_amount: 100,
          orig_currency: 'EUR',
          paid_by: 'p1',
          split_type: '50/50',
          category: 'Fun',
        }),
      }),
      env,
    );
    assert.equal(expResp.status, 201);
    assert.equal(pushed.length, 1);
    assert.equal(pushed[0].to, 'p2');
    assert.equal(pushed[0].rule, 'expense_added');

    // Partner A adds an urgent grocery in a brand-new custom store "Lidl"
    const grocResp = await worker.fetch(
      new Request('https://api.example/api/groceries', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-a',
          'Content-Type': 'application/json',
          'X-App-Version': '1.0.0',
        },
        body: JSON.stringify({
          item: 'Oat milk',
          qty: '2L',
          priority: 'high',
          store: 'Lidl',
          aisle: 'Dairy & Eggs',
        }),
      }),
      env,
    );
    assert.equal(grocResp.status, 201);
    assert.ok(sheets.data.config.stores.includes('Lidl'));
    assert.equal(pushed.length, 2);
    assert.equal(pushed[1].rule, 'grocery_added_high');

    // CI bumps latest_version to 1.1.0 via /admin/release -> notifies registered phones
    const relResp = await worker.fetch(
      new Request('https://api.example/admin/release', {
        method: 'POST',
        headers: { Authorization: 'Bearer tok-admin', 'Content-Type': 'application/json' },
        body: JSON.stringify({ version: 'v1.1.0' }),
      }),
      env,
    );
    assert.equal(relResp.status, 200);
    assert.equal(pushed.length, 3);
    assert.equal(pushed[2].rule, 'app_update_available');
    assert.match(pushed[2].title, /Update required: Duo Hub v1\.1\.0/);

    // Sync still works for old app 1.0.0, reporting update_required
    const syncResp = await worker.fetch(
      new Request('https://api.example/api/sync', {
        headers: { Authorization: 'Bearer tok-b', 'X-App-Version': '1.0.0' },
      }),
      env,
    );
    assert.equal(syncResp.status, 200);
    const snap = (await syncResp.json()) as SyncSnapshot;
    assert.equal(snap.me, 'p2');
    assert.equal(snap.version.status, 'update_required');
    assert.equal(snap.version.download_url, 'https://api.example/download/latest.apk');
    assert.equal(snap.balance.net_p1_chf, 47);

    // Outdated minor version 1.0.0 is blocked from writing (426 Upgrade Required)
    const blockedWrite = await worker.fetch(
      new Request('https://api.example/api/tasks', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-b',
          'Content-Type': 'application/json',
          'X-App-Version': '1.0.0',
        },
        body: JSON.stringify({ title: 'Book dentist', assignee: 'p2' }),
      }),
      env,
    );
    assert.equal(blockedWrite.status, 426);

    // Patch-behind version (1.1.0 vs 1.1.2) is ALLOWED to write
    sheets.data.config.latest_version = '1.1.2';
    const patchWrite = await worker.fetch(
      new Request('https://api.example/api/tasks', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-b',
          'Content-Type': 'application/json',
          'X-App-Version': '1.1.0',
        },
        body: JSON.stringify({ title: 'Book dentist', assignee: 'p2', due_date: '2026-12-21' }),
      }),
      env,
    );
    assert.equal(patchWrite.status, 201);

    // Seed an old done grocery item (>30 days) and run weekly archive cron
    sheets.data.groceries.push({
      id: 'old-g',
      item: 'Old apples',
      qty: '1kg',
      priority: 'normal',
      aisle: 'Produce',
      store: 'Migros',
      notes: '',
      status: 'done',
      added_by: 'p1',
      updated_at: '2026-11-01T10:00:00Z',
    });
    await worker.scheduled({ cron: '0 2 * * SUN' }, env);
    assert.equal(sheets.data.groceries.some((g) => g.id === 'old-g'), false);

    // Verify expense & task history lifecycle + comments + comment notifications
    const createdTask = sheets.data.tasks[0];
    assert.ok(
      sheets.data.history.some(
        (h) => h.entity_type === 'task' && h.entity_id === createdTask.id && h.action === 'created',
      ),
    );

    // Complete then reopen the task -> logs 'completed' and 'reopened'
    const completeResp = await worker.fetch(
      new Request('https://api.example/api/tasks', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-b',
          'Content-Type': 'application/json',
          'X-App-Version': '1.1.2',
        },
        body: JSON.stringify({
          id: createdTask.id,
          title: createdTask.title,
          assignee: createdTask.assignee,
          status: 'done',
        }),
      }),
      env,
    );
    assert.equal(completeResp.status, 200);

    const reopenResp = await worker.fetch(
      new Request('https://api.example/api/tasks', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-a',
          'Content-Type': 'application/json',
          'X-App-Version': '1.1.2',
        },
        body: JSON.stringify({
          id: createdTask.id,
          title: createdTask.title,
          assignee: createdTask.assignee,
          status: 'todo',
        }),
      }),
      env,
    );
    assert.equal(reopenResp.status, 200);

    // Add a comment on the expense from Partner A -> logs comment & notifies Partner B
    const createdExpense = sheets.data.expenses[0];
    const commentResp = await worker.fetch(
      new Request('https://api.example/api/history/comment', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer tok-a',
          'Content-Type': 'application/json',
          'X-App-Version': '1.1.2',
        },
        body: JSON.stringify({
          entity_type: 'expense',
          entity_id: createdExpense.id,
          message: 'Includes lift pass deposit!',
        }),
      }),
      env,
    );
    assert.equal(commentResp.status, 201);
    assert.ok(
      sheets.data.history.some(
        (h) => h.entity_type === 'task' && h.entity_id === createdTask.id && h.action === 'completed',
      ),
    );
    assert.ok(
      sheets.data.history.some(
        (h) => h.entity_type === 'task' && h.entity_id === createdTask.id && h.action === 'reopened',
      ),
    );
    assert.ok(
      sheets.data.history.some(
        (h) =>
          h.entity_type === 'expense' &&
          h.entity_id === createdExpense.id &&
          h.action === 'comment' &&
          h.message === 'Includes lift pass deposit!',
      ),
    );
    assert.equal(pushed[pushed.length - 1].rule, 'comment_added');
  });

  it('defaults grocery store and aisle to empty and allows clearing them on edit', async () => {
    const kv = createMemoryKv();
    const sheets = new MemorySheetsRepository();
    const pushed: PushMessage[] = [];
    const transport: PushTransport = {
      async send(_token, msg) {
        pushed.push(msg);
      },
    };
    await kv.put('fcm_token_p2', 'device-b-fcm');

    const worker = createWorker({
      createSheets: () => sheets,
      createPushTransport: () => transport,
      now: () => new Date('2026-12-23T15:00:00Z'),
    });

    const env: Env = {
      DUO_HUB_KV: kv,
      SPREADSHEET_ID: 'sheet-1',
      GOOGLE_SERVICE_ACCOUNT_JSON: '{}',
      PARTNER_A_TOKEN: 'tok-a',
      PARTNER_B_TOKEN: 'tok-b',
      TIMEZONE: 'Europe/Zurich',
    };

    const initialStoreCount = sheets.data.config.stores.length;

    // Create urgent grocery without store or aisle
    const createResp = await worker.fetch(
      new Request('https://api.example/api/groceries', {
        method: 'POST',
        headers: { Authorization: 'Bearer tok-a', 'Content-Type': 'application/json' },
        body: JSON.stringify({
          item: 'Tofu',
          priority: 'high',
        }),
      }),
      env,
    );
    assert.equal(createResp.status, 201);
    const created = (await createResp.json()) as { ok: boolean; grocery: GroceryItem };
    assert.equal(created.grocery.store, '');
    assert.equal(created.grocery.aisle, '');
    assert.equal(sheets.data.config.stores.length, initialStoreCount);
    assert.equal(pushed.length, 1);
    assert.equal(pushed[0].body, 'Partner A added Tofu.');

    // Assign a store and aisle, then clear them back to empty on edit
    const assignResp = await worker.fetch(
      new Request('https://api.example/api/groceries', {
        method: 'POST',
        headers: { Authorization: 'Bearer tok-a', 'Content-Type': 'application/json' },
        body: JSON.stringify({
          id: created.grocery.id,
          item: 'Tofu',
          store: 'Migros',
          aisle: 'Produce',
        }),
      }),
      env,
    );
    assert.equal(assignResp.status, 200);
    assert.equal(sheets.data.groceries[0].store, 'Migros');
    assert.equal(sheets.data.groceries[0].aisle, 'Produce');

    const clearResp = await worker.fetch(
      new Request('https://api.example/api/groceries', {
        method: 'POST',
        headers: { Authorization: 'Bearer tok-a', 'Content-Type': 'application/json' },
        body: JSON.stringify({
          id: created.grocery.id,
          item: 'Tofu',
          store: '',
          aisle: '',
        }),
      }),
      env,
    );
    assert.equal(clearResp.status, 200);
    assert.equal(sheets.data.groceries[0].store, '');
    assert.equal(sheets.data.groceries[0].aisle, '');
    assert.equal(sheets.data.config.stores.length, initialStoreCount);

    const parsedBlankRow = rowToGrocery(['g-blank', 'Tofu', '', 'normal', '', '', '', 'todo', 'p1']);
    assert.ok(parsedBlankRow);
    assert.equal(parsedBlankRow.aisle, '');
    assert.equal(parsedBlankRow.store, '');
  });
});
