import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../theme.dart';
import 'adaptive.dart';
import 'common.dart';

/// Frame shared by the picker sheets: a title, optional search and a list.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.child, this.search, this.trailing});

  final String title;
  final Widget child;
  final Widget? search;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 16, 12),
          child: Row(
            children: [
              Expanded(child: Text(title, style: context.text.titleLarge)),
              ?trailing,
            ],
          ),
        ),
        if (search != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: search),
        Flexible(child: child),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Currency
// ---------------------------------------------------------------------------

Future<String?> pickCurrency(BuildContext context, WidgetRef ref, {String? selected}) {
  final settings = ref.read(settingsProvider);
  final accounts = ref.read(accountsProvider);
  // The base currency, account currencies and recently used ones come first.
  final pinned = <String>{
    settings.baseCurrency,
    ...settings.recentCurrencies,
    ...accounts.map((a) => a.currency),
  }.where(isKnownCurrency).toList();
  return openSheet<String>(context, (_) => _CurrencySheet(selected: selected, pinned: pinned));
}

class _CurrencySheet extends StatefulWidget {
  const _CurrencySheet({this.selected, required this.pinned});

  final String? selected;
  final List<String> pinned;

  @override
  State<_CurrencySheet> createState() => _CurrencySheetState();
}

class _CurrencySheetState extends State<_CurrencySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final all = [
      if (q.isEmpty) ...widget.pinned.map(currencyOf),
      ...allCurrencies.where(
        (c) =>
            (q.isEmpty && !widget.pinned.contains(c.code)) ||
            (q.isNotEmpty && (c.code.toLowerCase().contains(q) || c.name.toLowerCase().contains(q))),
      ),
    ];
    return _SheetFrame(
      title: 'Currency',
      search: TextField(
        decoration: const InputDecoration(hintText: 'Search by name or code', prefixIcon: Icon(Icons.search_rounded)),
        onChanged: (v) => setState(() => _query = v.trim()),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        itemCount: all.length,
        itemBuilder: (context, i) {
          final c = all[i];
          final isSelected = c.code == widget.selected;
          return ListTile(
            leading: Text(c.flag, style: const TextStyle(fontSize: 26)),
            title: Text(c.name),
            subtitle: Text('${c.code} · ${c.symbol}'),
            trailing: isSelected ? Icon(Icons.check_circle_rounded, color: context.scheme.primary) : null,
            selected: isSelected,
            onTap: () => Navigator.pop(context, c.code),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Account
// ---------------------------------------------------------------------------

Future<Account?> pickAccount(
  BuildContext context,
  WidgetRef ref, {
  String? selected,
  String? exclude,
  String title = 'Account',
}) {
  final accounts = [
    for (final a in ref.read(activeAccountsProvider))
      if (a.id != exclude) a,
  ];
  final balances = ref.read(balancesProvider);
  return openSheet<Account>(
    context,
    (context) => _SheetFrame(
      title: title,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          for (final a in accounts)
            ListTile(
              leading: IconBadge(icon: iconFor(a.icon), color: Color(a.color)),
              title: Text(a.name),
              subtitle: Text(a.type.label),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MoneyText(balances[a.id] ?? 0, a.currency, style: context.text.labelLarge),
                  if (a.id == selected) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.check_circle_rounded, color: context.scheme.primary),
                  ],
                ],
              ),
              onTap: () => Navigator.pop(context, a),
            ),
          if (accounts.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('No accounts yet. Add one in the Wallet tab.')),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Category
// ---------------------------------------------------------------------------

Future<Category?> pickCategory(BuildContext context, WidgetRef ref, CategoryKind kind, {String? selected}) {
  final all = [
    for (final c in ref.read(categoriesProvider))
      if (c.kind == kind && !c.archived) c,
  ]..sort((a, b) => a.order.compareTo(b.order));
  return openSheet<Category>(context, (_) => _CategorySheet(categories: all, selected: selected));
}

class _CategorySheet extends StatefulWidget {
  const _CategorySheet({required this.categories, this.selected});

  final List<Category> categories;
  final String? selected;

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final parents = [
      for (final c in widget.categories)
        if (c.parentId == null) c,
    ];
    final children = <String, List<Category>>{};
    for (final c in widget.categories) {
      if (c.parentId != null) children.putIfAbsent(c.parentId!, () => []).add(c);
    }
    bool hit(Category c) => q.isEmpty || c.name.toLowerCase().contains(q);

    return _SheetFrame(
      title: 'Category',
      search: TextField(
        decoration: const InputDecoration(hintText: 'Search categories', prefixIcon: Icon(Icons.search_rounded)),
        onChanged: (v) => setState(() => _query = v.trim()),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          for (final p in parents)
            if (hit(p) || (children[p.id] ?? const []).any(hit)) ...[
              ListTile(
                leading: CategoryBadge(p),
                title: Text(p.name),
                trailing: p.id == widget.selected
                    ? Icon(Icons.check_circle_rounded, color: context.scheme.primary)
                    : null,
                onTap: () => Navigator.pop(context, p),
              ),
              if ((children[p.id] ?? const []).any(hit))
                Padding(
                  padding: const EdgeInsets.fromLTRB(72, 0, 12, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in children[p.id]!)
                        if (hit(c) || hit(p))
                          ChoiceChip(
                            avatar: Icon(
                              iconFor(c.icon),
                              size: 18,
                              color: c.id == widget.selected ? context.scheme.onPrimary : null,
                            ),
                            label: Text(c.name),
                            selected: c.id == widget.selected,
                            onSelected: (_) => Navigator.pop(context, c),
                          ),
                    ],
                  ),
                ),
            ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Icon and color
// ---------------------------------------------------------------------------

Future<String?> pickIcon(BuildContext context, {String? selected, Color? color}) => openSheet<String>(
  context,
  (context) => _SheetFrame(
    title: 'Icon',
    child: GridView.extent(
      shrinkWrap: true,
      maxCrossAxisExtent: 64,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        for (final e in appIcons.entries)
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.pop(context, e.key),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: e.key == selected
                    ? (color ?? context.scheme.primary).withValues(alpha: 0.2)
                    : context.scheme.surfaceContainerHigh,
                border: e.key == selected ? Border.all(color: color ?? context.scheme.primary, width: 2) : null,
              ),
              child: Icon(
                e.value,
                color: e.key == selected ? (color ?? context.scheme.primary) : context.scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ),
  ),
);

/// A row of color swatches for forms.
class ColorSwatches extends StatelessWidget {
  const ColorSwatches({super.key, required this.selected, required this.onChanged});

  final Color selected;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: appPalette.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, i) {
        final c = appPalette[i];
        final isSelected = c.toARGB32() == selected.toARGB32();
        return GestureDetector(
          onTap: () => onChanged(c),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 44,
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(color: isSelected ? context.scheme.onSurface : Colors.transparent, width: 3),
            ),
            child: isSelected ? const Icon(Icons.check_rounded, color: Colors.white, size: 20) : null,
          ),
        );
      },
    ),
  );
}

// ---------------------------------------------------------------------------
// Date
// ---------------------------------------------------------------------------

/// Lets a picker lie on its side where it only has half of the screen, above the
/// fold of a phone that stands on a table.
Widget fitShort(BuildContext context, Widget? picker) => LayoutBuilder(
  builder: (context, constraints) => MediaQuery(
    data: constraints.maxHeight < 480
        ? MediaQuery.of(context).copyWith(size: constraints.biggest)
        : MediaQuery.of(context),
    child: picker!,
  ),
);

/// Picks a date and, when [withTime] is set, a time of day.
Future<DateTime?> pickDate(
  BuildContext context,
  DateTime initial, {
  bool withTime = false,
  DateTime? first,
  DateTime? last,
}) async {
  final date = await showDatePicker(
    context: context,
    useRootNavigator: true,
    initialDate: initial,
    firstDate: first ?? DateTime(2000),
    lastDate: last ?? DateTime(DateTime.now().year + 10, 12, 31),
    builder: fitShort,
  );
  if (date == null) return null;
  if (!withTime || !context.mounted) {
    return DateTime(date.year, date.month, date.day, initial.hour, initial.minute);
  }
  final time = await showTimePicker(
    context: context,
    useRootNavigator: true,
    initialTime: TimeOfDay.fromDateTime(initial),
    builder: fitShort,
  );
  final t = time ?? TimeOfDay.fromDateTime(initial);
  return DateTime(date.year, date.month, date.day, t.hour, t.minute);
}

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

/// Picks one or more people. Friends can be added on the spot.
Future<Set<String>?> pickPeople(
  BuildContext context, {
  required Set<String> selected,
  String title = 'Choose people',
  bool includeMe = false,
  bool single = false,
  Set<String>? only,
}) => openSheet<Set<String>>(
  context,
  (_) => _PeopleSheet(selected: selected, title: title, includeMe: includeMe, single: single, only: only),
);

class _PeopleSheet extends ConsumerStatefulWidget {
  const _PeopleSheet({
    required this.selected,
    required this.title,
    required this.includeMe,
    required this.single,
    this.only,
  });

  final Set<String> selected;
  final String title;
  final bool includeMe;
  final bool single;
  final Set<String>? only;

  @override
  ConsumerState<_PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends ConsumerState<_PeopleSheet> {
  late final Set<String> _selected = {...widget.selected};
  String _query = '';

  Future<void> _addFriend() async {
    final p = await promptNewFriend(context, ref, initial: _query);
    if (p == null || !mounted) return;
    if (widget.single) {
      Navigator.pop(context, {p.id});
    } else {
      setState(() {
        _selected.add(p.id);
        _query = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final q = _query.toLowerCase();
    final people = [if (widget.includeMe) me, ...ref.watch(friendsProvider)]
        .where((p) => widget.only == null || widget.only!.contains(p.id))
        .where((p) => q.isEmpty || p.name.toLowerCase().contains(q));

    return _SheetFrame(
      title: widget.title,
      trailing: widget.single
          ? null
          : FilledButton(onPressed: () => Navigator.pop(context, _selected), child: const Text('Done')),
      search: TextField(
        decoration: const InputDecoration(
          hintText: 'Search or type a new name',
          prefixIcon: Icon(Icons.search_rounded),
        ),
        onChanged: (v) => setState(() => _query = v.trim()),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          for (final p in people)
            widget.single
                ? ListTile(
                    leading: PersonAvatar(p),
                    title: Text(p.isMe ? '${p.name} (you)' : p.name),
                    trailing: _selected.contains(p.id)
                        ? Icon(Icons.check_circle_rounded, color: context.scheme.primary)
                        : null,
                    onTap: () => Navigator.pop(context, {p.id}),
                  )
                : CheckboxListTile(
                    secondary: PersonAvatar(p),
                    title: Text(p.isMe ? '${p.name} (you)' : p.name),
                    value: _selected.contains(p.id),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    onChanged: (v) => setState(() {
                      if (v ?? false) {
                        _selected.add(p.id);
                      } else {
                        _selected.remove(p.id);
                      }
                    }),
                  ),
          if (widget.only == null)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: context.scheme.primaryContainer,
                child: Icon(Icons.person_add_alt_1_rounded, color: context.scheme.onPrimaryContainer),
              ),
              title: Text(_query.isEmpty ? 'Add a new friend' : 'Add "$_query"'),
              onTap: _addFriend,
            ),
        ],
      ),
    );
  }
}

/// Who shares a cost with me: the people, and their group if it belongs to one.
typedef Sharing = ({String? groupId, Set<String> friendIds});

const justMe = (groupId: null, friendIds: <String>{});

/// Asks who shares a cost. A group is chosen with one tap, friends one by one.
/// Returns null when dismissed.
Future<Sharing?> pickSharing(BuildContext context, {Sharing selected = justMe}) =>
    openSheet<Sharing>(context, (_) => _SharingSheet(selected: selected));

class _SharingSheet extends ConsumerStatefulWidget {
  const _SharingSheet({required this.selected});

  final Sharing selected;

  @override
  ConsumerState<_SharingSheet> createState() => _SharingSheetState();
}

class _SharingSheetState extends ConsumerState<_SharingSheet> {
  late Set<String> _friends = widget.selected.groupId == null ? {...widget.selected.friendIds} : {};

  Future<void> _addFriend() async {
    final p = await promptNewFriend(context, ref);
    if (p != null && mounted) setState(() => _friends = {..._friends, p.id});
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider).id;
    final friends = ref.watch(friendsProvider);
    final groups = [
      for (final g in ref.watch(groupsProvider))
        if (!g.archived) g,
    ];
    final muted = context.scheme.onSurfaceVariant;

    Widget person({required Widget avatar, required String name, required VoidCallback onTap, bool on = false}) =>
        Semantics(
          button: true,
          selected: on,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: SizedBox(
              width: 76,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AnimatedScale(scale: on ? 0.9 : 1, duration: const Duration(milliseconds: 160), child: avatar),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: AnimatedScale(
                            scale: on ? 1 : 0,
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutBack,
                            child: CircleAvatar(
                              radius: 12,
                              backgroundColor: context.colors.accent,
                              child: Icon(Icons.check_rounded, size: 16, color: context.colors.onAccent),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(name, style: context.text.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
          ),
        );

    return _SheetFrame(
      title: 'Who is sharing?',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              children: [
                for (final p in friends)
                  person(
                    avatar: PersonAvatar(p, size: 52),
                    name: p.firstName,
                    on: _friends.contains(p.id),
                    onTap: () => setState(
                      () => _friends = _friends.contains(p.id) ? ({..._friends}..remove(p.id)) : {..._friends, p.id},
                    ),
                  ),
                person(
                  avatar: CircleAvatar(
                    radius: 26,
                    backgroundColor: context.scheme.surfaceContainerHigh,
                    child: Icon(Icons.person_add_alt_1_rounded, color: muted),
                  ),
                  name: 'New',
                  onTap: _addFriend,
                ),
              ],
            ),
            if (groups.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                child: Text('Or a whole group', style: context.text.labelLarge?.copyWith(color: muted)),
              ),
              for (final g in groups)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: IconBadge(icon: iconFor(g.type.icon), color: Color(g.color)),
                  title: Text(g.name),
                  subtitle: Text('${g.memberIds.length} people'),
                  trailing: g.id == widget.selected.groupId
                      ? Icon(Icons.check_circle_rounded, color: context.scheme.primary)
                      : null,
                  onTap: () => Navigator.pop(context, (
                    groupId: g.id,
                    friendIds: {
                      for (final id in g.memberIds)
                        if (id != me) id,
                    },
                  )),
                ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 54,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, (groupId: null, friendIds: _friends)),
                child: Text(switch (_friends.length) {
                  0 => 'Just me',
                  1 =>
                    'Split with ${friends.where((p) => _friends.contains(p.id)).firstOrNull?.firstName ?? '1 friend'}',
                  final n => 'Split with $n friends',
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a name and adds that person as a friend.
Future<Person?> promptNewFriend(BuildContext context, WidgetRef ref, {String initial = ''}) async {
  final name = await promptText(context, title: 'New friend', hint: 'Name', initial: initial, confirmLabel: 'Add');
  if (name == null || name.isEmpty) return null;
  final p = Person(id: newId(), name: name, color: colorForName(name).toARGB32());
  await ref.read(actionsProvider).savePerson(p, isNew: true);
  return p;
}

/// Asks for an amount with a plain number field. Returns minor units.
Future<int?> promptAmount(
  BuildContext context, {
  required String title,
  required String currency,
  int? initial,
  String confirmLabel = 'Save',
}) async {
  final text = await promptText(
    context,
    title: title,
    initial: initial == null ? '' : plainAmount(initial, currency),
    hint: '${currencyOf(currency).symbol} 0',
    confirmLabel: confirmLabel,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
  );
  if (text == null) return null;
  return parseMoney(text, currency);
}
