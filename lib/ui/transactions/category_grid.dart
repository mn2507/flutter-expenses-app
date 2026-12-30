import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../data/models.dart';
import '../../logic/quick.dart';
import '../../state/providers.dart';
import '../more/categories.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';

/// The middle of the widget [context] belongs to, in screen coordinates.
Offset centerOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// Opens what [category] can be narrowed down to, such as Coffee inside Food,
/// with a way to add another one.
Future<Category?> pickSuboption(BuildContext context, Category category, {String? selected}) =>
    openSheet<Category>(context, (_) => _Suboptions(category: category, selected: selected));

class _Suboptions extends ConsumerWidget {
  const _Suboptions({required this.category, this.selected});

  final Category category;
  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = suboptions(ref.watch(categoriesProvider), category);
    final top = ref.watch(categoryMapProvider)[category.parentId] ?? category;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(top.name, style: context.text.titleLarge),
        ),
        Flexible(
          child: GridView.extent(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
            maxCrossAxisExtent: 110,
            mainAxisExtent: CategoryGrid.rowHeight,
            children: [
              for (final c in options)
                CategoryTile(
                  icon: iconFor(c.icon),
                  label: c.name,
                  color: Color(c.color),
                  lit: true,
                  selected: c.id == selected,
                  delay: 0,
                  onTap: (_) => Navigator.pop(context, c),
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
        ),
      ],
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
