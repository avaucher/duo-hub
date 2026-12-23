import { handleApkDownload } from './apk.ts';
import { authenticateAdmin, authenticatePartner } from './auth.ts';
import { buildExpenseRecord, calculateBalance, evaluateVersionGate } from './domain.ts';
import { getFxRatesToChf, refreshFxRatesToChf, resolveFxRateToChf } from './fx.ts';
import {
  buildTaskChangeEvents,
  createHistoryEntry,
  describeExpenseCreated,
  describeExpenseEdited,
  describeTaskCreated,
} from './history.ts';
import {
  buildCommentNotification,
  buildExpenseNotification,
  buildGroceryNotification,
  buildNoteNotification,
  buildTaskNotification,
  dispatchNotification,
  FcmHttpV1Transport,
  getNotificationPrefs,
  NOTIFICATION_RULES,
  registerFcmToken,
  runDailyTaskReminders,
  saveNotificationPrefs,
  type PushTransport,
} from './notifications.ts';
import {
  GoogleSheetsRepository,
  serializeConfigList,
  type SheetsRepository,
} from './sheets.ts';
import type {
  AppConfig,
  CommentInput,
  Env,
  ExpenseInput,
  GroceryInput,
  GroceryItem,
  NoteInput,
  NoteItem,
  NotificationPrefs,
  PartnerId,
  SyncSnapshot,
  TaskInput,
  TaskItem,
} from './types.ts';

export interface WorkerDeps {
  createSheets?: (env: Env) => SheetsRepository;
  createPushTransport?: (env: Env) => PushTransport;
  fetchImpl?: typeof fetch;
  now?: () => Date;
}

const CORS_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, X-App-Version',
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...CORS_HEADERS,
    },
  });
}

function errorResponse(message: string, status = 400, extra?: Record<string, unknown>): Response {
  return jsonResponse({ error: message, ...(extra ?? {}) }, status);
}

async function parseJsonBody<T>(request: Request): Promise<T> {
  try {
    return (await request.json()) as T;
  } catch {
    throw new Error('Invalid JSON request body.');
  }
}

const CONFIG_LIST_KEYS = new Set(['stores', 'aisles', 'expense_categories', 'note_tags']);

function resolveDownloadUrl(config: AppConfig, request: Request): string {
  const raw = config.apk_download_url || '/download/latest.apk';
  if (raw.startsWith('http://') || raw.startsWith('https://')) {
    return raw;
  }
  const origin = new URL(request.url).origin;
  return `${origin}${raw.startsWith('/') ? raw : `/${raw}`}`;
}

export function createWorker(deps: WorkerDeps = {}) {
  const defaultFetch: typeof fetch = (input, init) => globalThis.fetch(input, init);
  const fetchImpl = deps.fetchImpl ?? defaultFetch;
  const getSheets = (env: Env) =>
    deps.createSheets ? deps.createSheets(env) : new GoogleSheetsRepository(env, fetchImpl);
  const getPush = (env: Env) =>
    deps.createPushTransport
      ? deps.createPushTransport(env)
      : new FcmHttpV1Transport(env, fetchImpl);
  const getNow = deps.now ?? (() => new Date());

  async function enforceWriteVersionGate(
    request: Request,
    config: AppConfig,
  ): Promise<Response | null> {
    const appVersion = request.headers.get('X-App-Version');
    if (!appVersion) return null;
    const check = evaluateVersionGate(
      appVersion,
      config.latest_version,
      resolveDownloadUrl(config, request),
    );
    if (check.status === 'update_required') {
      return errorResponse(check.message, 426, {
        code: 'update_required',
        version: check,
      });
    }
    return null;
  }

  async function notifySafely(
    env: Env,
    promise: Promise<unknown>,
    ctx?: { waitUntil(p: Promise<unknown>): void },
  ): Promise<void> {
    const wrapped = promise.catch((err) => {
      console.error('Background notification error:', err);
    });
    if (ctx) {
      ctx.waitUntil(wrapped);
    } else {
      await wrapped;
    }
  }

  return {
    async fetch(
      request: Request,
      env: Env,
      ctx?: { waitUntil(p: Promise<unknown>): void },
    ): Promise<Response> {
      if (request.method === 'OPTIONS') {
        return new Response(null, { status: 204, headers: CORS_HEADERS });
      }

      const url = new URL(request.url);
      const path = url.pathname.replace(/\/+$/, '') || '/';

      try {
        if (request.method === 'GET' && path === '/health') {
          return jsonResponse({ ok: true, time: getNow().toISOString() });
        }

        // CI admin webhook to bump Config.latest_version in the Sheet after building a new APK tag
        if (request.method === 'POST' && path === '/admin/release') {
          if (!authenticateAdmin(request, env)) {
            return errorResponse('Unauthorized admin request.', 401);
          }
          const body = await parseJsonBody<{ version?: string; download_url?: string }>(request);
          const version = body.version?.trim().replace(/^v/i, '');
          if (!version || !/^\d+\.\d+\.\d+$/.test(version)) {
            return errorResponse('Valid semver version (e.g. "1.2.0") is required.', 400);
          }
          const sheets = getSheets(env);
          const push = getPush(env);
          const prevSnapshot = await sheets.readAll();
          const prevVersion = prevSnapshot.config.latest_version;

          await sheets.setConfigValue('latest_version', version);
          if (body.download_url?.trim()) {
            await sheets.setConfigValue('apk_download_url', body.download_url.trim());
          }

          // Notify both partners when a new version is published
          const versionChange = evaluateVersionGate(prevVersion, version, '');
          const isRequired = versionChange.status === 'update_required';
          const title = isRequired
            ? `Update required: Duo Hub v${version}`
            : `Duo Hub v${version} is ready`;
          const notifBody = isRequired
            ? 'Open Duo Hub to install the required update.'
            : 'Open Duo Hub and tap Update to install the latest version.';

          const notified: PartnerId[] = [];
          for (const partner of ['p1', 'p2'] as PartnerId[]) {
            try {
              const sent = await dispatchNotification(env.DUO_HUB_KV, push, {
                to: partner,
                rule: 'app_update_available',
                title,
                body: notifBody,
                data: { type: 'app_update', version },
              });
              if (sent) notified.push(partner);
            } catch (err) {
              console.error(`Update notification failed for ${partner}:`, err);
            }
          }

          return jsonResponse({ ok: true, latest_version: version, notified });
        }

        // All remaining endpoints require Partner A or Partner B token
        const me: PartnerId | null = authenticatePartner(request, env);
        if (!me) {
          return errorResponse('Unauthorized. Provide a valid personal Bearer token.', 401);
        }

        if (request.method === 'GET' && path === '/download/latest.apk') {
          return handleApkDownload(env, fetchImpl);
        }

        const sheets = getSheets(env);
        const push = getPush(env);
        const now = getNow();
        const nowIso = now.toISOString();

        // Full sync snapshot (always allowed so outdated apps still receive version gate info)
        if (request.method === 'GET' && path === '/api/sync') {
          const [data, fxRates, notifPrefs] = await Promise.all([
            sheets.readAll(),
            getFxRatesToChf(env.DUO_HUB_KV, fetchImpl),
            getNotificationPrefs(env.DUO_HUB_KV, me),
          ]);

          const appVersion = request.headers.get('X-App-Version');
          const version = evaluateVersionGate(
            appVersion,
            data.config.latest_version,
            resolveDownloadUrl(data.config, request),
          );

          const snapshot: SyncSnapshot = {
            me,
            synced_at: nowIso,
            version,
            config: {
              ...data.config,
              apk_download_url: resolveDownloadUrl(data.config, request),
            },
            balance: calculateBalance(data.expenses, data.config.home_currency),
            expenses: data.expenses,
            groceries: data.groceries,
            tasks: data.tasks,
            notes: data.notes,
            history: data.history,
            fx_rates: fxRates,
            notification_prefs: notifPrefs,
          };
          return jsonResponse(snapshot);
        }

        // Device FCM registration & notification prefs (always allowed)
        if (request.method === 'POST' && path === '/api/devices/fcm') {
          const body = await parseJsonBody<{ fcm_token?: string }>(request);
          if (!body.fcm_token?.trim()) {
            return errorResponse('fcm_token is required.', 400);
          }
          await registerFcmToken(env.DUO_HUB_KV, me, body.fcm_token);
          return jsonResponse({ ok: true, partner: me });
        }

        if (request.method === 'GET' && path === '/api/notifications/prefs') {
          const prefs = await getNotificationPrefs(env.DUO_HUB_KV, me);
          return jsonResponse({ prefs, rules: NOTIFICATION_RULES });
        }

        if (request.method === 'PUT' && path === '/api/notifications/prefs') {
          const body = await parseJsonBody<Partial<NotificationPrefs>>(request);
          const prefs = await saveNotificationPrefs(env.DUO_HUB_KV, me, body);
          return jsonResponse({ prefs, rules: NOTIFICATION_RULES });
        }

        if (request.method === 'POST' && path === '/api/notifications/test') {
          const token = await env.DUO_HUB_KV.get(`fcm_token_${me}`);
          if (!token) {
            return errorResponse(`No FCM device token registered for ${me}.`, 404);
          }
          await push.send(token, {
            to: me,
            rule: 'task_assigned',
            title: 'Duo Hub test notification',
            body: 'Push notifications are working!',
            data: { tab: 'tasks' },
          });
          return jsonResponse({ ok: true, sent_to: me });
        }

        // Read Sheet snapshot once for version-gate check & notifications on write routes
        const snapshotData = await sheets.readAll();
        const blocked = await enforceWriteVersionGate(request, snapshotData.config);
        if (blocked) return blocked;

        // --- EXPENSES ---
        if (request.method === 'POST' && path === '/api/expenses') {
          const input = await parseJsonBody<ExpenseInput>(request);
          const currency = (input.orig_currency || snapshotData.config.home_currency).toUpperCase();
          const fxRate = await resolveFxRateToChf(
            currency,
            input.fx_rate,
            env.DUO_HUB_KV,
            snapshotData.config.home_currency,
            fetchImpl,
          );
          const existing = input.id
            ? snapshotData.expenses.find((e) => e.id === input.id)
            : undefined;
          const isNew = !existing;
          const expense = buildExpenseRecord(
            input,
            fxRate,
            snapshotData.config.home_currency,
            existing?.created_at || nowIso,
          );
          await sheets.upsertExpense(expense);

          const histEntry = createHistoryEntry({
            entity_type: 'expense',
            entity_id: expense.id,
            action: isNew ? 'created' : 'edited',
            actor: me,
            message: isNew
              ? describeExpenseCreated(expense, snapshotData.config)
              : describeExpenseEdited(existing, expense, snapshotData.config),
            created_at: nowIso,
          });
          await sheets.appendHistory([histEntry]);

          if (isNew) {
            const msg = buildExpenseNotification(me, expense, snapshotData.config);
            await notifySafely(env, dispatchNotification(env.DUO_HUB_KV, push, msg), ctx);
          }
          return jsonResponse({ ok: true, expense, history_entry: histEntry }, isNew ? 201 : 200);
        }

        const expenseDeleteMatch = path.match(/^\/api\/expenses\/([^/]+)$/);
        if (request.method === 'DELETE' && expenseDeleteMatch) {
          const id = decodeURIComponent(expenseDeleteMatch[1]);
          const existing = snapshotData.expenses.find((e) => e.id === id);
          const deleted = await sheets.deleteExpense(id);
          if (deleted && existing) {
            await sheets.appendHistory([
              createHistoryEntry({
                entity_type: 'expense',
                entity_id: id,
                action: 'deleted',
                actor: me,
                message: `Deleted expense "${existing.title}" (${snapshotData.config.home_currency} ${existing.amount_chf.toFixed(2)})`,
                created_at: nowIso,
              }),
            ]);
          }
          return jsonResponse({ ok: true, deleted });
        }

        // --- GROCERIES ---
        if (request.method === 'POST' && path === '/api/groceries') {
          const input = await parseJsonBody<GroceryInput>(request);
          const itemTitle = input.item?.trim();
          if (!itemTitle) return errorResponse('Grocery item name is required.', 400);

          const existing = input.id
            ? snapshotData.groceries.find((g) => g.id === input.id)
            : undefined;
          const isNew = !existing;
          const storeName =
            input.store !== undefined ? input.store.trim() : (existing?.store ?? '');
          const aisleName =
            input.aisle !== undefined ? input.aisle.trim() : (existing?.aisle ?? '');

          const grocery: GroceryItem = {
            id: existing?.id || input.id?.trim() || crypto.randomUUID(),
            item: itemTitle,
            qty: input.qty?.trim() ?? existing?.qty ?? '',
            priority: input.priority ?? existing?.priority ?? 'normal',
            aisle: aisleName,
            store: storeName,
            notes: input.notes?.trim() ?? existing?.notes ?? '',
            status: input.status ?? existing?.status ?? 'todo',
            added_by: existing?.added_by ?? me,
            updated_at: nowIso,
          };

          await sheets.upsertGrocery(grocery);

          // Automatically persist newly entered store names to Config.stores
          if (storeName) {
            const knownStore = snapshotData.config.stores.some(
              (s) => s.toLowerCase() === storeName.toLowerCase(),
            );
            if (!knownStore) {
              const nextStores = [...snapshotData.config.stores, storeName];
              await sheets.setConfigValue('stores', serializeConfigList(nextStores));
            }
          }

          if (isNew) {
            const msg = buildGroceryNotification(me, grocery, snapshotData.config);
            await notifySafely(env, dispatchNotification(env.DUO_HUB_KV, push, msg), ctx);
          }
          return jsonResponse({ ok: true, grocery }, isNew ? 201 : 200);
        }

        const groceryDeleteMatch = path.match(/^\/api\/groceries\/([^/]+)$/);
        if (request.method === 'DELETE' && groceryDeleteMatch) {
          const id = decodeURIComponent(groceryDeleteMatch[1]);
          const deleted = await sheets.deleteGrocery(id);
          return jsonResponse({ ok: true, deleted });
        }

        // --- TASKS ---
        if (request.method === 'POST' && path === '/api/tasks') {
          const input = await parseJsonBody<TaskInput>(request);
          const title = input.title?.trim();
          if (!title) return errorResponse('Task title is required.', 400);

          const existing = input.id
            ? snapshotData.tasks.find((t) => t.id === input.id)
            : undefined;
          const isNew = !existing;
          const nextStatus = input.status ?? existing?.status ?? 'todo';
          const wasJustCompleted =
            existing !== undefined && existing.status !== 'done' && nextStatus === 'done';

          const task: TaskItem = {
            id: existing?.id || input.id?.trim() || crypto.randomUUID(),
            title,
            assignee: input.assignee ?? existing?.assignee ?? 'either',
            due_date: input.due_date?.trim() ?? existing?.due_date ?? '',
            priority: input.priority ?? existing?.priority ?? 'normal',
            status: nextStatus,
            notes: input.notes?.trim() ?? existing?.notes ?? '',
            created_by: existing?.created_by ?? me,
            updated_at: nowIso,
          };

          const wasReassigned =
            existing !== undefined && existing.assignee !== task.assignee;

          await sheets.upsertTask(task);

          const taskHistory = isNew
            ? [
                createHistoryEntry({
                  entity_type: 'task',
                  entity_id: task.id,
                  action: 'created',
                  actor: me,
                  message: describeTaskCreated(task, snapshotData.config),
                  created_at: nowIso,
                }),
              ]
            : buildTaskChangeEvents(existing, task, me, snapshotData.config, nowIso);

          if (taskHistory.length > 0) {
            await sheets.appendHistory(taskHistory);
          }

          if (isNew || wasJustCompleted || wasReassigned) {
            const msg = buildTaskNotification(me, task, snapshotData.config, wasJustCompleted);
            if (msg) {
              await notifySafely(env, dispatchNotification(env.DUO_HUB_KV, push, msg), ctx);
            }
          }
          return jsonResponse({ ok: true, task, history_entries: taskHistory }, isNew ? 201 : 200);
        }

        const taskDeleteMatch = path.match(/^\/api\/tasks\/([^/]+)$/);
        if (request.method === 'DELETE' && taskDeleteMatch) {
          const id = decodeURIComponent(taskDeleteMatch[1]);
          const existing = snapshotData.tasks.find((t) => t.id === id);
          const deleted = await sheets.deleteTask(id);
          if (deleted && existing) {
            await sheets.appendHistory([
              createHistoryEntry({
                entity_type: 'task',
                entity_id: id,
                action: 'deleted',
                actor: me,
                message: `Deleted task "${existing.title}"`,
                created_at: nowIso,
              }),
            ]);
          }
          return jsonResponse({ ok: true, deleted });
        }

        // --- HISTORY COMMENTS (Expenses & Tasks) ---
        if (request.method === 'POST' && path === '/api/history/comment') {
          const input = await parseJsonBody<CommentInput>(request);
          if (input.entity_type !== 'expense' && input.entity_type !== 'task') {
            return errorResponse('entity_type must be "expense" or "task".', 400);
          }
          const entityId = input.entity_id?.trim();
          const message = input.message?.trim();
          if (!entityId) return errorResponse('entity_id is required.', 400);
          if (!message) return errorResponse('Comment message is required.', 400);

          const entityTitle =
            input.entity_type === 'expense'
              ? snapshotData.expenses.find((e) => e.id === entityId)?.title ?? 'Expense'
              : snapshotData.tasks.find((t) => t.id === entityId)?.title ?? 'Task';

          const entry = createHistoryEntry({
            id: input.id,
            entity_type: input.entity_type,
            entity_id: entityId,
            action: 'comment',
            actor: me,
            message,
            created_at: nowIso,
          });
          await sheets.appendHistory([entry]);

          const msg = buildCommentNotification({
            actor: me,
            entityType: input.entity_type,
            entityId,
            entityTitle,
            message,
            config: snapshotData.config,
          });
          await notifySafely(env, dispatchNotification(env.DUO_HUB_KV, push, msg), ctx);

          return jsonResponse({ ok: true, entry }, 201);
        }

        // --- NOTES ---
        if (request.method === 'POST' && path === '/api/notes') {
          const input = await parseJsonBody<NoteInput>(request);
          const title = input.title?.trim();
          if (!title) return errorResponse('Note title is required.', 400);

          const existing = input.id
            ? snapshotData.notes.find((n) => n.id === input.id)
            : undefined;
          const isNew = !existing;
          const tag = input.tag?.trim() || existing?.tag || snapshotData.config.note_tags[0] || 'Ideas';

          const note: NoteItem = {
            id: existing?.id || input.id?.trim() || crypto.randomUUID(),
            title,
            body: input.body?.trim() ?? existing?.body ?? '',
            tag,
            pinned: input.pinned ?? existing?.pinned ?? false,
            updated_by: me,
            updated_at: nowIso,
          };

          await sheets.upsertNote(note);

          const knownTag = snapshotData.config.note_tags.some(
            (t) => t.toLowerCase() === tag.toLowerCase(),
          );
          if (!knownTag) {
            const nextTags = [...snapshotData.config.note_tags, tag];
            await sheets.setConfigValue('note_tags', serializeConfigList(nextTags));
          }

          if (isNew) {
            const msg = buildNoteNotification(me, note, snapshotData.config);
            await notifySafely(env, dispatchNotification(env.DUO_HUB_KV, push, msg), ctx);
          }
          return jsonResponse({ ok: true, note }, isNew ? 201 : 200);
        }

        const noteDeleteMatch = path.match(/^\/api\/notes\/([^/]+)$/);
        if (request.method === 'DELETE' && noteDeleteMatch) {
          const id = decodeURIComponent(noteDeleteMatch[1]);
          const deleted = await sheets.deleteNote(id);
          return jsonResponse({ ok: true, deleted });
        }

        // --- EXTENSIBLE CONFIG LISTS (stores, aisles, expense_categories, note_tags) ---
        if (request.method === 'POST' && path === '/api/config/list') {
          const body = await parseJsonBody<{
            key?: string;
            add?: string;
            remove?: string;
            items?: string[];
          }>(request);

          const key = body.key?.trim();
          if (!key || !CONFIG_LIST_KEYS.has(key)) {
            return errorResponse(
              `Invalid config list key. Allowed: ${Array.from(CONFIG_LIST_KEYS).join(', ')}`,
              400,
            );
          }

          const currentList = snapshotData.config[key as keyof Pick<AppConfig, 'stores' | 'aisles' | 'expense_categories' | 'note_tags'>];
          let nextList: string[];

          if (Array.isArray(body.items)) {
            nextList = body.items;
          } else {
            nextList = [...currentList];
            if (body.add?.trim()) {
              nextList.push(body.add.trim());
            }
            if (body.remove?.trim()) {
              const target = body.remove.trim().toLowerCase();
              nextList = nextList.filter((item) => item.toLowerCase() !== target);
            }
          }

          const serialized = serializeConfigList(nextList);
          await sheets.setConfigValue(key, serialized);
          return jsonResponse({ ok: true, key, items: JSON.parse(serialized) as string[] });
        }

        // --- MANUAL ARCHIVE TRIGGER ---
        if (request.method === 'POST' && path === '/api/archive/run') {
          const body = await request.text();
          let days = 30;
          if (body.trim()) {
            const parsed = JSON.parse(body) as { older_than_days?: number };
            if (typeof parsed.older_than_days === 'number' && parsed.older_than_days >= 0) {
              days = parsed.older_than_days;
            }
          }
          const result = await sheets.archiveOldDoneItems(days, now);
          return jsonResponse({ ok: true, ...result });
        }

        return errorResponse(`Route not found: ${request.method} ${path}`, 404);
      } catch (err) {
        const message = err instanceof Error ? err.message : 'Internal server error';
        const status =
          message.includes('required') ||
          message.includes('Invalid') ||
          message.includes('must') ||
          message.includes('Unknown exchange rate')
            ? 400
            : 500;
        return errorResponse(message, status);
      }
    },

    async scheduled(
      controller: { cron: string },
      env: Env,
      _ctx?: { waitUntil(p: Promise<unknown>): void },
    ): Promise<void> {
      const sheets = getSheets(env);
      const push = getPush(env);
      const now = getNow();

      if (controller.cron === '0 2 * * SUN') {
        // Weekly Sunday archive cleanup (>30 days old done groceries & tasks)
        await sheets.archiveOldDoneItems(30, now);
        return;
      }

      // Daily morning trigger: refresh FX rates + send task reminders
      await refreshFxRatesToChf(env.DUO_HUB_KV, fetchImpl).catch((err) => {
        console.error('FX refresh failed:', err);
      });

      const snapshot = await sheets.readAll();
      await runDailyTaskReminders(
        snapshot.tasks,
        env.DUO_HUB_KV,
        push,
        env.TIMEZONE || 'Europe/Zurich',
        now,
      );
    },
  };
}

export default createWorker();
