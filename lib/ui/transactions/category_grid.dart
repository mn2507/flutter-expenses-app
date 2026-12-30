import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../data/models.dart';
import '../../logic/details.dart';
import '../../logic/habits.dart';
import '../../logic/quick.dart';
import '../../state/providers.dart';
import '../more/categories.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import 'item_chips.dart';

/// The middle of the widget [context] belongs to, in screen coordinates.
Offset centerOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// What was chosen by holding a category: where the entry goes, what was bought
/// and, for one of the usual shops, where.
typedef Held = ({Category category, List<LineItem> items, String? payee});

/// Opens what [category] can be narrowed down to, such as Coffee inside Food,
/// and what can be bought there, both with a way to add another one.
Future<Held?> pickSuboption(
  BuildContext context,
  Category category, {
  String? selected,
  List<LineItem> items = const [],
  bool saves = false,
}) => openSheet<Held>(context, (_) => _Suboptions(category: category, selected: selected, items: items, saves: saves));

class _Suboptions extends ConsumerStatefulWidget {
  const _Suboptions({required this.category, required this.items, required this.saves, this.selected});

  final Category category;
  final List<LineItem> items;
  final String? selected;

  /// Whether choosing saves the entry right away.
  final bool saves;

  @override
  ConsumerState<_Suboptions> createState() => _SuboptionsState();
}

class _SuboptionsState extends ConsumerState<_Suboptions> {
  late List<LineItem> _items = widget.items;

  // Kept as they were when the sheet opened, so nothing moves under a finger.
  late final _choices = itemChoices(
    widget.category,
    ref.read(categoriesProvider),
    ref.read(sortedTxnsProvider).take(recentForCategories),
  );

  late final _shops = usualShops(ref.read(transactionsProvider), {
    for (final c in suboptions(ref.read(categoriesProvider), widget.category)) c.id,
  }, DateTime.now());

  void _done(Category c, {String? payee}) => Navigator.pop(context, (category: c, items: _items, payee: payee));

  @override
  Widget build(BuildContext context) {
    final options = suboptions(ref.watch(categoriesProvider), widget.category);
    final top = ref.watch(categoryMapProvider)[widget.category.parentId] ?? widget.category;
    final target = options.firstWhere((c) => c.id == widget.selected, orElse: () => widget.category);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(top.name, style: context.text.titleLarge),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                if (_shops.isNotEmpty)
                  SizedBox(
                    height: 48,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: _shops.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        final shop = _shops[i];
                        return Center(
                          child: ActionChip(
                            avatar: const Icon(Icons.storefront_rounded, size: 18),
                            label: Text(shop.payee),
                            tooltip: 'You go here often',
                            onPressed: () =>
                                _done(ref.read(categoryMapProvider)[shop.categoryId] ?? target, payee: shop.payee),
                          ),
                        );
                      },
                    ),
                  ),
                GridView.extent(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  maxCrossAxisExtent: 110,
                  mainAxisExtent: CategoryGrid.rowHeight,
                  children: [
                    for (final c in options)
                      CategoryTile(
                        icon: iconFor(c.icon),
                        label: c.name,
                        color: Color(c.color),
                        lit: true,
                        selected: c.id == widget.selected,
                        delay: 0,
                        onTap: (_) => _done(c),
                      ),
                    CategoryTile(
                      icon: Icons.add_rounded,
                      label: 'New',
                      color: context.scheme.onSurfaceVariant,
                      lit: false,
                      selected: false,
                      delay: 0,
                      onTap: (_) => openCategoryForm(context, kind: top.kind, parentId: top.id),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Add details, if you like', style: context.text.titleSmall),
                      const SizedBox(height: 10),
                      ItemChips(choices: _choices, items: _items, onChanged: (items) => setState(() => _items = items)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Always here, so the chips stay put. Tapping a category above does the
          // same, for that category.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: SizedBox(
              height: 54,
              child: FilledButton(
                onPressed: () => _done(target),
                child: Text('${widget.saves ? 'Save in' : 'Use'} ${target.name}'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The categories used most, for one-tap choice. They start out pale and
/// light up in full color once there is an amount to put on them.
class CategoryGrid extends ConsumerWidget {
  const CategoryGrid({
    super.key,
    required this.kind,
    required this.selected,
    required this.rows,
    required this.lit,
    required this.onSelected,
    required this.onHold,
    required this.onMore,
  });

  static const rowHeight = 88.0;

  final CategoryKind kind;
  final Category? selected;
  final int rows;
  final bool lit;

  /// Called with the category and where on the screen it was tapped.
  final void Function(Category category, Offset from) onSelected;

  /// Called in the same way when it was pressed and held.
  final void Function(Category category, Offset from) onHold;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = categoriesByUse(
      ref.watch(categoriesProvider),
      kind,
      ref.watch(sortedTxnsProvider).take(recentForCategories),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 86).floor().clamp(4, 8);
        final count = columns * rows - 1;
        final shown = categories.take(count).toList();
        if (selected != null && !shown.any((c) => c.id == selected!.id)) {
          if (shown.length == count) shown.removeLast();
          shown.insert(0, selected!);
        }
        final cells = [
          for (final (i, c) in shown.indexed)
            CategoryTile(
              key: ValueKey(c.id),
              icon: iconFor(c.icon),
              label: c.name,
              color: Color(c.color),
              lit: selected == null ? lit : c.id == selected!.id,
              selected: c.id == selected?.id,
              delay: i,
              onTap: (from) => onSelected(c, from),
              onHold: (from) => onHold(c, from),
            ),
          CategoryTile(
            icon: Icons.apps_rounded,
            label: 'All',
            color: context.scheme.onSurfaceVariant,
            lit: false,
            selected: false,
            delay: 0,
            onTap: (_) => onMore(),
          ),
        ];
        return Column(
          children: [
            for (var row = 0; row < rows; row++)
              SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    for (var i = row * columns; i < (row + 1) * columns; i++)
                      Expanded(child: i < cells.length ? cells[i] : const SizedBox.shrink()),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class CategoryTile extends StatelessWidget {
  const CategoryTile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.lit,
    required this.selected,
    required this.delay,
    required this.onTap,
    this.onHold,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool lit;
  final bool selected;

  /// Tiles further along light up slightly later, so the color runs across.
  final int delay;
  final ValueChanged<Offset> onTap;
  final ValueChanged<Offset>? onHold;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pale = Color.alphaBlend(color.withValues(alpha: dark ? 0.22 : 0.14), context.scheme.surface);
    final paleIcon = Color.lerp(color, dark ? Colors.white : Colors.black, dark ? 0.35 : 0.12)!;
    return Semantics(
      button: true,
      selected: selected,
      onLongPressHint: onHold == null ? null : 'choose inside it',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onTap(centerOf(context)),
        onLongPress: onHold == null ? null : () => onHold!(centerOf(context)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: lit ? 1 : 0),
              duration: Duration(milliseconds: 200 + delay * 24),
              curve: Interval(delay * 24 / (200 + delay * 24), 1, curve: Curves.easeOut),
              builder: (context, t, _) => Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Color.lerp(pale, color, t),
                  borderRadius: BorderRadius.circular(19),
                  border: selected ? Border.all(color: context.scheme.onSurface, width: 2.5) : null,
                ),
                child: Icon(icon, size: 27, color: Color.lerp(paleIcon, inkOn(color), t)),
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  // The first half of names such as "Coffee & Snacks" is enough here.
                  label.split(' & ').first,
                  maxLines: 1,
                  style: context.text.labelMedium?.copyWith(
                    color: selected ? context.scheme.onSurface : context.scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
