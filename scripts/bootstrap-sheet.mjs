#!/usr/bin/env node
/**
 * Optional zero-dependency script to initialize/reset all 7 Duo Hub tabs
 * on any Google Sheet shared with your Service Account.
 *
 * Usage:
 *   GOOGLE_SERVICE_ACCOUNT_JSON="$(cat service-account.json)" \
 *   SPREADSHEET_ID="1tzBEfHInttYHJGurKRXMUxpXibcUIR7BLO9osiUwSRs" \
 *   node scripts/bootstrap-sheet.mjs
 */
import { getGoogleAccessToken } from '../worker/src/google-auth.ts';
import { SHEETS_SCOPE } from '../worker/src/sheets.ts';

const HEADERS = {
  Expenses: [
    'id', 'date', 'title', 'orig_amount', 'orig_currency', 'fx_rate',
    'amount_chf', 'paid_by', 'split_type', 'p1_share_chf', 'p2_share_chf',
    'category', 'notes', 'created_at',
  ],
  Groceries: [
    'id', 'item', 'qty', 'priority', 'aisle', 'store',
    'notes', 'status', 'added_by', 'updated_at',
  ],
  Tasks: [
    'id', 'title', 'assignee', 'due_date', 'priority',
    'status', 'notes', 'created_by', 'updated_at',
  ],
  Notes: ['id', 'title', 'body', 'tag', 'pinned', 'updated_by', 'updated_at'],
  History: ['id', 'entity_type', 'entity_id', 'action', 'actor', 'message', 'created_at'],
  Config: ['key', 'value'],
  Archive: ['source_tab', 'archived_at', 'id', 'summary', 'raw_json'],
};

const DEFAULT_CONFIG = [
  ['latest_version', '1.0.0'],
  ['apk_download_url', '/download/latest.apk'],
  ['home_currency', 'CHF'],
  ['partner_a_name', 'Alain'],
  ['partner_b_name', 'Partner'],
  ['stores', JSON.stringify(['Migros', 'Coop', 'Denner', 'Pharmacy', 'Hardware'])],
  ['aisles', JSON.stringify(['Produce', 'Bakery', 'Dairy & Eggs', 'Meat & Fish', 'Pantry', 'Frozen', 'Household', 'Other'])],
  ['expense_categories', JSON.stringify(['Groceries', 'Dining', 'Rent & Utilities', 'Transport', 'Travel', 'Home', 'Health', 'Fun', 'Other'])],
  ['note_tags', JSON.stringify(['Restaurants', 'Movies', 'Trips', 'Household Info', 'Ideas'])],
];

const SUMMARY_ROWS = [
  ['Duo Hub — Live Overview', ''],
  ['', ''],
  ['Metric', 'Value'],
  ['Net Balance (CHF, + means Partner B owes Partner A)', '=SUMIF(Expenses!H:H,"p1",Expenses!G:G)-SUM(Expenses!J:J)'],
  ['Status', '=IF(B4>0.005, INDEX(Config!B:B,MATCH("partner_b_name",Config!A:A,0))&" owes "&INDEX(Config!B:B,MATCH("partner_a_name",Config!A:A,0))&" CHF "&TEXT(B4,"0.00"), IF(B4<-0.005, INDEX(Config!B:B,MATCH("partner_a_name",Config!A:A,0))&" owes "&INDEX(Config!B:B,MATCH("partner_b_name",Config!A:A,0))&" CHF "&TEXT(ABS(B4),"0.00"), "All settled up!"))'],
  ['Total Shared Spend (CHF)', '=SUMIFS(Expenses!G:G,Expenses!I:I,"<>settlement",Expenses!I:I,"<>transfer",Expenses!I:I,"<>split_type")'],
  ['Partner A Paid (CHF)', '=SUMIF(Expenses!H:H,"p1",Expenses!G:G)'],
  ['Partner B Paid (CHF)', '=SUMIF(Expenses!H:H,"p2",Expenses!G:G)'],
  ['', ''],
  ['Open Groceries', '=COUNTIF(Groceries!H:H,"todo")'],
  ['Urgent Groceries', '=COUNTIFS(Groceries!H:H,"todo",Groceries!D:D,"high")'],
  ['Open Tasks', '=COUNTIF(Tasks!F:F,"todo")'],
  ['Shared Notes', '=MAX(0,COUNTA(Notes!A:A)-1)'],
  ['Latest App Version', '=INDEX(Config!B:B,MATCH("latest_version",Config!A:A,0))'],
];

async function main() {
  const spreadsheetId = process.env.SPREADSHEET_ID;
  const saJson = process.env.GOOGLE_SERVICE_ACCOUNT_JSON;
  if (!spreadsheetId || !saJson) {
    console.error('Set SPREADSHEET_ID and GOOGLE_SERVICE_ACCOUNT_JSON environment variables.');
    process.exit(1);
  }

  const token = await getGoogleAccessToken(saJson, [SHEETS_SCOPE]);
  const base = `https://sheets.googleapis.com/v4/spreadsheets/${encodeURIComponent(spreadsheetId)}`;
  const headers = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };

  const metaResp = await fetch(`${base}?fields=sheets.properties(sheetId,title)`, { headers });
  if (!metaResp.ok) throw new Error(`Failed reading spreadsheet: ${await metaResp.text()}`);
  const meta = await metaResp.json();
  const existingTitles = new Set((meta.sheets || []).map((s) => s.properties.title));

  const requiredTabs = ['Summary', 'Expenses', 'Groceries', 'Tasks', 'Notes', 'History', 'Config', 'Archive'];
  const addReqs = requiredTabs
    .filter((t) => !existingTitles.has(t))
    .map((title) => ({
      addSheet: { properties: { title, gridProperties: { frozenRowCount: title === 'Summary' ? 3 : 1 } } },
    }));

  if (addReqs.length > 0) {
    const addResp = await fetch(`${base}:batchUpdate`, {
      method: 'POST',
      headers,
      body: JSON.stringify({ requests: addReqs }),
    });
    if (!addResp.ok) throw new Error(`Failed adding tabs: ${await addResp.text()}`);
  }

  const valueData = [
    { range: 'Summary!A1:B14', values: SUMMARY_ROWS },
    { range: 'Config!A1:B10', values: [HEADERS.Config, ...DEFAULT_CONFIG] },
    ...['Expenses', 'Groceries', 'Tasks', 'Notes', 'History', 'Archive'].map((tab) => ({
      range: `${tab}!A1`,
      values: [HEADERS[tab]],
    })),
  ];

  const valResp = await fetch(`${base}/values:batchUpdate`, {
    method: 'POST',
    headers,
    body: JSON.stringify({ valueInputOption: 'USER_ENTERED', data: valueData }),
  });
  if (!valResp.ok) throw new Error(`Failed writing headers: ${await valResp.text()}`);

  console.log(`Initialized Duo Hub schema on spreadsheet ${spreadsheetId}.`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
