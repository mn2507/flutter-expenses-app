import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/details.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Icon, color and wording for a transaction, shared by list rows and the
/// detail page.
class TxnLook {
  TxnLook(this.txn, Map<String, Category> categories, Map<String, Account> accounts)
    : category = categories[txn.categoryId],
      account = accounts[txn.accountId],
      toAccount = accounts[txn.toAccountId];

  final Txn txn;
  final Category? category;
  final Account? account;
  final Account? toAccount;

  bool get isTransfer => txn.type == TxType.transfer;

  /// Money that moved because of a shared bill but is not spending or income.
  bool get isDebtMove => txn.excludeFromReports && txn.sharedExpenseId != null;

  String get title {
    if (isTransfer) return txn.payee.isNotEmpty ? txn.payee : 'Transfer';
    return txn.title(category?.name ?? (txn.type == TxType.income ? 'Income' : 'Expense'));
  }

  String get subtitle {
    if (isTransfer) return '${account?.name ?? '?'} → ${toAccount?.name ?? '?'}';
    final parts = <String>[
      if (isDebtMove) txn.note else if (category != null && title != category!.name) category!.name,
      ?account?.name,
      if (txn.items.isNotEmpty && (txn.payee.isNotEmpty || txn.note.isNotEmpty)) itemLine(txn.items),
    ];
    return parts.join(' · ');
  }

  Widget badge(BuildContext context, {double size = 44}) {
    if (isTransfer) {
      return IconBadge(icon: Icons.swap_horiz_rounded, color: context.colors.transfer, size: size);
    }
    if (isDebtMove) {
      return IconBadge(icon: Icons.handshake_rounded, color: const Color(0xFF14B8A6), size: size);
    }
    return CategoryBadge(category, size: size);
  }

  Color? amountColor(BuildContext context) => switch (txn.type) {
    TxType.income => context.colors.income,
    TxType.expense => null,
    TxType.transfer => context.colors.transfer,
  };
}

/// The badge that moves from a row to the page about it.
Object txnHero(String id) => ('txn', id);

class TxnTile extends ConsumerWidget {
  const TxnTile(
    this.txn, {
    super.key,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.checked = false,
    this.showDate = false,
  });

  final Txn txn;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Highlighted, for example because its details are open beside the list.
  final bool selected;

  /// Ticked as part of a multi-select.
  final bool checked;
  final bool showDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = TxnLook(txn, ref.watch(categoryMapProvider), ref.watch(accountMapProvider));
    final muted = context.scheme.onSurfaceVariant;
    final sub = [if (look.subtitle.isNotEmpty) look.subtitle, if (showDate) shortDate(txn.date)].join(' · ');

    return Material(
      color: selected || checked ? context.scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                child: checked
                    ? Container(
                        key: const ValueKey('check'),
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: context.scheme.primary,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(Icons.check_rounded, color: context.scheme.onPrimary),
                      )
                    : Hero(key: const ValueKey('badge'), tag: txnHero(txn.id), child: look.badge(context)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            look.title,
                            style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (txn.attachmentIds.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.receipt_long_rounded, size: 14, color: muted),
                        ],
                        if (txn.recurringId != null) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.autorenew_rounded, size: 14, color: muted),
                        ],
                        if (txn.pending) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.schedule_rounded, size: 14, color: muted),
                        ],
                      ],
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        style: context.text.bodySmall?.copyWith(color: muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    txn.amount,
                    txn.currency,
                    sign: txn.type == TxType.income,
                    income: txn.type == TxType.income,
                    color: look.amountColor(context),
                    style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (look.account != null && look.account!.currency != txn.currency && !look.isTransfer)
                    MoneyText(
                      txn.accountAmount,
                      look.account!.currency,
                      income: txn.type == TxType.income,
                      style: context.text.bodySmall?.copyWith(color: muted),
                    ),
                  if (look.isDebtMove) Text('Not in reports', style: context.text.labelSmall?.copyWith(color: muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
