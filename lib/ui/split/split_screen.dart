import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import 'expense_detail.dart';
import 'friend_detail.dart';
import 'group_detail.dart';
import 'group_form.dart';
import 'person_form.dart';
import 'split_widgets.dart';

/// The Split tab: friends, groups and recent activity.
class SplitScreen extends ConsumerStatefulWidget {
  const SplitScreen({super.key});

  @override
  ConsumerState<SplitScreen> createState() => _SplitScreenState();
}

class _SplitScreenState extends ConsumerState<SplitScreen> {
  // What the detail pane shows on wide screens.
  String? _friendId;
  String? _groupId;

  void _openFriend(String id) {
    if (hasTwoPanes(context)) {
      setState(() {
        _friendId = id;
        _groupId = null;
      });
    } else {
      openFriend(context, id);
    }
  }

  void _openGroup(String id) {
    if (hasTwoPanes(context)) {
      setState(() {
        _groupId = id;
        _friendId = null;
      });
    } else {
      openGroup(context, id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final twoPanes = hasTwoPanes(context);
    final list = _SplitLists(
      onFriend: _openFriend,
      onGroup: _openGroup,
      selectedFriend: twoPanes ? _friendId : null,
      selectedGroup: twoPanes ? _groupId : null,
    );
    if (!twoPanes) return list;

    final people = ref.watch(personMapProvider);
    final groups = ref.watch(groupMapProvider);
    final Widget detail;
    if (_friendId != null && people.containsKey(_friendId)) {
      detail = FriendDetail(key: ValueKey(_friendId), personId: _friendId!);
    } else if (_groupId != null && groups.containsKey(_groupId)) {
      detail = GroupDetail(key: ValueKey(_groupId), groupId: _groupId!);
    } else {
      detail = const Scaffold(
        body: EmptyState(
          icon: Icons.call_split_rounded,
          title: 'Choose a friend or group',
          message: 'Their bills and balances show here.',
        ),
      );
    }
    return TwoPane(
      list: list,
      detail: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: detail),
    );
  }
}

class _SplitLists extends ConsumerWidget {
  const _SplitLists({
    required this.onFriend,
    required this.onGroup,
    this.selectedFriend,
    this.selectedGroup,
  });

  final ValueChanged<String> onFriend;
  final ValueChanged<String> onGroup;
  final String? selectedFriend;
  final String? selectedGroup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balances = ref.watch(friendBalancesProvider);
    final overall = overallBalance(balances);
    final muted = context.scheme.onSurfaceVariant;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Split'),
          actions: [
            IconButton(
              tooltip: 'Search bills',
              icon: const Icon(Icons.search_rounded),
              onPressed: () => openPage<void>(context, const _BillSearchPage()),
            ),
            IconButton(
              tooltip: 'Add friend',
              icon: const Icon(Icons.person_add_alt_1_rounded),
              onPressed: () => openPersonForm(context),
            ),
            IconButton(
              tooltip: 'New group',
              icon: const Icon(Icons.group_add_rounded),
              onPressed: () async {
                final g = await openGroupForm(context);
                if (g != null) onGroup(g.id);
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Panel(
                child: Row(
                  children: [
                    IconBadge(icon: Icons.balance_rounded, color: context.scheme.primary, size: 48),
                    const SizedBox(width: 14),
                    Expanded(
                      child: overall.isEmpty
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('All settled up', style: context.text.titleMedium),
                                Text(
                                  'Nobody owes anything right now.',
                                  style: context.text.bodySmall?.copyWith(color: muted),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Overall', style: context.text.labelMedium?.copyWith(color: muted)),
                                for (final e in overall.entries)
                                  Row(
                                    children: [
                                      Text(
                                        e.value > 0 ? 'you are owed ' : 'you owe ',
                                        style: context.text.bodyMedium,
                                      ),
                                      Flexible(
                                        child: MoneyText(
                                          e.value.abs(),
                                          e.key,
                                          style: context.text.titleMedium,
                                          color: e.value > 0 ? context.colors.income : context.colors.expense,
                                          animate: true,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const TabBar(tabs: [Tab(text: 'Friends'), Tab(text: 'Groups'), Tab(text: 'Activity')]),
            Expanded(
              child: TabBarView(
                children: [
                  _FriendsTab(onOpen: onFriend, selected: selectedFriend),
                  _GroupsTab(onOpen: onGroup, selected: selectedGroup),
                  const _ActivityTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FriendsTab extends ConsumerWidget {
  const _FriendsTab({required this.onOpen, this.selected});

  final ValueChanged<String> onOpen;
  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balances = ref.watch(friendBalancesProvider);
    final friends = [...ref.watch(friendsProvider)];
    if (friends.isEmpty) {
      return EmptyState(
        icon: Icons.people_alt_rounded,
        title: 'Add your friends',
        message: 'Add the people you share costs with, then split any bill in a few taps.',
        actionLabel: 'Add friend',
        onAction: () => openPersonForm(context),
      );
    }
    // People with open balances first.
    int rank(Person p) => (balances[p.id]?.isNotEmpty ?? false) ? 0 : 1;
    friends.sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(8, 8, 8, bottomInset(context)),
      itemCount: friends.length,
      itemBuilder: (context, i) {
        final p = friends[i];
        return ListTile(
          selected: p.id == selected,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          selectedTileColor: context.scheme.secondaryContainer.withValues(alpha: 0.5),
          leading: PersonAvatar(p, size: 44),
          title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          trailing: BalanceLines(sumByCurrency(balances[p.id] ?? const [])),
          onTap: () => onOpen(p.id),
        ).entrance(i);
      },
    );
  }
}

class _GroupsTab extends ConsumerWidget {
  const _GroupsTab({required this.onOpen, this.selected});

  final ValueChanged<String> onOpen;
  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = [...ref.watch(groupsProvider)]
      ..sort((a, b) {
        if (a.archived != b.archived) return a.archived ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      });
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final muted = context.scheme.onSurfaceVariant;
    if (groups.isEmpty) {
      return EmptyState(
        icon: Icons.groups_rounded,
        title: 'Create a group',
        message: 'Groups keep the bills of a trip, a home or an event together and work out who owes whom.',
        actionLabel: 'New group',
        onAction: () async {
          final g = await openGroupForm(context);
          if (g != null) onOpen(g.id);
        },
      );
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(8, 8, 8, bottomInset(context)),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        final bills = ref.watch(groupExpensesProvider(g.id));
        final members = [for (final id in g.memberIds) ?people[id]];
        return Opacity(
          opacity: g.archived ? 0.55 : 1,
          child: ListTile(
            selected: g.id == selected,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            selectedTileColor: context.scheme.secondaryContainer.withValues(alpha: 0.5),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            leading: IconBadge(icon: iconFor(g.type.icon), color: Color(g.color), size: 48),
            title: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Row(
              children: [
                AvatarStack(members, size: 22),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    g.archived ? 'Archived' : '${bills.length} ${bills.length == 1 ? 'entry' : 'entries'}',
                    style: context.text.bodySmall?.copyWith(color: muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            trailing: BalanceLines(netFor(me, bills)),
            onTap: () => onOpen(g.id),
          ),
        ).entrance(i);
      },
    );
  }
}

class _ActivityTab extends ConsumerWidget {
  const _ActivityTab();

  static IconData _icon(ActivityKind k) => switch (k) {
    ActivityKind.expenseAdded => Icons.receipt_long_rounded,
    ActivityKind.expenseEdited => Icons.edit_rounded,
    ActivityKind.expenseDeleted => Icons.delete_outline_rounded,
    ActivityKind.payment => Icons.payments_rounded,
    ActivityKind.groupCreated => Icons.group_add_rounded,
    ActivityKind.groupEdited => Icons.settings_rounded,
    ActivityKind.groupDeleted => Icons.group_remove_rounded,
    ActivityKind.friendAdded => Icons.person_add_alt_1_rounded,
    ActivityKind.comment => Icons.chat_bubble_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [...ref.watch(activityProvider)]..sort((a, b) => b.at.compareTo(a.at));
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'No activity yet',
        message: 'Bills, payments and comments show up here as they happen.',
      );
    }
    final bills = {for (final e in ref.watch(sharedExpensesProvider)) e.id: e};
    final muted = context.scheme.onSurfaceVariant;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(8, 8, 8, bottomInset(context)),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final a = items[i];
        final bill = bills[a.expenseId];
        return ListTile(
          leading: IconBadge(
            icon: _icon(a.kind),
            color: a.kind == ActivityKind.payment
                ? context.colors.income
                : a.kind == ActivityKind.expenseDeleted || a.kind == ActivityKind.groupDeleted
                ? context.colors.expense
                : context.scheme.primary,
            size: 40,
          ),
          title: Text(a.title),
          subtitle: Text(
            [if (a.detail.isNotEmpty) a.detail, '${shortDate(a.at)}, ${timeOfDay(a.at)}'].join(' · '),
            style: context.text.bodySmall?.copyWith(color: muted),
          ),
          onTap: bill == null ? null : () => openBill(context, bill),
        );
      },
    );
  }
}

class _BillSearchPage extends ConsumerStatefulWidget {
  const _BillSearchPage();

  @override
  ConsumerState<_BillSearchPage> createState() => _BillSearchPageState();
}

class _BillSearchPageState extends ConsumerState<_BillSearchPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(personMapProvider);
    final groups = ref.watch(groupMapProvider);
    final words = _query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final results = [
      for (final e in ref.watch(sortedSharedProvider))
        if (words.every(
          [
            e.description,
            e.note,
            groups[e.groupId]?.name ?? '',
            for (final id in e.personIds) people[id]?.name ?? '',
          ].join(' ').toLowerCase().contains,
        ))
          e,
    ];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Search bills, people and groups',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      body: results.isEmpty
          ? const EmptyState(icon: Icons.search_off_rounded, title: 'Nothing found')
          : ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
              children: [BillList(bills: results, showGroup: true, onOpen: (b) => openBill(context, b))],
            ),
    );
  }
}
