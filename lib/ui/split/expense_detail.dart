import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';
import 'shared_expense_form.dart';
import 'split_widgets.dart';

Future<void> openBill(BuildContext context, SharedExpense bill) =>
    openModal<void>(context, BillDetail(billId: bill.id), maxWidth: 600);

/// One shared bill or payment: who paid, who owes what, photos and comments.
class BillDetail extends ConsumerStatefulWidget {
  const BillDetail({super.key, required this.billId});

  final String billId;

  @override
  ConsumerState<BillDetail> createState() => _BillDetailState();
}

class _BillDetailState extends ConsumerState<BillDetail> {
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _delete(SharedExpense bill) async {
    final ok = await confirm(
      context,
      title: bill.isPayment ? 'Delete this payment?' : 'Delete "${bill.description}"?',
      message: 'Balances are recalculated for everyone on it.',
    );
    if (!ok) return;
    await ref.read(actionsProvider).deleteSharedExpense(bill);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _sendComment(SharedExpense bill) async {
    final text = _comment.text.trim();
    if (text.isEmpty) return;
    _comment.clear();
    await ref.read(actionsProvider).addComment(bill, text);
  }

  @override
  Widget build(BuildContext context) {
    final bill = ref.watch(
      sharedExpensesProvider.select((list) {
        for (final e in list) {
          if (e.id == widget.billId) return e;
        }
        return null;
      }),
    );
    if (bill == null) {
      return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    }
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final group = ref.watch(groupMapProvider)[bill.groupId];
    final category = ref.watch(categoryMapProvider)[bill.categoryId];
    final account = ref.watch(accountMapProvider)[bill.myAccountId];
    final muted = context.scheme.onSurfaceVariant;
    final debts = expenseDebts(bill);

    String money(int v) => formatMoney(v, bill.currency);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        title: Text(bill.isPayment ? 'Payment' : 'Bill'),
        actions: [
          if (!bill.isPayment)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => openSharedExpenseForm(context, existing: bill),
            ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () => _delete(bill),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Row(
              children: [
                bill.isPayment
                    ? IconBadge(icon: Icons.payments_rounded, color: context.colors.income, size: 60)
                    : CategoryBadge(category, size: 60),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bill.isPayment ? 'Payment' : bill.description,
                        style: context.text.titleLarge,
                      ),
                      MoneyText(bill.amount, bill.currency, style: context.text.headlineMedium),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Pill(friendlyDay(bill.date), icon: Icons.event_rounded, color: muted),
                if (group != null) Pill(group.name, icon: Icons.groups_rounded, color: Color(group.color)),
                if (!bill.isPayment) Pill(bill.method.label, icon: Icons.call_split_rounded, color: muted),
                if (account != null)
                  Pill('In ${account.name}', icon: Icons.account_balance_wallet_rounded, color: muted),
              ],
            ),
            if (bill.note.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(bill.note, style: context.text.bodyMedium?.copyWith(color: muted)),
            ],
            const SizedBox(height: 20),

            if (bill.isPayment)
              Panel(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final (i, s) in [
                      ...bill.shares.where((s) => s.paid > 0),
                      ...bill.shares.where((s) => s.owed > 0),
                    ].indexed) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Icon(Icons.arrow_forward_rounded, color: context.colors.income),
                        ),
                      Column(
                        children: [
                          PersonAvatar(people[s.personId], size: 52),
                          const SizedBox(height: 6),
                          Text(shortName(people, s.personId), style: context.text.labelLarge),
                        ],
                      ),
                    ],
                  ],
                ),
              )
            else ...[
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    for (final s in bill.shares)
                      ListTile(
                        leading: PersonAvatar(people[s.personId]),
                        title: Text(people[s.personId]?.isMe == true ? 'You' : (people[s.personId]?.name ?? 'Someone')),
                        subtitle: Text(
                          [
                            if (s.paid > 0) 'paid ${money(s.paid)}',
                            'share ${money(s.owed)}',
                          ].join(' · '),
                        ),
                        trailing: s.net == 0
                            ? Text('even', style: context.text.labelMedium?.copyWith(color: muted))
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    s.net > 0 ? 'gets back' : 'owes',
                                    style: context.text.labelSmall?.copyWith(
                                      color: s.net > 0 ? context.colors.income : context.colors.expense,
                                    ),
                                  ),
                                  MoneyText(
                                    s.net.abs(),
                                    bill.currency,
                                    style: context.text.titleSmall,
                                    color: s.net > 0 ? context.colors.income : context.colors.expense,
                                  ),
                                ],
                              ),
                      ),
                  ],
                ),
              ),
              if (debts.isNotEmpty) ...[
                const SizedBox(height: 20),
                const SectionTitle('Who pays whom'),
                for (final d in debts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        PersonAvatar(people[d.from], size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${shortName(people, d.from)} ${d.from == me ? 'owe' : 'owes'} ${shortName(people, d.to)}',
                          ),
                        ),
                        MoneyText(d.amount, d.currency, style: context.text.labelLarge),
                      ],
                    ),
                  ),
              ],
              if (bill.items.isNotEmpty) ...[
                const SizedBox(height: 20),
                const SectionTitle('Items'),
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Column(
                    children: [
                      for (final item in bill.items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.name, style: context.text.bodyMedium),
                                    Text(
                                      item.personIds.map((id) => shortName(people, id)).join(', '),
                                      style: context.text.bodySmall?.copyWith(color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              MoneyText(item.amount, bill.currency, style: context.text.labelLarge),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],

            if (bill.attachmentIds.isNotEmpty) ...[
              const SizedBox(height: 20),
              const SectionTitle('Photos'),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [for (final id in bill.attachmentIds) AttachmentThumb(id, size: 88)],
              ),
            ],

            const SizedBox(height: 20),
            const SectionTitle('Comments'),
            for (final c in bill.comments)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PersonAvatar(people[c.personId], size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: context.scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.text),
                            const SizedBox(height: 2),
                            Text(
                              '${shortDate(c.at)}, ${timeOfDay(c.at)}',
                              style: context.text.labelSmall?.copyWith(color: muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: _comment,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Add a comment',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.send_rounded),
                  onPressed: () => _sendComment(bill),
                ),
              ),
              onSubmitted: (_) => _sendComment(bill),
            ),
            const SizedBox(height: 16),
            Text(
              'Added ${shortDate(bill.createdAt)}'
              '${bill.updatedAt == null ? '' : ' · edited ${shortDate(bill.updatedAt!)}'}',
              style: context.text.labelSmall?.copyWith(color: muted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
