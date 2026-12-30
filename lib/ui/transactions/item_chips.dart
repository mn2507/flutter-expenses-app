import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../widgets/common.dart';

/// What was bought, picked from [choices] or typed. Items with a price, which
/// come from a receipt, are left alone.
class ItemChips extends StatelessWidget {
  const ItemChips({super.key, required this.choices, required this.items, required this.onChanged});

  final List<String> choices;
  final List<LineItem> items;
  final ValueChanged<List<LineItem>> onChanged;

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  void _toggle(String name, bool on) => onChanged(
    on
        ? [...items, LineItem(name: name, amount: 0)]
        : [
            for (final i in items)
              if (i.amount != 0 || !_same(i.name, name)) i,
          ],
  );

  Future<void> _add(BuildContext context) async {
    final name = await promptText(
      context,
      title: 'What did you get?',
      hint: 'For example: butter',
      confirmLabel: 'Add',
    );
    if (name == null || name.isEmpty || items.any((i) => _same(i.name, name))) return;
    // One that is already offered is chosen rather than added again.
    _toggle(choices.where((c) => _same(c, name)).firstOrNull ?? name, true);
  }

  @override
  Widget build(BuildContext context) {
    final picked = [
      for (final i in items)
        if (i.amount == 0) i.name,
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final name in [
          // Added ones that are not offered yet come first.
          for (final p in picked)
            if (!choices.any((c) => _same(c, p))) p,
          ...choices,
        ])
          FilterChip(
            label: Text(name),
            selected: picked.any((p) => _same(p, name)),
            onSelected: (on) => _toggle(name, on),
          ),
        ActionChip(
          avatar: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add'),
          tooltip: 'Add something else',
          onPressed: () => _add(context),
        ),
      ],
    );
  }
}
