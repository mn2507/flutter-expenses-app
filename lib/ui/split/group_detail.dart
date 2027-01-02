import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../services/backup.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../transactions/txn_form.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/files.dart';
import '../widgets/private.dart';
import 'expense_detail.dart';
import 'group_form.dart';
import 'settle_up.dart';
import 'split_widgets.dart';

/// Opens [GroupDetail] as a page.
Future<void> openGroup(BuildContext context, String groupId) => openPage<void>(context, GroupDetail(groupId: groupId));

/// A group's bills, balances and totals.
class GroupDetail extends ConsumerWidget {
  const GroupDetail({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(groupMapProvider)[groupId];
    if (group == null) return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final bills = ref.watch(groupExpensesProvider(groupId));
    final members = [for (final id in group.memberIds) ?people[id]];
    final mine = netFor(me, bills);
    final muted = context.scheme.onSurfaceVariant;

    Future<void> delete() async {
      final ok = await confirm(
        context,
        title: 'Delete "${group.name}"?',
        message: 'Its ${bills.length} bills and payments are deleted too. This cannot be undone.',
      );
      if (!ok) return;
      await ref.read(actionsProvider).deleteGroup(group);
      if (context.mounted && Navigator.of(context).canPop()) Navigator.pop(context);
    }

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(group.name),
          actions: [
            IconButton(
              tooltip: 'Group settings',
              icon: const Icon(Icons.settings_rounded),
              onPressed: () => openGroupForm(context, existing: group),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'export':
                    final file = ref.read(backupProvider).billsCsv(bills);
                    await shareBytes('${group.name}.csv', 'text/csv', file);
                  case 'archive':
                    await ref.read(actionsProvider).saveGroup(group.copyWith(archived: !group.archived), isNew: false);
                  case 'delete':
                    await delete();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'export', child: Text('Export as spreadsheet')),
                PopupMenuItem(value: 'archive', child: Text(group.archived ? 'Unarchive group' : 'Archive group')),
                const PopupMenuItem(value: 'delete', child: Text('Delete group')),
              ],
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'group-add-$groupId',
          onPressed: () => openTxnForm(
            context,
            sharing: (
              groupId: groupId,
              friendIds: {
                for (final id in group.memberIds)
                  if (id != me) id,
              },
            ),
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add expense'),
        ),
        body: ContentWidth(
          child: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconBadge(icon: iconFor(group.type.icon), color: Color(group.color), size: 56),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (mine.isEmpty)
                                    Text(
                                      bills.isEmpty ? 'No bills yet' : 'You are settled up',
                                      style: context.text.titleLarge,
                                    )
                                  else
                                    for (final e in mine.entries) ...[
                                      Text(
                                        e.value > 0 ? 'You are owed' : 'You owe',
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
                                  const SizedBox(height: 4),
                                  Text(
                                    '${group.type.label} · ${members.length} members',
                                    style: context.text.bodySmall?.copyWith(color: muted),
                                  ),
                                ],
                              ),
                            ),
                            AvatarStack(members, size: 30),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => openSettleUp(context, ref, groupId: groupId),
                            icon: const Icon(Icons.handshake_rounded),
                            label: const Text('Settle up'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SliverToBoxAdapter(
                child: TabBar(
                  tabs: [
                    Tab(text: 'Bills'),
                    Tab(text: 'Balances'),
                    Tab(text: 'Totals'),
                  ],
                ),
              ),
            ],
            body: TabBarView(
              children: [
                bills.isEmpty
                    ? const EmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: 'No bills yet',
                        message: 'Add the first bill and choose how to split it.',
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(8, 0, 8, bottomInset(context)),
                        children: [BillList(bills: bills, onOpen: (b) => openBill(context, b))],
                      ),
                _Balances(group: group, bills: bills),
                _Totals(group: group, bills: bills),
              ],
            ),
          ),
        ),
      ),
    ).private(PrivateScreen.friends);
  }
}

class _Balances extends ConsumerWidget {
  const _Balances({required this.group, required this.bills});

  final Group group;
  final List<SharedExpense> bills;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final debts = groupDebts(bills, simplify: group.simplifyDebts);
    final nets = netByCurrency(bills);
    final muted = context.scheme.onSurfaceVariant;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset(context)),
      children: [
        SectionTitle(group.simplifyDebts ? 'Payments to settle (simplified)' : 'Who owes whom'),
        if (debts.isEmpty)
          Panel(
            child: Row(
              children: [
                Icon(Icons.verified_rounded, color: context.colors.income),
                const SizedBox(width: 12),
                const Expanded(child: Text('Everyone is settled up.')),
              ],
            ),
          )
        else
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final d in debts)
                  ListTile(
                    leading: PersonAvatar(people[d.from]),
                    title: Text(
                      '${shortName(people, d.from)} ${d.from == me ? 'owe' : 'owes'} ${shortName(people, d.to)}',
                    ),
                    subtitle: MoneyText(
                      d.amount,
                      d.currency,
                      style: context.text.titleSmall,
                      color: d.to == me
                          ? context.colors.income
                          : d.from == me
                          ? context.colors.expense
                          : null,
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => openPayment(context, d, groupId: group.id),
                      child: const Text('Settle'),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 24),
        const SectionTitle('Each member'),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final id in group.memberIds)
                ListTile(
                  leading: PersonAvatar(people[id]),
                  title: Text(people[id]?.isMe == true ? 'You' : (people[id]?.name ?? 'Someone')),
                  trailing: () {
                    final lines = {
                      for (final e in nets.entries)
                        if ((e.value[id] ?? 0) != 0) e.key: e.value[id]!,
                    };
                    if (lines.isEmpty) {
                      return Text('settled up', style: context.text.labelMedium?.copyWith(color: muted));
                    }
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final e in lines.entries)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                e.value > 0 ? 'gets back ' : 'owes ',
                                style: context.text.labelSmall?.copyWith(color: muted),
                              ),
                              MoneyText(
                                e.value.abs(),
                                e.key,
                                style: context.text.labelLarge,
                                color: e.value > 0 ? context.colors.income : context.colors.expense,
                              ),
                            ],
                          ),
                      ],
                    );
                  }(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Totals extends ConsumerWidget {
  const _Totals({required this.group, required this.bills});

  final Group group;
  final List<SharedExpense> bills;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(personMapProvider);
    final categories = ref.watch(categoryMapProvider);
    final fx = ref.watch(fxProvider);
    final me = ref.watch(meProvider).id;
    final totals = groupTotals(bills, me, fx);
    final muted = context.scheme.onSurfaceVariant;

    // Spending by category and by payer, in the base currency.
    final byCategory = <String?, int>{};
    final paidBy = <String, int>{};
    for (final b in bills) {
      if (b.isPayment) continue;
      byCategory.update(
        b.categoryId,
        (v) => v + fx.toBase(b.amount, b.currency),
        ifAbsent: () => fx.toBase(b.amount, b.currency),
      );
      for (final s in b.payers) {
        paidBy.update(
          s.personId,
          (v) => v + fx.toBase(s.paid, b.currency),
          ifAbsent: () => fx.toBase(s.paid, b.currency),
        );
      }
    }
    final cats = byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final payers = paidBy.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    Widget stat(String label, int value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.labelMedium?.copyWith(color: muted)),
          const SizedBox(height: 2),
          MoneyText(value, fx.base, style: context.text.titleMedium, compact: true),
        ],
      ),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset(context)),
      children: [
        Panel(
          child: Row(
            children: [
              stat('Group spent', totals.spent),
              stat('You paid', totals.myPaid),
              stat('Your share', totals.myShare),
            ],
          ),
        ),
        if (cats.isNotEmpty) ...[
          const SizedBox(height: 24),
          const SectionTitle('By category'),
          Panel(
            child: Column(
              children: [
                for (final e in cats)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        CategoryBadge(categories[e.key], size: 34),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(categories[e.key]?.name ?? 'Uncategorized')),
                                  MoneyText(e.value, fx.base, style: context.text.labelLarge),
                                ],
                              ),
                              const SizedBox(height: 6),
                              MeterBar(
                                value: totals.spent == 0 ? 0 : e.value / totals.spent,
                                color: Color(categories[e.key]?.color ?? 0xFF64748B),
                                height: 6,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (payers.isNotEmpty) ...[
          const SizedBox(height: 24),
          const SectionTitle('Who paid'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final e in payers)
                  ListTile(
                    leading: PersonAvatar(people[e.key], size: 36),
                    title: Text(shortName(people, e.key)),
                    trailing: MoneyText(e.value, fx.base, style: context.text.labelLarge),
                  ),
              ],
            ),
          ),
        ],
        if (group.note.isNotEmpty) ...[
          const SizedBox(height: 24),
          const SectionTitle('Notes'),
          Panel(child: Text(group.note)),
        ],
      ],
    );
  }
}
