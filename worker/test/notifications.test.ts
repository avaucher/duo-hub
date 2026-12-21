import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  collectDueTasksForPartner,
  dispatchNotification,
  registerFcmToken,
  runDailyTaskReminders,
  saveNotificationPrefs,
  type PushMessage,
  type PushTransport,
} from '../src/notifications.ts';
import type { KVStore, TaskItem } from '../src/types.ts';

function createMemoryKv(): KVStore {
  const store = new Map<string, string>();
  return {
    async get(key) {
      return store.get(key) ?? null;
    },
    async put(key, value) {
      store.set(key, value);
    },
    async delete(key) {
      store.delete(key);
    },
  };
}

describe('notifications & daily reminders', () => {
  it('respects per-partner notification preferences', async () => {
    const kv = createMemoryKv();
    const sent: Array<{ token: string; msg: PushMessage }> = [];
    const transport: PushTransport = {
      async send(token, msg) {
        sent.push({ token, msg });
      },
    };

    await registerFcmToken(kv, 'p2', 'fcm-token-p2');

    // grocery_added_any defaults to false -> should not send
    const blocked = await dispatchNotification(kv, transport, {
      to: 'p2',
      rule: 'grocery_added_any',
      title: 'Milk',
      body: 'Added Milk',
    });
    assert.equal(blocked, false);
    assert.equal(sent.length, 0);

    // Enable grocery_added_any -> should send
    await saveNotificationPrefs(kv, 'p2', { grocery_added_any: true });
    const allowed = await dispatchNotification(kv, transport, {
      to: 'p2',
      rule: 'grocery_added_any',
      title: 'Milk',
      body: 'Added Milk',
    });
    assert.equal(allowed, true);
    assert.equal(sent.length, 1);
    assert.equal(sent[0].token, 'fcm-token-p2');
  });

  it('collects due-today and overdue tasks per partner including both/either', async () => {
    const tasks: TaskItem[] = [
      {
        id: 't1',
        title: 'Pay electricity bill',
        assignee: 'p1',
        due_date: '2026-12-20',
        priority: 'high',
        status: 'todo',
        notes: '',
        created_by: 'p2',
        updated_at: '2026-12-19T10:00:00Z',
      },
      {
        id: 't2',
        title: 'Take out recycling',
        assignee: 'either',
        due_date: '2026-12-21',
        priority: 'normal',
        status: 'todo',
        notes: '',
        created_by: 'p1',
        updated_at: '2026-12-20T10:00:00Z',
      },
      {
        id: 't3',
        title: 'Already done task',
        assignee: 'p1',
        due_date: '2026-12-20',
        priority: 'normal',
        status: 'done',
        notes: '',
        created_by: 'p1',
        updated_at: '2026-12-20T12:00:00Z',
      },
      {
        id: 't4',
        title: 'Future task',
        assignee: 'p2',
        due_date: '2026-12-25',
        priority: 'low',
        status: 'todo',
        notes: '',
        created_by: 'p1',
        updated_at: '2026-12-20T12:00:00Z',
      },
    ];

    const p1Due = collectDueTasksForPartner(tasks, 'p1', '2026-12-21');
    assert.equal(p1Due.overdue.length, 1);
    assert.equal(p1Due.dueToday.length, 1);

    const p2Due = collectDueTasksForPartner(tasks, 'p2', '2026-12-21');
    assert.equal(p2Due.overdue.length, 0);
    assert.equal(p2Due.dueToday.length, 1);

    const kv = createMemoryKv();
    await registerFcmToken(kv, 'p1', 'tok-p1');
    await registerFcmToken(kv, 'p2', 'tok-p2');
    const delivered: PushMessage[] = [];
    const transport: PushTransport = {
      async send(_t, msg) {
        delivered.push(msg);
      },
    };

    const res = await runDailyTaskReminders(
      tasks,
      kv,
      transport,
      'Europe/Zurich',
      new Date('2026-12-21T07:30:00Z'),
    );
    assert.deepEqual(res.sentTo, ['p1', 'p2']);
    assert.equal(delivered.length, 2);
    assert.match(delivered[0].title, /1 due today, 1 overdue/);
  });
});
