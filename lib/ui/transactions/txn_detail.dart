import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../split/expense_detail.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';
import 'txn_form.dart';
import 'txn_tile.dart';

/// Opens a transaction: a page on phones, a dialog where there is room.
Future<void> openTxn(BuildContext context, Txn txn) {
  final page = TxnDetail(txnId: txn.id);
  return usesDialogs(context) ? openModal<void>(context, page, maxHeight: 640) : openPage<void>(context, page);
}

class TxnDetail extends ConsumerWidget {
  const TxnDetail({super.key, required this.txnId, this.inPane = false});

  final String txnId;

  /// Shown beside a list, which has the way back.
  final bool inPane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txn = ref.watch(
      transactionsProvider.select((list) {
        for (final t in list) {
          if (t.id == txnId) return t;
        }
        return null;
      }),
    );
    if (txn == null) return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());

    final look = TxnLook(txn, ref.watch(categoryMapProvider), ref.watch(accountMapProvider));
    final muted = context.scheme.onSurfaceVariant;
    final recurring = ref.watch(recurringProvider).where((r) => r.id == txn.recurringId).firstOrNull;
    final bill = ref.watch(sharedExpensesProvider).where((e) => e.id == txn.sharedExpenseId).firstOrNull;
    final isMirror = txn.sharedExpenseId != null;
    final foreign = look.account != null && look.account!.currency != txn.currency;

    Future<void> delete() async {
      final ok = await confirm(context, title: 'Delete this transaction?');
      if (!ok) return;
      await ref.read(actionsProvider).deleteTxn(txn);
      toast('Transaction deleted');
      if (context.mounted && Navigator.of(context).canPop()) Navigator.pop(context);
    }

    Future<void> editNote() async {
      final note = await promptText(context, title: 'Note', initial: txn.note, hint: 'Such as lunch with Mei');
      if (note != null && note != txn.note) await ref.read(actionsProvider).saveTxn(txn.copyWith(note: note));
    }

    Widget row(IconData icon, String label, String value, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: muted),
          const SizedBox(width: 14),
          SizedBox(
            width: 92,
            child: Text(label, style: context.text.bodyMedium?.copyWith(color: muted)),
          ),
          Expanded(
            child: Text(value, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ),
          ?trailing,
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !inPane,
        title: Text(txn.type.label),
        actions: [
          if (!isMirror) ...[
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => openTxnForm(context, existing: txn),
            ),
            IconButton(
              tooltip: 'Duplicate',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () => openTxnForm(context, template: txn, type: txn.type),
            ),
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: delete),
          ],
        ],
      ),
      body: ContentWidth(
        maxWidth: 640,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Center(
              // Beside a list, the same badge is already on this page.
              child: inPane
                  ? look.badge(context, size: 72)
                  : Hero(tag: txnHero(txn.id), child: look.badge(context, size: 72)),
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(look.title, style: context.text.titleLarge, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 4),
            Center(
              child: MoneyText(
                txn.amount,
                txn.currency,
                sign: txn.type == TxType.income,
                color: look.amountColor(context),
                style: context.text.displaySmall,
              ),
            ),
            if (foreign && !look.isTransfer)
              Center(
                child: Text(
                  '${formatMoney(txn.accountAmount, look.account!.currency)} from ${look.account!.name}',
                  style: context.text.bodyMedium?.copyWith(color: muted),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (txn.pending) const Pill('Pending', icon: Icons.schedule_rounded, color: Color(0xFFF59E0B)),
                if (txn.excludeFromReports) Pill('Not in reports', icon: Icons.visibility_off_rounded, color: muted),
                if (recurring != null)
                  Pill(
                    'Repeats ${recurring.frequency.describe(recurring.interval).toLowerCase()}',
                    icon: Icons.autorenew_rounded,
                  ),
                for (final tag in txn.tags) Pill('#$tag', color: context.scheme.tertiary),
              ],
            ),
            const SizedBox(height: 20),
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Column(
                children: [
                  if (!look.isTransfer && !look.isDebtMove)
                    row(Icons.category_rounded, 'Category', look.category?.name ?? 'Uncategorized'),
                  if (look.isTransfer) ...[
                    row(Icons.logout_rounded, 'From', look.account?.name ?? 'Deleted account'),
                    row(
                      Icons.login_rounded,
                      'To',
                      '${look.toAccount?.name ?? 'Deleted account'}'
                          '${txn.toAmount != null && look.toAccount != null && look.toAccount!.currency != txn.currency ? ' · ${formatMoney(txn.toAmount!, look.toAccount!.currency)}' : ''}',
                    ),
                  ] else
                    row(Icons.account_balance_wallet_rounded, 'Account', look.account?.name ?? 'Deleted account'),
                  row(Icons.event_rounded, 'Date', '${friendlyDay(txn.date)}, ${timeOfDay(txn.date)}'),
                  if (txn.payee.isNotEmpty)
                    row(
                      txn.type == TxType.income ? Icons.person_rounded : Icons.storefront_rounded,
                      txn.type == TxType.income ? 'From' : 'Paid to',
                      txn.payee,
                    ),
                  // A shared bill has its own.
                  if (isMirror && txn.note.isNotEmpty) row(Icons.notes_rounded, 'Note', txn.note),
                  if (!isMirror)
                    InkWell(
                      onTap: editNote,
                      child: row(
                        Icons.notes_rounded,
                        'Note',
                        txn.note.isEmpty ? 'Add a note' : txn.note,
                        trailing: Icon(Icons.edit_rounded, size: 18, color: muted),
                      ),
                    ),
                ],
              ),
            ),
            if (bill != null) ...[
              const SizedBox(height: 14),
              Panel(
                onTap: () => openBill(context, bill),
                child: Row(
                  children: [
                    const IconBadge(icon: Icons.call_split_rounded, color: Color(0xFF14B8A6), size: 40),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Part of a shared bill', style: context.text.titleSmall),
                          Text(
                            'Open "${bill.isPayment ? 'Payment' : bill.description}" to change it.',
                            style: context.text.bodySmall?.copyWith(color: muted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: muted),
                  ],
                ),
              ),
            ],
            if (txn.items.isNotEmpty) ...[
              const SizedBox(height: 20),
              const SectionTitle('Items'),
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Column(
                  children: [
                    for (final item in txn.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(item.quantity == 1 ? item.name : '${_qty(item.quantity)} × ${item.name}'),
                            ),
                            if (item.amount != 0) MoneyText(item.amount, txn.currency, style: context.text.labelLarge),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (txn.attachmentIds.isNotEmpty) ...[
              const SizedBox(height: 20),
              const SectionTitle('Receipts and photos'),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [for (final id in txn.attachmentIds) AttachmentThumb(id, size: 96)],
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'Added ${shortDate(txn.createdAt)}',
              textAlign: TextAlign.center,
              style: context.text.labelSmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    ).private(PrivateScreen.entries, income: txn.type == TxType.income);
  }

  static String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString();
}
