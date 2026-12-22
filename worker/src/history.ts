import type {
  AppConfig,
  Expense,
  HistoryAction,
  HistoryActor,
  HistoryEntityType,
  HistoryEntry,
  TaskAssignee,
  TaskItem,
} from './types.ts';

function partnerName(id: 'p1' | 'p2', config: AppConfig): string {
  return id === 'p1' ? config.partner_a_name : config.partner_b_name;
}

function assigneeLabel(assignee: TaskAssignee, config: AppConfig): string {
  switch (assignee) {
    case 'p1':
      return config.partner_a_name;
    case 'p2':
      return config.partner_b_name;
    case 'both':
      return 'Both';
    default:
      return 'Either';
  }
}

export function createHistoryEntry(params: {
  id?: string;
  entity_type: HistoryEntityType;
  entity_id: string;
  action: HistoryAction;
  actor: HistoryActor;
  message: string;
  created_at: string;
}): HistoryEntry {
  return {
    id: params.id?.trim() || crypto.randomUUID(),
    entity_type: params.entity_type,
    entity_id: params.entity_id,
    action: params.action,
    actor: params.actor,
    message: params.message.trim(),
    created_at: params.created_at,
  };
}

export function describeExpenseCreated(expense: Expense, config: AppConfig): string {
  const payer = partnerName(expense.paid_by, config);
  const receiver = partnerName(expense.paid_by === 'p1' ? 'p2' : 'p1', config);
  const amountPart =
    expense.orig_currency !== config.home_currency
      ? `${expense.orig_currency} ${expense.orig_amount.toFixed(2)} → ${config.home_currency} ${expense.amount_chf.toFixed(2)}`
      : `${config.home_currency} ${expense.amount_chf.toFixed(2)}`;

  if (expense.split_type === 'settlement') {
    return `Settled up: ${amountPart} (${payer} → ${receiver})`;
  }
  if (expense.split_type === 'transfer') {
    return `Recorded transfer: ${amountPart} (${payer} → ${receiver})`;
  }
  return `Created expense: ${amountPart} (${expense.split_type}, paid by ${payer})`;
}

export function describeExpenseEdited(
  prev: Expense,
  next: Expense,
  config: AppConfig,
): string {
  const changes: string[] = [];
  if (prev.title !== next.title) {
    changes.push(`Title "${prev.title}" → "${next.title}"`);
  }
  if (prev.amount_chf !== next.amount_chf || prev.orig_currency !== next.orig_currency) {
    changes.push(
      `Amount ${config.home_currency} ${prev.amount_chf.toFixed(2)} → ${config.home_currency} ${next.amount_chf.toFixed(2)}`,
    );
  }
  if (prev.paid_by !== next.paid_by) {
    changes.push(`Paid by ${partnerName(prev.paid_by, config)} → ${partnerName(next.paid_by, config)}`);
  }
  if (prev.split_type !== next.split_type || prev.p1_share_chf !== next.p1_share_chf) {
    changes.push(
      `Split ${prev.split_type} → ${next.split_type} (${config.partner_a_name}: ${next.p1_share_chf.toFixed(2)}, ${config.partner_b_name}: ${next.p2_share_chf.toFixed(2)})`,
    );
  }
  if (prev.category !== next.category) {
    changes.push(`Category ${prev.category} → ${next.category}`);
  }
  if (prev.date !== next.date) {
    changes.push(`Date ${prev.date} → ${next.date}`);
  }
  if (prev.notes !== next.notes) {
    changes.push('Updated notes');
  }
  return changes.length > 0 ? changes.join('; ') : 'Updated expense';
}

export function describeTaskCreated(task: TaskItem, config: AppConfig): string {
  const parts = [`assigned to ${assigneeLabel(task.assignee, config)}`];
  if (task.due_date) parts.push(`due ${task.due_date}`);
  if (task.priority !== 'normal') parts.push(`${task.priority} priority`);
  return `Created task (${parts.join(', ')})`;
}

export function buildTaskChangeEvents(
  prev: TaskItem,
  next: TaskItem,
  actor: 'p1' | 'p2',
  config: AppConfig,
  nowIso: string,
): HistoryEntry[] {
  const events: HistoryEntry[] = [];

  if (prev.status !== next.status) {
    events.push(
      createHistoryEntry({
        entity_type: 'task',
        entity_id: next.id,
        action: next.status === 'done' ? 'completed' : 'reopened',
        actor,
        message: next.status === 'done' ? 'Marked task as done' : 'Reopened task',
        created_at: nowIso,
      }),
    );
  }

  const changes: string[] = [];
  if (prev.title !== next.title) {
    changes.push(`Title "${prev.title}" → "${next.title}"`);
  }
  if (prev.assignee !== next.assignee) {
    changes.push(
      `Assignee ${assigneeLabel(prev.assignee, config)} → ${assigneeLabel(next.assignee, config)}`,
    );
  }
  if (prev.due_date !== next.due_date) {
    changes.push(`Due date ${prev.due_date || 'none'} → ${next.due_date || 'none'}`);
  }
  if (prev.priority !== next.priority) {
    changes.push(`Priority ${prev.priority} → ${next.priority}`);
  }
  if (prev.notes !== next.notes) {
    changes.push('Updated notes');
  }

  if (changes.length > 0) {
    events.push(
      createHistoryEntry({
        entity_type: 'task',
        entity_id: next.id,
        action: 'edited',
        actor,
        message: changes.join('; '),
        created_at: nowIso,
      }),
    );
  }

  return events;
}
