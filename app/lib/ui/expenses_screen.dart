import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'history_section.dart';

class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(duoHubProvider).snapshot;
    if (snap == null) return const Center(child: CircularProgressIndicator());

    final cfg = snap.config;
    final bal = snap.balance;
    final cs = Theme.of(context).colorScheme;
    final sorted = sortExpenses(snap.expenses);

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
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => showTransferSheet(context, ref),
                        icon: const Icon(Icons.swap_horiz, size: 18),
                        label: const Text('Give / Transfer'),
                      ),
                      if (absNet >= 0.01)
                        FilledButton.icon(
                          onPressed: () => showSettleUpDialog(context, ref),
                          icon: const Icon(Icons.handshake_outlined, size: 18),
                          label: const Text('Settle Up'),
                        ),
                    ],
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
              final isTransfer = e.splitType == 'transfer';
              final payerName = cfg.partnerName(e.paidBy);
              final myShare = e.shareFor(snap.me);
              final foreignNote = e.origCurrency != cfg.homeCurrency
                  ? ' (${e.origCurrency} ${e.origAmount.toStringAsFixed(2)})'
                  : '';
              final subtitle = isSettlement
                  ? '${e.date} · Settlement · Paid by $payerName'
                  : isTransfer
                      ? '${e.date} · Transfer · Sent by $payerName'
                      : '${e.date} · Paid by $payerName · ${e.splitType} · ${e.category}';
              return Card.outlined(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (isSettlement || isTransfer)
                        ? cs.tertiaryContainer
                        : cs.primaryContainer,
                    child: Icon(
                      isSettlement
                          ? Icons.handshake_outlined
                          : isTransfer
                              ? Icons.swap_horiz
                              : Icons.receipt_long_outlined,
                      size: 20,
                    ),
                  ),
                  title: Text(e.title),
                  subtitle: (!isSettlement && !isTransfer)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(subtitle),
                            const SizedBox(height: 2),
                            Text(
                              'Your share: ${cfg.homeCurrency} ${myShare.toStringAsFixed(2)}',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        )
                      : Text(subtitle),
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
                  onTap: () => showExpenseDetailSheet(context, ref, e),
                ),
              );
            }),
        ],
      ),
    );
  }
}

Future<void> showExpenseDetailSheet(
  BuildContext context,
  WidgetRef ref,
  Expense expense,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (ctx, sheetRef, _) {
        final snap = sheetRef.watch(duoHubProvider).snapshot;
        final cfg = snap?.config ?? AppConfig.defaults;
        final cs = Theme.of(ctx).colorScheme;
        final matches = snap?.expenses.where((x) => x.id == expense.id);
        final current = (matches != null && matches.isNotEmpty) ? matches.first : expense;
        final isSettlement = current.splitType == 'settlement';
        final isTransfer = current.splitType == 'transfer';
        final payerName = cfg.partnerName(current.paidBy);
        final hasForeign = current.origCurrency != cfg.homeCurrency;

        return SafeArea(
          child: Padding(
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
                      Expanded(
                        child: Text(
                          current.title,
                          style: Theme.of(ctx)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete expense',
                        icon: Icon(Icons.delete_outline, color: cs.error),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await sheetRef
                              .read(duoHubProvider.notifier)
                              .deleteExpense(current.id);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${cfg.homeCurrency} ${current.amountChf.toStringAsFixed(2)}',
                    style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.primary,
                        ),
                  ),
                  if (hasForeign)
                    Text(
                      '${current.origCurrency} ${current.origAmount.toStringAsFixed(2)} @ ${current.fxRate.toStringAsFixed(4)}',
                      style: Theme.of(ctx)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        avatar: const Icon(Icons.calendar_today, size: 16),
                        label: Text(current.date),
                      ),
                      Chip(
                        avatar: const Icon(Icons.person_outline, size: 16),
                        label: Text('Paid by $payerName'),
                      ),
                      Chip(
                        avatar: Icon(
                          isSettlement
                              ? Icons.handshake_outlined
                              : isTransfer
                                  ? Icons.swap_horiz
                                  : Icons.call_split_outlined,
                          size: 16,
                        ),
                        label: Text(
                          isSettlement
                              ? 'Settlement'
                              : isTransfer
                                  ? 'Transfer'
                                  : current.splitType,
                        ),
                      ),
                      Chip(
                        avatar: const Icon(Icons.label_outline, size: 16),
                        label: Text(current.category),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${cfg.partnerAName}: ${cfg.homeCurrency} ${current.p1ShareChf.toStringAsFixed(2)}',
                              style: Theme.of(ctx).textTheme.bodyMedium,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${cfg.partnerBName}: ${cfg.homeCurrency} ${current.p2ShareChf.toStringAsFixed(2)}',
                              textAlign: TextAlign.end,
                              style: Theme.of(ctx).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (current.notes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Notes',
                      style: Theme.of(ctx)
                          .textTheme
                          .labelMedium
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(current.notes, style: Theme.of(ctx).textTheme.bodyLarge),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      showExpenseEditorSheet(context, ref, existing: current);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Expense'),
                  ),
                  HistorySection(
                    entityType: 'expense',
                    entityId: current.id,
                    fallbackCreatedAt: current.createdAt,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

Future<void> showSettleUpDialog(BuildContext context, WidgetRef ref) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final net = snap.balance.netP1Chf;
  if (net.abs() < 0.01) {
    await showTransferSheet(context, ref);
    return;
  }
  // If net > 0, p2 owes p1 -> p2 gives to p1. If net < 0, p1 owes p2 -> p1 gives to p2.
  final debtor = net > 0 ? 'p2' : 'p1';
  await showTransferSheet(
    context,
    ref,
    initialSender: debtor,
    initialAmount: net.abs(),
    isSettleUp: true,
  );
}

/// Intuitive shortcut to record "I gave you X" or "Settle Up" in any currency
/// and either direction without inflating Total Shared Spend.
Future<void> showTransferSheet(
  BuildContext context,
  WidgetRef ref, {
  String? initialSender,
  double? initialAmount,
  bool isSettleUp = false,
}) async {
  final snap = ref.read(duoHubProvider).snapshot;
  if (snap == null) return;
  final cfg = snap.config;

  var sender = initialSender ?? snap.me;
  var currency = cfg.homeCurrency;
  var date = DateFormat('yyyy-MM-dd').format(DateTime.now());
  final amountCtrl = TextEditingController(
    text: initialAmount != null ? initialAmount.toStringAsFixed(2) : '',
  );
  final fxCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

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
        final receiver = sender == 'p1' ? 'p2' : 'p1';
        final senderName = cfg.partnerName(sender);
        final receiverName = cfg.partnerName(receiver);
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
                Text(
                  isSettleUp ? 'Settle Up' : 'Give / Transfer Money',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Adjusts your balance directly in any currency without counting toward shared spending.',
                  style: Theme.of(ctx)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'p1',
                      label: Text('${cfg.partnerAName} → ${cfg.partnerBName}'),
                    ),
                    ButtonSegment(
                      value: 'p2',
                      label: Text('${cfg.partnerBName} → ${cfg.partnerAName}'),
                    ),
                  ],
                  selected: {sender},
                  onSelectionChanged: (s) => setModalState(() => sender = s.first),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: amountCtrl,
                        autofocus: initialAmount == null,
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
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: noteCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Note (optional)',
                          hintText: 'e.g. TWINT, Cash, Euros for trip',
                          border: OutlineInputBorder(),
                        ),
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
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () async {
                    final amt = double.tryParse(amountCtrl.text.replaceAll(',', '.'));
                    if (amt == null || amt <= 0) return;
                    final manualFx = currency == cfg.homeCurrency
                        ? null
                        : double.tryParse(fxCtrl.text.replaceAll(',', '.'));
                    final label = isSettleUp ? 'Settlement' : 'Transfer';
                    final splitKind = isSettleUp ? 'settlement' : 'transfer';
                    Navigator.pop(ctx);
                    await ref.read(duoHubProvider.notifier).saveExpense(
                          date: date,
                          title: '$label: $senderName → $receiverName',
                          origAmount: amt,
                          origCurrency: currency,
                          manualFxRate: manualFx,
                          paidBy: sender,
                          splitType: splitKind,
                          category: label,
                          notes: noteCtrl.text.trim(),
                        );
                  },
                  icon: const Icon(Icons.check),
                  label: Text('Record $senderName → $receiverName'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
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
  final p1PctCtrl = TextEditingController(text: initialP1PercentText(existing));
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
        final parsedPct = double.tryParse(p1PctCtrl.text.replaceAll(',', '.'));
        final validPct =
            parsedPct != null && parsedPct >= 0 && parsedPct <= 100 ? parsedPct : null;
        final p1PctPreview = validPct != null ? (previewChf * validPct) / 100.0 : null;
        final p2PctPreview = p1PctPreview != null ? previewChf - p1PctPreview : null;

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
                      helperText: p1PctPreview != null && p2PctPreview != null
                          ? '${cfg.partnerAName}: ${cfg.homeCurrency} ${p1PctPreview.toStringAsFixed(2)} · ${cfg.partnerBName}: ${cfg.homeCurrency} ${p2PctPreview.toStringAsFixed(2)}'
                          : 'Enter a percentage between 0 and 100',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setModalState(() {}),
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
                    if (splitType == 'percent' && (p1Pct == null || p1Pct < 0 || p1Pct > 100)) {
                      return;
                    }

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
