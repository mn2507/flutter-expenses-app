import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "You" for me, otherwise the person's first name.
String shortName(Map<String, Person> people, String id) {
  final p = people[id];
  return p == null ? 'Someone' : (p.isMe ? 'You' : p.firstName);
}

/// Lines such as "owes you $12.50" for a set of per-currency balances, where
/// positive means the other side owes me.
class BalanceLines extends StatelessWidget {
  const BalanceLines(this.balances, {super.key, this.align = CrossAxisAlignment.end, this.style});

  final Map<String, int> balances;
  final CrossAxisAlignment align;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? context.text.labelLarge;
    if (balances.isEmpty) {
      return Text('settled up', style: base?.copyWith(color: context.scheme.onSurfaceVariant));
    }
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in balances.entries)
          Column(
            crossAxisAlignment: align,
            children: [
              Text(
                e.value > 0 ? 'owes you' : 'you owe',
                style: context.text.labelSmall?.copyWith(
                  color: e.value > 0 ? context.colors.income : context.colors.expense,
                ),
              ),
              MoneyText(
                e.value.abs(),
                e.key,
                style: base?.copyWith(fontWeight: FontWeight.w700),
                color: e.value > 0 ? context.colors.income : context.colors.expense,
              ),
            ],
          ),
      ],
    );
  }
}

/// One shared bill or payment in a list.
class BillTile extends ConsumerWidget {
  const BillTile(this.bill, {super.key, this.onTap, this.showGroup = false});

  final SharedExpense bill;
  final VoidCallback? onTap;
  final bool showGroup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final muted = context.scheme.onSurfaceVariant;
    final mine = bill.shareOf(me);
    final group = showGroup ? ref.watch(groupMapProvider)[bill.groupId] : null;

    final dateBlock = SizedBox(
      width: 36,
      child: Column(
        children: [
          Text(
            DateFormat.MMM().format(bill.date).toUpperCase(),
            style: context.text.labelSmall?.copyWith(color: muted, fontSize: 10),
          ),
          Text('${bill.date.day}', style: context.text.titleMedium),
        ],
      ),
    );

    if (bill.isPayment) {
      final from = bill.shares.where((s) => s.paid > 0).map((s) => shortName(people, s.personId)).join(', ');
      final to = bill.shares.where((s) => s.owed > 0).map((s) => shortName(people, s.personId)).join(', ');
      return InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              dateBlock,
              const SizedBox(width: 10),
              IconBadge(icon: Icons.payments_rounded, color: context.colors.income, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$from paid $to ${ref.watch(settingsProvider.select((s) => s.hideAmounts)) ? hiddenAmount : formatMoney(bill.amount, bill.currency)}',
                  style: context.text.bodyMedium?.copyWith(color: muted),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final payers = bill.payers;
    final paidBy = payers.length == 1
        ? '${shortName(people, payers.single.personId)} paid'
        : '${payers.length} people paid';
    final net = mine?.net ?? 0;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          children: [
            dateBlock,
            const SizedBox(width: 10),
            CategoryBadge(ref.watch(categoryMapProvider)[bill.categoryId], size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bill.description,
                    style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          [paidBy, if (group != null) group.name].join(' · '),
                          style: context.text.bodySmall?.copyWith(color: muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      MoneyText(
                        bill.amount,
                        bill.currency,
                        style: context.text.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (mine == null)
              Text('not involved', style: context.text.labelSmall?.copyWith(color: muted))
            else if (net == 0)
              Text('no balance', style: context.text.labelSmall?.copyWith(color: muted))
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    net > 0 ? 'you lent' : 'you borrowed',
                    style: context.text.labelSmall?.copyWith(
                      color: net > 0 ? context.colors.income : context.colors.expense,
                    ),
                  ),
                  MoneyText(
                    net.abs(),
                    bill.currency,
                    style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                    color: net > 0 ? context.colors.income : context.colors.expense,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Bills grouped under month headings.
class BillList extends StatelessWidget {
  const BillList({super.key, required this.bills, required this.onOpen, this.showGroup = false});

  final List<SharedExpense> bills;
  final ValueChanged<SharedExpense> onOpen;
  final bool showGroup;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    String? month;
    for (final (i, b) in bills.indexed) {
      final label = DateFormat.yMMMM().format(b.date);
      if (label != month) {
        month = label;
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
            child: Text(
              label,
              style: context.text.labelLarge?.copyWith(color: context.scheme.onSurfaceVariant),
            ),
          ),
        );
      }
      children.add(BillTile(b, showGroup: showGroup, onTap: () => onOpen(b)).entrance(i));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}
