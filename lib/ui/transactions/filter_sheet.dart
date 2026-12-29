import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';

/// Lets the user narrow the transaction list. Returns the new filter, or
/// null when dismissed.
Future<TxFilter?> openFilterSheet(BuildContext context, TxFilter current) =>
    openSheet<TxFilter>(context, (_) => _FilterSheet(initial: current));

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({required this.initial});

  final TxFilter initial;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late TxFilter _f = widget.initial;
  late final _min = TextEditingController(text: _amountText(widget.initial.minAmount));
  late final _max = TextEditingController(text: _amountText(widget.initial.maxAmount));

  String _amountText(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString());

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Set<T> _toggle<T>(Set<T> set, T value) => set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  void _apply() {
    final min = parseDecimal(_min.text);
    final max = parseDecimal(_max.text);
    Navigator.pop(context, _f.copyWith(clearAmounts: true).copyWith(minAmount: min, maxAmount: max));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(activeAccountsProvider);
    final categories = [
      for (final c in ref.watch(categoriesProvider))
        if (!c.archived && c.parentId == null) c,
    ]..sort((a, b) => a.order.compareTo(b.order));
    final tags = ref.watch(tagsProvider);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(text, style: context.text.labelLarge),
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: usesDialogs(context) ? 0.95 : 0.8,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 12, 0),
            child: Row(
              children: [
                Expanded(child: Text('Filter', style: context.text.titleLarge)),
                TextButton(
                  onPressed: () => Navigator.pop(context, TxFilter(query: _f.query)),
                  child: const Text('Clear all'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              children: [
                heading('Type'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in TxType.values)
                      FilterChip(
                        label: Text(t.label),
                        selected: _f.types.contains(t),
                        onSelected: (_) => setState(() => _f = _f.copyWith(types: _toggle(_f.types, t))),
                      ),
                  ],
                ),
                if (accounts.isNotEmpty) ...[
                  heading('Account'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final a in accounts)
                        FilterChip(
                          avatar: Icon(iconFor(a.icon), size: 18, color: Color(a.color)),
                          label: Text(a.name),
                          selected: _f.accountIds.contains(a.id),
                          onSelected: (_) => setState(() => _f = _f.copyWith(accountIds: _toggle(_f.accountIds, a.id))),
                        ),
                    ],
                  ),
                ],
                heading('Category'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in categories)
                      FilterChip(
                        avatar: Icon(iconFor(c.icon), size: 18, color: Color(c.color)),
                        label: Text(c.name),
                        selected: _f.categoryIds.contains(c.id),
                        onSelected: (_) => setState(() => _f = _f.copyWith(categoryIds: _toggle(_f.categoryIds, c.id))),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ExpansionTile(
                  title: const Text('Tags and amount'),
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  initiallyExpanded: _f.tags.isNotEmpty || _f.minAmount != null || _f.maxAmount != null,
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tags.isNotEmpty) ...[
                      heading('Tags'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final t in tags.take(30))
                            FilterChip(
                              label: Text('#$t'),
                              selected: _f.tags.contains(t),
                              onSelected: (_) => setState(() => _f = _f.copyWith(tags: _toggle(_f.tags, t))),
                            ),
                        ],
                      ),
                    ],
                    heading('Amount'),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _min,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'At least'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _max,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'At most'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(onPressed: _apply, child: const Text('Show results')),
            ),
          ),
        ],
      ),
    );
  }
}
