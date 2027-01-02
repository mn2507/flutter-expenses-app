import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../logic/planning.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../transactions/transactions_screen.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/period_bar.dart';
import '../widgets/pickers.dart';
import '../widgets/private.dart';

/// Where every active budget stands right now.
final budgetStatusesProvider = Provider<List<BudgetStatus>>((ref) {
  final settings = ref.watch(settingsProvider);
  final txns = ref.watch(transactionsProvider);
  final categories = ref.watch(categoryMapProvider);
  final accounts = ref.watch(accountMapProvider);
  final fx = ref.watch(fxProvider);
  return [
    for (final b in ref.watch(budgetsProvider))
      if (!b.archived)
        budgetStatus(
          b,
          txns,
          categories,
          accounts,
          fx,
          firstDayOfWeek: settings.firstDayOfWeek,
          monthStartDay: settings.monthStartDay,
        ),
  ];
});

Future<void> openBudgetForm(BuildContext context, {Budget? existing}) =>
    openModal<void>(context, BudgetForm(existing: existing), maxWidth: 520);

/// Opens the spending that counts towards a budget.
Future<void> openBudget(BuildContext context, BudgetStatus status) => openPage<void>(
  context,
  TransactionsScreen(
    title: status.budget.name,
    initialFilter: TxFilter(types: const {TxType.expense}, categoryIds: status.budget.categoryIds.toSet()),
    initialPeriod: PeriodSelection(Period.month, status.range.start, status.range),
  ),
);

/// A budget's progress: spent, limit, what is left and a daily allowance.
class BudgetCard extends ConsumerWidget {
  const BudgetCard(this.status, {super.key});

  final BudgetStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = status.budget;
    final categories = ref.watch(categoryMapProvider);
    final first = categories[b.categoryIds.firstOrNull];
    final muted = context.scheme.onSurfaceVariant;
    final color = first == null ? context.colors.accent : Color(first.color);

    return Panel(
      padding: const EdgeInsets.all(18),
      onTap: () => openBudget(context, status),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(icon: first == null ? Icons.pie_chart_rounded : iconFor(first.icon), color: color, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.name, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      b.period == BudgetPeriod.once
                          ? '${shortDate(status.range.start)} – ${shortDate(status.range.end.subtract(const Duration(days: 1)))}'
                          : '${b.period.label} · ${status.daysLeft} days left',
                      style: context.text.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit budget',
                icon: Icon(Icons.edit_rounded, size: 20, color: muted),
                onPressed: () => openBudgetForm(context, existing: b),
              ),
            ],
          ),
          const SizedBox(height: 12),
          MeterBar(value: status.ratio, color: color, warnAt: b.alertPercent / 100),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatMoney(status.spent, b.currency)} of ${formatMoney(status.limit, b.currency)}',
                  style: context.text.bodySmall?.copyWith(color: muted),
                ),
              ),
              Text(
                status.isOver
                    ? '${formatMoney(-status.remaining, b.currency)} over'
                    : '${formatMoney(status.remaining, b.currency)} left',
                style: context.text.labelLarge?.copyWith(color: status.isOver ? context.colors.expense : null),
              ),
            ],
          ),
          if (!status.isOver && status.dailyAllowance > 0) ...[
            const SizedBox(height: 4),
            Text(
              'About ${formatMoney(status.dailyAllowance, b.currency)} a day keeps you on track.'
              '${status.carried != 0 ? ' Includes ${formatMoney(status.carried, b.currency, sign: true)} carried over.' : ''}',
              style: context.text.bodySmall?.copyWith(color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A budget as one row of a list: its name, what is left, and a thin meter.
class BudgetRow extends ConsumerWidget {
  const BudgetRow(this.status, {super.key});

  final BudgetStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = status.budget;
    final first = ref.watch(categoryMapProvider)[b.categoryIds.firstOrNull];
    final color = first == null ? context.colors.accent : Color(first.color);
    final hidden = ref.watch(settingsProvider.select((s) => s.hideAmounts));
    final left = hidden ? hiddenAmount : formatMoney(status.remaining.abs(), b.currency);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => openBudget(context, status),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            IconBadge(icon: first == null ? Icons.pie_chart_rounded : iconFor(first.icon), color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          b.name,
                          style: context.text.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$left ${status.isOver ? 'over' : 'left'}',
                        style: context.text.labelLarge?.copyWith(color: status.isOver ? context.colors.expense : null),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  MeterBar(value: status.ratio, color: color, warnAt: b.alertPercent / 100, height: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses = ref.watch(budgetStatusesProvider);
    final archived = [
      for (final b in ref.watch(budgetsProvider))
        if (b.archived) b,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'budgets-add',
        onPressed: () => openBudgetForm(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add budget'),
      ),
      body: statuses.isEmpty && archived.isEmpty
          ? EmptyState(
              icon: Icons.pie_chart_rounded,
              title: 'Set a budget',
              message: 'Limit your spending overall or for chosen categories, and see what is left at a glance.',
              actionLabel: 'Add budget',
              onAction: () => openBudgetForm(context),
            )
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset(context)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ColumnsLayout(
                    maxColumns: 2,
                    children: [for (final (i, s) in statuses.indexed) BudgetCard(s).entrance(i)],
                  ),
                  if (archived.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    const SectionTitle('Archived'),
                    for (final b in archived)
                      ListTile(
                        leading: const Icon(Icons.inventory_2_outlined),
                        title: Text(b.name),
                        subtitle: Text('${formatMoney(b.amount, b.currency)} · ${b.period.label}'),
                        onTap: () => openBudgetForm(context, existing: b),
                      ),
                  ],
                ],
              ),
            ),
    ).private(PrivateScreen.wallet);
  }
}

class BudgetForm extends ConsumerStatefulWidget {
  const BudgetForm({super.key, this.existing});

  final Budget? existing;

  @override
  ConsumerState<BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends ConsumerState<BudgetForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _amount;
  late String _currency = widget.existing?.currency ?? ref.read(settingsProvider).baseCurrency;
  late BudgetPeriod _period = widget.existing?.period ?? BudgetPeriod.monthly;
  late final Set<String> _categories = {...?widget.existing?.categoryIds};
  late DateTime _start = widget.existing?.startDate ?? today();
  late DateTime? _end = widget.existing?.endDate;
  late bool _rollover = widget.existing?.rollover ?? false;
  late double _alert = (widget.existing?.alertPercent ?? 80).toDouble();
  late bool _archived = widget.existing?.archived ?? false;

  @override
  void initState() {
    super.initState();
    final b = widget.existing;
    _amount = TextEditingController(text: b == null ? '' : plainAmount(b.amount, b.currency));
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseMoney(_amount.text, _currency) ?? 0;
    if (amount <= 0) {
      toast('Enter the budget amount.');
      return;
    }
    if (_period == BudgetPeriod.once && (_end == null || _end!.isBefore(_start))) {
      toast('Choose when this budget ends.');
      return;
    }
    final categories = ref.read(categoryMapProvider);
    var name = _name.text.trim();
    if (name.isEmpty) {
      name = _categories.isEmpty
          ? 'All spending'
          : _categories.map((id) => categories[id]?.name).nonNulls.take(2).join(' & ');
    }
    final old = widget.existing;
    await ref
        .read(budgetsProvider.notifier)
        .upsert(
          Budget(
            id: old?.id ?? newId(),
            name: name,
            amount: amount,
            currency: _currency,
            period: _period,
            categoryIds: _categories.toList(),
            startDate: _start,
            endDate: _period == BudgetPeriod.once ? _end : null,
            rollover: _period != BudgetPeriod.once && _rollover,
            alertPercent: _alert.round(),
            archived: _archived,
          ),
        );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.existing;
    final expenseCategories = [
      for (final c in ref.watch(categoriesProvider))
        if (c.kind == CategoryKind.expense && !c.archived && c.parentId == null) c,
    ]..sort((a, b) => a.order.compareTo(b.order));
    final muted = context.scheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(old == null ? 'New budget' : 'Edit budget'),
        actions: [
          if (old != null)
            IconButton(
              tooltip: 'Delete budget',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await confirm(context, title: 'Delete "${old.name}"?');
                if (!ok) return;
                await ref.read(budgetsProvider.notifier).remove(old.id);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _amount,
                    autofocus: old == null,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: context.text.headlineSmall,
                    decoration: InputDecoration(labelText: 'Limit', prefixText: '${currencyOf(_currency).symbol} '),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 64,
                  child: OutlinedButton(
                    onPressed: () async {
                      final c = await pickCurrency(context, ref, selected: _currency);
                      if (c != null) setState(() => _currency = c);
                    },
                    child: Text(_currency),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Every', style: context.text.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in BudgetPeriod.values)
                  ChoiceChip(
                    label: Text(p.label),
                    selected: _period == p,
                    onSelected: (_) => setState(() => _period = p),
                  ),
              ],
            ),
            if (_period == BudgetPeriod.once) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FieldTile(
                      icon: Icons.event_rounded,
                      label: 'Starts',
                      value: shortDate(_start),
                      onTap: () async {
                        final d = await pickDate(context, _start);
                        if (d != null) setState(() => _start = dayOf(d));
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FieldTile(
                      icon: Icons.event_available_rounded,
                      label: 'Ends',
                      value: _end == null ? null : shortDate(_end!),
                      onTap: () async {
                        final d = await pickDate(context, _end ?? _start, first: _start);
                        if (d != null) setState(() => _end = dayOf(d));
                      },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Text('Covers', style: context.text.labelLarge),
            const SizedBox(height: 2),
            Text(
              _categories.isEmpty ? 'All spending. Tap categories to narrow it down.' : 'Only the chosen categories.',
              style: context.text.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in expenseCategories)
                  FilterChip(
                    avatar: Icon(iconFor(c.icon), size: 18, color: Color(c.color)),
                    label: Text(c.name),
                    selected: _categories.contains(c.id),
                    onSelected: (v) => setState(() => v ? _categories.add(c.id) : _categories.remove(c.id)),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name (optional)', hintText: 'Eating out'),
            ),
            const SizedBox(height: 12),
            if (_period != BudgetPeriod.once)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Carry over what is left'),
                subtitle: const Text('Unspent money, or overspending, moves into the next period.'),
                value: _rollover,
                onChanged: (v) => setState(() => _rollover = v),
              ),
            const SizedBox(height: 8),
            Text('Warn me at ${_alert.round()}% used', style: context.text.labelLarge),
            Slider(
              value: _alert,
              min: 50,
              max: 100,
              divisions: 10,
              label: '${_alert.round()}%',
              onChanged: (v) => setState(() => _alert = v),
            ),
            if (old != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Archived'),
                value: _archived,
                onChanged: (v) => setState(() => _archived = v),
              ),
          ],
        ),
      ),
    ).private(PrivateScreen.wallet);
  }
}
