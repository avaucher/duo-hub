export type PartnerId = 'p1' | 'p2';
export type TaskAssignee = 'p1' | 'p2' | 'both' | 'either';
export type Priority = 'high' | 'normal' | 'low';
export type ItemStatus = 'todo' | 'done';
export type SplitType = '50/50' | 'exact' | 'percent' | 'full_other' | 'transfer' | 'settlement';

export interface KVStore {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
  delete(key: string): Promise<void>;
}

export interface Env {
  DUO_HUB_KV: KVStore;
  SPREADSHEET_ID: string;
  GOOGLE_SERVICE_ACCOUNT_JSON: string;
  PARTNER_A_TOKEN: string;
  PARTNER_B_TOKEN: string;
  ADMIN_TOKEN?: string;
  FCM_PROJECT_ID?: string;
  GITHUB_REPO?: string;
  GITHUB_TOKEN?: string;
  TIMEZONE?: string;
}

export interface Expense {
  id: string;
  date: string; // YYYY-MM-DD
  title: string;
  orig_amount: number;
  orig_currency: string;
  fx_rate: number;
  amount_chf: number;
  paid_by: PartnerId;
  split_type: SplitType;
  p1_share_chf: number;
  p2_share_chf: number;
  category: string;
  notes: string;
  created_at: string;
}

export interface GroceryItem {
  id: string;
  item: string;
  qty: string;
  priority: Priority;
  aisle: string;
  store: string;
  notes: string;
  status: ItemStatus;
  added_by: PartnerId;
  updated_at: string;
}

export interface TaskItem {
  id: string;
  title: string;
  assignee: TaskAssignee;
  due_date: string; // YYYY-MM-DD or ''
  priority: Priority;
  status: ItemStatus;
  notes: string;
  created_by: PartnerId;
  updated_at: string;
}

export interface NoteItem {
  id: string;
  title: string;
  body: string;
  tag: string;
  pinned: boolean;
  updated_by: PartnerId;
  updated_at: string;
}

export interface AppConfig {
  latest_version: string;
  apk_download_url: string;
  home_currency: string;
  partner_a_name: string;
  partner_b_name: string;
  stores: string[];
  aisles: string[];
  expense_categories: string[];
  note_tags: string[];
}

export type VersionGateStatus = 'up_to_date' | 'update_available' | 'update_required';

export interface VersionCheckResult {
  status: VersionGateStatus;
  current_version: string;
  latest_version: string;
  download_url: string;
  message: string;
}

export interface BalanceSummary {
  /** Positive means Partner B (p2) owes Partner A (p1); negative means p1 owes p2. */
  net_p1_chf: number;
  total_spent_chf: number;
  p1_paid_chf: number;
  p2_paid_chf: number;
  home_currency: string;
}

export type HistoryEntityType = 'expense' | 'task';
export type HistoryAction =
  | 'created'
  | 'edited'
  | 'completed'
  | 'reopened'
  | 'archived'
  | 'deleted'
  | 'comment';
export type HistoryActor = PartnerId | 'system';

export interface HistoryEntry {
  id: string;
  entity_type: HistoryEntityType;
  entity_id: string;
  action: HistoryAction;
  actor: HistoryActor;
  message: string;
  created_at: string;
}

export interface CommentInput {
  id?: string;
  entity_type: HistoryEntityType;
  entity_id: string;
  message: string;
}

export type NotificationRuleId =
  | 'expense_added'
  | 'expense_settled'
  | 'grocery_added_high'
  | 'grocery_added_any'
  | 'task_assigned'
  | 'task_completed'
  | 'task_due_reminder'
  | 'note_added'
  | 'comment_added'
  | 'app_update_available';

export type NotificationPrefs = Record<NotificationRuleId, boolean>;

export interface SyncSnapshot {
  me: PartnerId;
  synced_at: string;
  version: VersionCheckResult;
  config: AppConfig;
  balance: BalanceSummary;
  expenses: Expense[];
  groceries: GroceryItem[];
  tasks: TaskItem[];
  notes: NoteItem[];
  history: HistoryEntry[];
  fx_rates: Record<string, number>;
  notification_prefs: NotificationPrefs;
}

export interface ExpenseInput {
  id?: string;
  date?: string;
  title: string;
  orig_amount: number;
  orig_currency?: string;
  fx_rate?: number;
  paid_by: PartnerId;
  split_type: SplitType;
  p1_share_chf?: number;
  p2_share_chf?: number;
  p1_percent?: number;
  category?: string;
  notes?: string;
}

export interface GroceryInput {
  id?: string;
  item: string;
  qty?: string;
  priority?: Priority;
  aisle?: string;
  store?: string;
  notes?: string;
  status?: ItemStatus;
}

export interface TaskInput {
  id?: string;
  title: string;
  assignee: TaskAssignee;
  due_date?: string;
  priority?: Priority;
  status?: ItemStatus;
  notes?: string;
}

export interface NoteInput {
  id?: string;
  title: string;
  body?: string;
  tag?: string;
  pinned?: boolean;
}
