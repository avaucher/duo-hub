import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(duoHubProvider).snapshot;
    if (snap == null) return const Center(child: CircularProgressIndicator());

    final cfg = snap.config;
    final bal = snap.balance;
    final cs = Theme.of(context).colorScheme;
    final sorted = [...snap.expenses]..sort((a, b) => b.date.compareTo(a.date));

    final absNet = bal.netP1Chf.abs();
    final String summaryText;
    if (absNet < 0.01) {
      summaryText = 'All settled up!';
    } else if (bal.netP1Chf > 0) {
      summaryText = '${cfg.partnerBName} owes ${cfg.partnerAName} ${cfg.homeCurrency} ${absNet.toStringAsFixed(2)}';
    } else {
      summaryText = '${cfg.partnerAName} owes ${cfg.partnerBName} ${cfg.homeCurrency} ${absNet.toStringAsFixed(2)}';
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(duoHubProvider.notifier).syncNow(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Card.filled(
            color: cs.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          summaryText,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: cs.onSecondaryContainer,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Total spent: ${cfg.homeCurrency} ${bal.totalSpentChf.toStringAsFixed(2)}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: cs.onSecondaryContainer),
                        ),
                      ],
                    ),
                  ),
                  if (absNet >= 0.01)
                    FilledButton(
                      onPressed: () => showSettleUpDialog(context, ref),
                      child: const Text('Settle Up'),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (sorted.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('No expenses yet. Tap + to add one.')),
            )
          else
            ...sorted.map((e) {
              final isSettlement = e.splitType == 'settlement';
              final payerName = cfg.partnerName(e.paidBy);
              final foreignNote = e.origCurrency != cfg.homeCurrency
                  ? ' (${e.origCurrency} ${e.origAmount.toStringAsFixed(2)})'
                  : '';
              return Card.outlined(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isSettlement ? cs.tertiaryContainer : cs.primaryContainer,
                    child: Icon(
                      isSettlement ? Icons.handshake_outlined : Icons.receipt_long_outlined,
                      size: 20,
                    ),
                  ),
                  title: Text(e.title),
                  subtitle: Text(
                    '${e.date} · Paid by $payerName · ${e.splitType} · ${e.category}',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${cfg.homeCurrency} ${e.amountChf.toStringAsFixed(2)}',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      if (foreignNote.isNotEmpty)
                        Text(foreignNote.trim(), style: Theme.of(context).textTheme.labelSmall),
                    ],
                  ),
                  onTap: () => showExpenseEditorSheet(context, ref, existing: e),
                ),
              );
            }),
        ],
      ),
    );
  }
}

Future<void> showSettleUpDialog(BuildContext context, WidgetRef ref) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final net = snap.balance.netP1Chf;
  if (net.abs() < 0.01) return;

  // If net > 0, p2 owes p1 -> p2 pays p1. If net < 0, p1 owes p2 -> p1 pays p2.
  final debtor = net > 0 ? 'p2' : 'p1';
  final creditor = net > 0 ? 'p1' : 'p2';
  final debtorName = snap.config.partnerName(debtor);
  final creditorName = snap.config.partnerName(creditor);
  final amountCtrl = TextEditingController(text: net.abs().toStringAsFixed(2));

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Settle Up'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$debtorName pays $creditorName:'),
          const SizedBox(height: 12),
          TextField(
            controller: amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount (${snap.config.homeCurrency})',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Record Settlement')),
      ],
    ),
  );

  if (confirmed == true) {
    final amt = double.tryParse(amountCtrl.text.replaceAll(',', '.'));
    if (amt != null && amt > 0) {
      await ref.read(duoHubProvider.notifier).saveExpense(
            date: DateFormat('yyyy-MM-dd').format(DateTime.now()),
            title: 'Settlement: $debtorName → $creditorName',
            origAmount: amt,
            origCurrency: snap.config.homeCurrency,
            paidBy: debtor,
            splitType: 'settlement',
            category: 'Settlement',
          );
    }
  }
}

Future<void> showExpenseEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  Expense? existing,
}) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final cfg = snap.config;

  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final amountCtrl = TextEditingController(
    text: existing != null ? existing.origAmount.toStringAsFixed(2) : '',
  );
  final p1ShareCtrl = TextEditingController(
    text: existing != null ? existing.p1ShareChf.toStringAsFixed(2) : '',
  );
  final p1PctCtrl = TextEditingController(text: '50');
  final fxCtrl = TextEditingController(
    text: existing != null && existing.origCurrency != cfg.homeCurrency
        ? existing.fxRate.toString()
        : '',
  );
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');

  var date = existing?.date ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
  var currency = existing?.origCurrency ?? cfg.homeCurrency;
  var paidBy = existing?.paidBy ?? snap.me;
  var splitType = existing?.splitType ?? '50/50';
  var category = existing?.category ?? cfg.expenseCategories.first;

  final currencies = <String>{
    cfg.homeCurrency,
    'EUR',
    'USD',
    'GBP',
    'JPY',
    ...snap.fxRates.keys,
  }.toList()
    ..sort();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final origAmt = double.tryParse(amountCtrl.text.replaceAll(',', '.')) ?? 0;
        final rate = currency == cfg.homeCurrency
            ? 1.0
            : (double.tryParse(fxCtrl.text.replaceAll(',', '.')) ??
                snap.fxRates[currency] ??
                1.0);
        final previewChf = origAmt * rate;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      existing == null ? 'New Expense' : 'Edit Expense',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const Spacer(),
                    if (existing != null)
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await ref.read(duoHubProvider.notifier).deleteExpense(existing.id);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'e.g. Migros weekly shop',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Amount',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setModalState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: currencies.contains(currency) ? currency : cfg.homeCurrency,
                        decoration: const InputDecoration(
                          labelText: 'Currency',
                          border: OutlineInputBorder(),
                        ),
                        items: currencies
                            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) => setModalState(() {
                          currency = v ?? cfg.homeCurrency;
                          fxCtrl.text = currency == cfg.homeCurrency
                              ? ''
                              : (snap.fxRates[currency]?.toStringAsFixed(4) ?? '');
                        }),
                      ),
                    ),
                  ],
                ),
                if (currency != cfg.homeCurrency) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: fxCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: '1 $currency = ? ${cfg.homeCurrency}',
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) => setModalState(() {}),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '≈ ${cfg.homeCurrency} ${previewChf.toStringAsFixed(2)}',
                        style: Theme.of(ctx).textTheme.titleSmall,
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'p1', label: Text('Paid: ${cfg.partnerAName}')),
                    ButtonSegment(value: 'p2', label: Text('Paid: ${cfg.partnerBName}')),
                  ],
                  selected: {paidBy},
                  onSelectionChanged: (s) => setModalState(() => paidBy = s.first),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('50 / 50'),
                      selected: splitType == '50/50',
                      onSelected: (_) => setModalState(() => splitType = '50/50'),
                    ),
                    ChoiceChip(
                      label: const Text('Exact CHF'),
                      selected: splitType == 'exact',
                      onSelected: (_) => setModalState(() => splitType = 'exact'),
                    ),
                    ChoiceChip(
                      label: const Text('% Split'),
                      selected: splitType == 'percent',
                      onSelected: (_) => setModalState(() => splitType = 'percent'),
                    ),
                    ChoiceChip(
                      label: const Text('100% Other'),
                      selected: splitType == 'full_other',
                      onSelected: (_) => setModalState(() => splitType = 'full_other'),
                    ),
                  ],
                ),
                if (splitType == 'exact') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: p1ShareCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: "${cfg.partnerAName}'s share (${cfg.homeCurrency})",
                      helperText:
                          'Remainder goes automatically to ${cfg.partnerBName} (Total: ${previewChf.toStringAsFixed(2)} ${cfg.homeCurrency})',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
                if (splitType == 'percent') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: p1PctCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: "${cfg.partnerAName}'s percentage (0–100)",
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: cfg.expenseCategories.contains(category)
                            ? category
                            : cfg.expenseCategories.first,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          border: OutlineInputBorder(),
                        ),
                        items: cfg.expenseCategories
                            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) => setModalState(() => category = v ?? category),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setModalState(() => date = DateFormat('yyyy-MM-dd').format(picked));
                        }
                      },
                      icon: const Icon(Icons.calendar_today, size: 16),
                      label: Text(date),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final amt = double.tryParse(amountCtrl.text.replaceAll(',', '.'));
                    if (titleCtrl.text.trim().isEmpty || amt == null || amt <= 0) return;

                    final manualFx = currency == cfg.homeCurrency
                        ? null
                        : double.tryParse(fxCtrl.text.replaceAll(',', '.'));
                    final p1Share = splitType == 'exact'
                        ? double.tryParse(p1ShareCtrl.text.replaceAll(',', '.'))
                        : null;
                    final p1Pct = splitType == 'percent'
                        ? double.tryParse(p1PctCtrl.text.replaceAll(',', '.'))
                        : null;

                    Navigator.pop(ctx);
                    await ref.read(duoHubProvider.notifier).saveExpense(
                          id: existing?.id,
                          date: date,
                          title: titleCtrl.text.trim(),
                          origAmount: amt,
                          origCurrency: currency,
                          manualFxRate: manualFx,
                          paidBy: paidBy,
                          splitType: splitType,
                          p1ShareChf: p1Share,
                          p1Percent: p1Pct,
                          category: category,
                          notes: notesCtrl.text.trim(),
                        );
                  },
                  child: const Text('Save Expense'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
