import { otherPartner } from './auth.ts';
import { getGoogleAccessToken } from './google-auth.ts';
import type {
  AppConfig,
  Env,
  Expense,
  GroceryItem,
  KVStore,
  NoteItem,
  NotificationPrefs,
  NotificationRuleId,
  PartnerId,
  TaskItem,
} from './types.ts';

export const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

export interface NotificationRuleMeta {
  id: NotificationRuleId;
  label: string;
  description: string;
  defaultEnabled: boolean;
}

/**
 * Extensible rule registry: add new rules here and emit them via `notifyRule`.
 * Both the Worker and the Flutter Settings screen stay aligned on these IDs.
 */
export const NOTIFICATION_RULES: NotificationRuleMeta[] = [
  {
    id: 'task_due_reminder',
    label: 'Daily task reminders',
    description: 'Morning reminder for tasks assigned to you due today or overdue.',
    defaultEnabled: true,
  },
  {
    id: 'task_assigned',
    label: 'Task assigned to you',
    description: 'Notify when your partner assigns a task to you, both, or either.',
    defaultEnabled: true,
  },
  {
    id: 'task_completed',
    label: 'Task completed',
    description: 'Notify when your partner checks off a shared task.',
    defaultEnabled: false,
  },
  {
    id: 'expense_added',
    label: 'New expense logged',
    description: 'Notify when your partner adds a shared expense.',
    defaultEnabled: true,
  },
  {
    id: 'expense_settled',
    label: 'Balance settled up',
    description: 'Notify when your partner records a settlement.',
    defaultEnabled: true,
  },
  {
    id: 'grocery_added_high',
    label: 'Urgent grocery item',
    description: 'Notify when your partner adds a High-priority grocery item.',
    defaultEnabled: true,
  },
  {
    id: 'grocery_added_any',
    label: 'Any grocery item added',
    description: 'Notify on every new grocery item (even normal/low priority).',
    defaultEnabled: false,
  },
  {
    id: 'note_added',
    label: 'New shared note',
    description: 'Notify when your partner creates a shared note or list entry.',
    defaultEnabled: false,
  },
  {
    id: 'comment_added',
    label: 'New comment on expense or task',
    description: 'Notify when your partner comments on a shared expense or task.',
    defaultEnabled: true,
  },
  {
    id: 'app_update_available',
    label: 'App update available',
    description: 'Notify when a new Duo Hub APK release is ready to install.',
    defaultEnabled: true,
  },
];

export function defaultNotificationPrefs(): NotificationPrefs {
  const prefs = {} as NotificationPrefs;
  for (const rule of NOTIFICATION_RULES) {
    prefs[rule.id] = rule.defaultEnabled;
  }
  return prefs;
}

function prefsKey(partner: PartnerId): string {
  return `notif_prefs_${partner}`;
}

function fcmTokenKey(partner: PartnerId): string {
  return `fcm_token_${partner}`;
}

export async function getNotificationPrefs(kv: KVStore, partner: PartnerId): Promise<NotificationPrefs> {
  const defaults = defaultNotificationPrefs();
  const raw = await kv.get(prefsKey(partner));
  if (!raw) return defaults;
  try {
    const parsed = JSON.parse(raw) as Partial<NotificationPrefs>;
    for (const rule of NOTIFICATION_RULES) {
      if (typeof parsed[rule.id] === 'boolean') {
        defaults[rule.id] = parsed[rule.id]!;
      }
    }
  } catch {
    // keep defaults
  }
  return defaults;
}

export async function saveNotificationPrefs(
  kv: KVStore,
  partner: PartnerId,
  patch: Partial<NotificationPrefs>,
): Promise<NotificationPrefs> {
  const current = await getNotificationPrefs(kv, partner);
  for (const rule of NOTIFICATION_RULES) {
    if (typeof patch[rule.id] === 'boolean') {
      current[rule.id] = patch[rule.id]!;
    }
  }
  await kv.put(prefsKey(partner), JSON.stringify(current));
  return current;
}

export async function registerFcmToken(kv: KVStore, partner: PartnerId, fcmToken: string): Promise<void> {
  await kv.put(fcmTokenKey(partner), fcmToken.trim());
}

export interface PushMessage {
  to: PartnerId;
  rule: NotificationRuleId;
  title: string;
  body: string;
  data?: Record<string, string>;
}

export interface PushTransport {
  send(fcmToken: string, message: PushMessage): Promise<void>;
}

export class FcmHttpV1Transport implements PushTransport {
  private readonly env: Pick<Env, 'FCM_PROJECT_ID' | 'GOOGLE_SERVICE_ACCOUNT_JSON'>;
  private readonly fetchImpl: typeof fetch;

  constructor(
    env: Pick<Env, 'FCM_PROJECT_ID' | 'GOOGLE_SERVICE_ACCOUNT_JSON'>,
    fetchImpl: typeof fetch = (input, init) => globalThis.fetch(input, init),
  ) {
    this.env = env;
    this.fetchImpl = fetchImpl;
  }

  async send(fcmToken: string, message: PushMessage): Promise<void> {
    if (!this.env.FCM_PROJECT_ID) return;
    const accessToken = await getGoogleAccessToken(
      this.env.GOOGLE_SERVICE_ACCOUNT_JSON,
      [FCM_SCOPE],
      this.fetchImpl,
    );

    const url = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(this.env.FCM_PROJECT_ID)}/messages:send`;
    const doFetch = this.fetchImpl;
    const resp = await doFetch(url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token: fcmToken,
          notification: {
            title: message.title,
            body: message.body,
          },
          android: {
            priority: 'high',
            notification: {
              channel_id: 'duo_hub_default',
            },
          },
          data: {
            rule: message.rule,
            ...(message.data ?? {}),
          },
        },
      }),
    });

    if (!resp.ok) {
      const errText = await resp.text();
      throw new Error(`FCM push failed (${resp.status}): ${errText}`);
    }
  }
}

export async function dispatchNotification(
  kv: KVStore,
  transport: PushTransport,
  message: PushMessage,
): Promise<boolean> {
  const prefs = await getNotificationPrefs(kv, message.to);
  if (!prefs[message.rule]) return false;

  const token = await kv.get(fcmTokenKey(message.to));
  if (!token) return false;

  await transport.send(token, message);
  return true;
}

export function partnerDisplayName(partner: PartnerId, config: AppConfig): string {
  return partner === 'p1' ? config.partner_a_name : config.partner_b_name;
}

export function buildExpenseNotification(
  actor: PartnerId,
  expense: Expense,
  config: AppConfig,
): PushMessage {
  const name = partnerDisplayName(actor, config);
  const recipient = otherPartner(actor);
  if (expense.split_type === 'settlement') {
    return {
      to: recipient,
      rule: 'expense_settled',
      title: 'Balance settled up',
      body: `${name} recorded a settlement of ${config.home_currency} ${expense.amount_chf.toFixed(2)}.`,
      data: { tab: 'expenses', id: expense.id },
    };
  }
  if (expense.split_type === 'transfer') {
    return {
      to: recipient,
      rule: 'expense_settled',
      title: 'Money transfer recorded',
      body: `${name} recorded a transfer of ${config.home_currency} ${expense.amount_chf.toFixed(2)}.`,
      data: { tab: 'expenses', id: expense.id },
    };
  }
  return {
    to: recipient,
    rule: 'expense_added',
    title: `New expense: ${expense.title}`,
    body: `${name} added ${config.home_currency} ${expense.amount_chf.toFixed(2)} (${expense.split_type}).`,
    data: { tab: 'expenses', id: expense.id },
  };
}

export function buildGroceryNotification(
  actor: PartnerId,
  item: GroceryItem,
  config: AppConfig,
): PushMessage {
  const name = partnerDisplayName(actor, config);
  const recipient = otherPartner(actor);
  const isHigh = item.priority === 'high';
  return {
    to: recipient,
    rule: isHigh ? 'grocery_added_high' : 'grocery_added_any',
    title: isHigh ? `Urgent grocery: ${item.item}` : `Grocery added: ${item.item}`,
    body: `${name} added ${item.qty ? `${item.qty} ` : ''}${item.item}${item.store ? ` (${item.store})` : ''}.`,
    data: { tab: 'groceries', id: item.id },
  };
}

export function buildTaskNotification(
  actor: PartnerId,
  task: TaskItem,
  config: AppConfig,
  wasCompleted: boolean,
): PushMessage | null {
  const name = partnerDisplayName(actor, config);
  const recipient = otherPartner(actor);

  if (wasCompleted) {
    return {
      to: recipient,
      rule: 'task_completed',
      title: `Task done: ${task.title}`,
      body: `${name} checked off "${task.title}".`,
      data: { tab: 'tasks', id: task.id },
    };
  }

  // Notify recipient when task is assigned to them, both, or either
  if (task.assignee === recipient || task.assignee === 'both' || task.assignee === 'either') {
    return {
      to: recipient,
      rule: 'task_assigned',
      title: `Task assigned: ${task.title}`,
      body: `${name} assigned "${task.title}"${task.due_date ? ` (due ${task.due_date})` : ''}.`,
      data: { tab: 'tasks', id: task.id },
    };
  }
  return null;
}

export function buildNoteNotification(
  actor: PartnerId,
  note: NoteItem,
  config: AppConfig,
): PushMessage {
  const name = partnerDisplayName(actor, config);
  return {
    to: otherPartner(actor),
    rule: 'note_added',
    title: `New note: ${note.title}`,
    body: `${name} added a note in ${note.tag}.`,
    data: { tab: 'notes', id: note.id },
  };
}

export function buildCommentNotification(params: {
  actor: PartnerId;
  entityType: 'expense' | 'task';
  entityId: string;
  entityTitle: string;
  message: string;
  config: AppConfig;
}): PushMessage {
  const name = partnerDisplayName(params.actor, params.config);
  const kind = params.entityType === 'expense' ? 'expense' : 'task';
  return {
    to: otherPartner(params.actor),
    rule: 'comment_added',
    title: `Comment on ${kind}: ${params.entityTitle}`,
    body: `${name}: ${params.message}`,
    data: {
      tab: params.entityType === 'expense' ? 'expenses' : 'tasks',
      id: params.entityId,
    },
  };
}

export function getTodayDateInTimezone(timezone: string, now = new Date()): string {
  try {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: timezone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(now);
    const y = parts.find((p) => p.type === 'year')?.value;
    const m = parts.find((p) => p.type === 'month')?.value;
    const d = parts.find((p) => p.type === 'day')?.value;
    if (y && m && d) return `${y}-${m}-${d}`;
  } catch {
    // fallback to UTC date
  }
  return now.toISOString().slice(0, 10);
}

export function collectDueTasksForPartner(
  tasks: TaskItem[],
  partner: PartnerId,
  todayYmd: string,
): { dueToday: TaskItem[]; overdue: TaskItem[] } {
  const dueToday: TaskItem[] = [];
  const overdue: TaskItem[] = [];

  for (const task of tasks) {
    if (task.status !== 'todo' || !task.due_date) continue;
    const applies =
      task.assignee === partner || task.assignee === 'both' || task.assignee === 'either';
    if (!applies) continue;

    if (task.due_date < todayYmd) {
      overdue.push(task);
    } else if (task.due_date === todayYmd) {
      dueToday.push(task);
    }
  }
  return { dueToday, overdue };
}

export async function runDailyTaskReminders(
  tasks: TaskItem[],
  kv: KVStore,
  transport: PushTransport,
  timezone = 'Europe/Zurich',
  now = new Date(),
): Promise<{ sentTo: PartnerId[] }> {
  const todayYmd = getTodayDateInTimezone(timezone, now);
  const sentTo: PartnerId[] = [];

  for (const partner of ['p1', 'p2'] as PartnerId[]) {
    const { dueToday, overdue } = collectDueTasksForPartner(tasks, partner, todayYmd);
    const total = dueToday.length + overdue.length;
    if (total === 0) continue;

    const pieces: string[] = [];
    if (dueToday.length > 0) pieces.push(`${dueToday.length} due today`);
    if (overdue.length > 0) pieces.push(`${overdue.length} overdue`);

    const preview = [...overdue, ...dueToday]
      .slice(0, 3)
      .map((t) => t.title)
      .join(', ');

    const sent = await dispatchNotification(kv, transport, {
      to: partner,
      rule: 'task_due_reminder',
      title: `Tasks reminder (${pieces.join(', ')})`,
      body: preview + (total > 3 ? ` +${total - 3} more` : ''),
      data: { tab: 'tasks' },
    });
    if (sent) sentTo.push(partner);
  }

  return { sentTo };
}
