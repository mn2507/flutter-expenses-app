import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../state/providers.dart';
import '../sea/sea.dart';
import '../sea/sea_look.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/arrival.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';
import 'expense_detail.dart';
import 'friend_detail.dart';
import 'group_detail.dart';
import 'group_form.dart';
import 'person_form.dart';
import 'split_widgets.dart';

/// The Friends tab: who owes whom, as one list of groups and people.
class SplitScreen extends ConsumerStatefulWidget {
  const SplitScreen({super.key});

  @override
  ConsumerState<SplitScreen> createState() => _SplitScreenState();
}

class _SplitScreenState extends ConsumerState<SplitScreen> {
  // What the detail pane shows on wide screens.
  String? _friendId;
  String? _groupId;

  /// Keeps the list where it was when a second pane comes or goes.
  final _list = GlobalKey();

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
      key: _list,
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
          icon: Icons.people_rounded,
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
    super.key,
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
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final muted = context.scheme.onSurfaceVariant;
    // Open balances first, then by name; groups that are over go last.
    int rank(Person p) => (balances[p.id]?.isNotEmpty ?? false) ? 0 : 1;
    final friends = [...ref.watch(friendsProvider)]..sort((a, b) => rank(a) - rank(b));
    final groups = [...ref.watch(groupsProvider)]
      ..sort((a, b) {
        if (a.archived != b.archived) return a.archived ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      });

    Future<void> addGroup() async {
      final g = await openGroupForm(context);
      if (g != null) onGroup(g.id);
    }

    Widget row({
      required Widget leading,
      required String title,
      Widget? subtitle,
      required Map<String, int> balance,
      required bool selected,
      required VoidCallback onTap,
    }) => ListTile(
      selected: selected,
      selectedColor: context.scheme.onPrimaryContainer,
      selectedTileColor: context.scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: leading,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle,
      trailing: BalanceLines(balance),
      onTap: onTap,
    );

    final overall = overallBalance(balances);
    final wide = MediaQuery.sizeOf(context).width >= 600;
    // Who owes me rides high on the water; who I owe lies low.
    final afloat = friends.take(wide ? 5 : 4).toList();
    final look = SeaLook.now(context);
    final level = seaLevelUnder(context, 94);

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Sea(
            look: look,
            view: SeaView.flat(level, back: level + 0.05, whaleX: afloat.isEmpty ? 0.5 : 0.16, swell: 5),
            floaters: [
              for (final (i, p) in afloat.indexed)
                SeaFloater(
                  x: 0.4 + (afloat.length == 1 ? 0.2 : 0.5 * i / (afloat.length - 1)),
                  size: 46,
                  sink: switch (sumByCurrency(balances[p.id] ?? const []).values.fold(0, (a, b) => a + b.sign)) {
                    > 0 => -13,
                    < 0 => 15,
                    _ => 1,
                  },
                  child: PersonAvatar(p, size: 46),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Friends', style: context.text.titleLarge?.copyWith(color: look.ink)),
                      ),
                      IconButton(
                        tooltip: 'History',
                        icon: const Icon(Icons.history_rounded),
                        onPressed: () => openPage<void>(context, const _HistoryPage()),
                      ),
                      PopupMenuButton<VoidCallback>(
                        tooltip: 'Add a friend or group',
                        iconColor: look.ink,
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        onSelected: (run) => run(),
                        itemBuilder: (_) => [
                          PopupMenuItem(value: () => openPersonForm(context), child: const Text('Add a friend')),
                          PopupMenuItem(value: addGroup, child: const Text('Start a group')),
                        ],
                      ),
                    ],
                  ),
                  if (friends.isNotEmpty || groups.isNotEmpty) _Overall(overall, look.ink),
                ],
              ),
            ),
          ),
          Arrive(
            child: friends.isEmpty && groups.isEmpty
                ? Column(
                    children: [
                      EmptyState(
                        title: 'Share costs with friends',
                        message: 'Add who you share with. The app keeps count of who owes whom.',
                        actionLabel: 'Add a friend',
                        onAction: () => openPersonForm(context),
                      ),
                      TextButton(onPressed: addGroup, child: const Text('Start a group for a trip or home')),
                    ],
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (groups.isNotEmpty) ...[
                          const SectionTitle('Groups', padding: EdgeInsets.fromLTRB(8, 0, 8, 8)),
                          Panel(
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              children: [
                                for (final g in groups)
                                  Opacity(
                                    opacity: g.archived ? 0.55 : 1,
                                    child: row(
                                      leading: IconBadge(icon: iconFor(g.type.icon), color: Color(g.color), size: 46),
                                      title: g.name,
                                      subtitle: Align(
                                        alignment: Alignment.centerLeft,
                                        child: g.archived
                                            ? Text('Archived', style: TextStyle(color: muted))
                                            : AvatarStack([for (final id in g.memberIds) ?people[id]], size: 22),
                                      ),
                                      balance: netFor(me, ref.watch(groupExpensesProvider(g.id))),
                                      selected: g.id == selectedGroup,
                                      onTap: () => onGroup(g.id),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                        if (friends.isNotEmpty) ...[
                          const SectionTitle('People', padding: EdgeInsets.fromLTRB(8, 0, 8, 8)),
                          Panel(
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              children: [
                                for (final p in friends)
                                  row(
                                    leading: PersonAvatar(p, size: 46),
                                    title: p.name,
                                    balance: sumByCurrency(balances[p.id] ?? const []),
                                    selected: p.id == selectedFriend,
                                    onTap: () => onFriend(p.id),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    ).private(PrivateScreen.friends);
  }
}

/// Everything I am owed or owe, one big line for each currency.
class _Overall extends StatelessWidget {
  const _Overall(this.overall, this.ink);

  final Map<String, int> overall;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final quiet = context.text.titleSmall?.copyWith(color: ink.withValues(alpha: 0.74));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 112),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            if (overall.isEmpty)
              Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: ink, size: 30),
                  const SizedBox(width: 10),
                  Text('All settled up', style: context.text.headlineSmall?.copyWith(color: ink)),
                ],
              ),
            for (final e in overall.entries) ...[
              Text(e.value > 0 ? 'You get back' : 'You owe', style: quiet),
              const SizedBox(height: 4),
              BigMoney(e.value.abs(), e.key, size: overall.length > 1 ? 34 : 52, color: ink),
            ],
          ],
        ),
      ),
    );
  }
}

/// Every bill, payment and comment in the order it happened.
class _HistoryPage extends StatelessWidget {
  const _HistoryPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('History'),
      actions: [
        IconButton(
          tooltip: 'Search bills',
          icon: const Icon(Icons.search_rounded),
          onPressed: () => openPage<void>(context, const _BillSearchPage()),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: const ContentWidth(child: _Activity()),
  ).private(PrivateScreen.friends);
}

class _Activity extends ConsumerWidget {
  const _Activity();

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
    ).private(PrivateScreen.friends);
  }
}
