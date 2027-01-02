import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../transactions/txn_form.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';
import 'expense_detail.dart';
import 'person_form.dart';
import 'settle_up.dart';
import 'split_widgets.dart';

/// Everything between me and one friend.
class FriendDetail extends ConsumerWidget {
  const FriendDetail({super.key, required this.personId});

  final String personId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = ref.watch(personMapProvider)[personId];
    if (person == null) return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    final me = ref.watch(meProvider).id;
    final groups = ref.watch(groupMapProvider);
    final lines = ref.watch(friendBalancesProvider)[personId] ?? const <BalanceLine>[];
    final totals = sumByCurrency(lines);
    final bills = [
      for (final e in ref.watch(sortedSharedProvider))
        if (e.involves(personId) && e.involves(me)) e,
    ];
    final muted = context.scheme.onSurfaceVariant;
    final theyOwe = totals.values.any((v) => v > 0);

    void remind() {
      final owed = [
        for (final e in totals.entries)
          if (e.value > 0) formatMoney(e.value, e.key),
      ].join(' and ');
      SharePlus.instance.share(
        ShareParams(
          text: 'Hi ${person.firstName}, a friendly reminder that you owe me $owed for our shared bills. Thanks!',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(person.name),
        actions: [
          IconButton(
            tooltip: 'Edit friend',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () => openPersonForm(context, existing: person),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'friend-add-$personId',
        onPressed: () => openTxnForm(context, sharing: (groupId: null, friendIds: {personId})),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add expense'),
      ),
      body: ContentWidth(
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset(context)),
          children: [
            Panel(
              child: Column(
                children: [
                  Row(
                    children: [
                      PersonAvatar(person, size: 60),
                      const SizedBox(width: 16),
                      Expanded(
                        child: totals.isEmpty
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('All settled up', style: context.text.titleLarge),
                                  Text(
                                    'You and ${person.firstName} are even.',
                                    style: context.text.bodyMedium?.copyWith(color: muted),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final e in totals.entries) ...[
                                    Text(
                                      e.value > 0 ? '${person.firstName} owes you' : 'You owe ${person.firstName}',
                                      style: context.text.labelMedium?.copyWith(color: muted),
                                    ),
                                    MoneyText(
                                      e.value.abs(),
                                      e.key,
                                      style: context.text.headlineSmall,
                                      color: e.value > 0 ? context.colors.income : context.colors.expense,
                                      animate: true,
                                    ),
                                  ],
                                ],
                              ),
                      ),
                    ],
                  ),
                  if (lines.length > 1 || (lines.length == 1 && lines.single.groupId != null)) ...[
                    const Divider(height: 28),
                    for (final l in lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(
                              l.groupId == null ? Icons.person_rounded : Icons.groups_rounded,
                              size: 18,
                              color: muted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(groups[l.groupId]?.name ?? 'Outside groups', style: context.text.bodyMedium),
                            ),
                            MoneyText(l.amount, l.currency, style: context.text.labelLarge, sign: true, colorize: true),
                          ],
                        ),
                      ),
                  ],
                  if (totals.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => openSettleUp(context, ref, friendId: personId),
                            icon: const Icon(Icons.handshake_rounded),
                            label: const Text('Settle up'),
                          ),
                        ),
                        if (theyOwe) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: remind,
                              icon: const Icon(Icons.notifications_active_rounded),
                              label: const Text('Remind'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (bills.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: EmptyState(
                  icon: Icons.receipt_long_rounded,
                  title: 'No bills yet',
                  message: 'Add a bill you shared with ${person.firstName}.',
                ),
              )
            else
              BillList(bills: bills, showGroup: true, onOpen: (b) => openBill(context, b)),
          ],
        ),
      ),
    ).private(PrivateScreen.friends);
  }
}

/// Opens [FriendDetail] as a page.
Future<void> openFriend(BuildContext context, String personId) =>
    openPage<void>(context, FriendDetail(personId: personId));
