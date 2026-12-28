import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../theme.dart';

/// The middle of the widget [context] belongs to, in screen coordinates.
Offset centerOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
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
    required this.onMore,
  });

  static const rowHeight = 88.0;

  final CategoryKind kind;
  final Category? selected;
  final int rows;
  final bool lit;

  /// Called with the category and where on the screen it was tapped.
  final void Function(Category category, Offset from) onSelected;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = [
      for (final c in ref.watch(categoriesProvider))
        if (c.kind == kind && !c.archived) c,
    ];
    final usage = <String, int>{};
    for (final t in ref.watch(sortedTxnsProvider).take(300)) {
      final id = t.categoryId;
      if (id != null) usage.update(id, (v) => v + 1, ifAbsent: () => 1);
    }
    // Most used first; unused top-level categories fill the rest.
    categories.sort((a, b) {
      final c = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
      if (c != 0) return c;
      if ((a.parentId == null) != (b.parentId == null)) return a.parentId == null ? -1 : 1;
      return a.order.compareTo(b.order);
    });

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
            _Tile(
              key: ValueKey(c.id),
              icon: iconFor(c.icon),
              label: c.name,
              color: Color(c.color),
              lit: selected == null ? lit : c.id == selected!.id,
              selected: c.id == selected?.id,
              delay: i,
              onTap: (from) => onSelected(c, from),
            ),
          _Tile(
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

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.lit,
    required this.selected,
    required this.delay,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool lit;
  final bool selected;

  /// Tiles further along light up slightly later, so the color runs across.
  final int delay;
  final ValueChanged<Offset> onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pale = Color.alphaBlend(color.withValues(alpha: dark ? 0.22 : 0.14), context.scheme.surface);
    final paleIcon = Color.lerp(color, dark ? Colors.white : Colors.black, dark ? 0.35 : 0.12)!;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onTap(centerOf(context)),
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
