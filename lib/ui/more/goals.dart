import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

Future<void> openGoalForm(BuildContext context, {Goal? existing}) =>
    openModal<void>(context, GoalForm(existing: existing), maxWidth: 480);

/// What has to be put aside each month to reach [g] by its deadline.
int? monthlyNeeded(Goal g) {
  final deadline = g.deadline;
  final left = g.target - g.saved;
  if (deadline == null || left <= 0) return null;
  final days = deadline.difference(today()).inDays;
  if (days <= 0) return left;
  final months = (days / 30.4375).ceil().clamp(1, 1200);
  return (left / months).ceil();
}

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = [...ref.watch(goalsProvider)]
      ..sort((a, b) {
        if (a.archived != b.archived) return a.archived ? 1 : -1;
        return a.createdAt.compareTo(b.createdAt);
      });
    return Scaffold(
      appBar: AppBar(title: const Text('Savings goals')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'goals-add',
        onPressed: () => openGoalForm(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add goal'),
      ),
      body: goals.isEmpty
          ? EmptyState(
              icon: Icons.savings_rounded,
              title: 'Save for something',
              message: 'A holiday, a new phone, an emergency fund. Set a target and watch it fill up.',
              actionLabel: 'Add goal',
              onAction: () => openGoalForm(context),
            )
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset(context)),
              child: ColumnsLayout(
                maxColumns: 2,
                children: [for (final (i, g) in goals.indexed) GoalCard(g).entrance(i)],
              ),
            ),
    );
  }
}

class GoalCard extends StatelessWidget {
  const GoalCard(this.goal, {super.key, this.tappable = true});

  final Goal goal;
  final bool tappable;

  @override
  Widget build(BuildContext context) {
    final color = Color(goal.color);
    final muted = context.scheme.onSurfaceVariant;
    final done = goal.saved >= goal.target && goal.target > 0;
    final needed = monthlyNeeded(goal);
    return Opacity(
      opacity: goal.archived ? 0.55 : 1,
      child: Panel(
        onTap: tappable ? () => openPage<void>(context, _GoalDetail(goalId: goal.id)) : null,
        child: Row(
          children: [
            SizedBox(
              width: 68,
              height: 68,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: goal.progress),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: v,
                        strokeWidth: 7,
                        strokeCap: StrokeCap.round,
                        color: color,
                        backgroundColor: context.scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  Icon(done ? Icons.check_rounded : iconFor(goal.icon), color: color),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(goal.name, style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    '${formatMoney(goal.saved, goal.currency)} of ${formatMoney(goal.target, goal.currency)}',
                    style: context.text.bodyMedium,
                  ),
                  Text(
                    done
                        ? 'Reached. Well done!'
                        : [
                            '${(goal.progress * 100).round()}%',
                            if (goal.deadline != null) 'by ${shortDate(goal.deadline!)}',
                            if (needed != null) '${formatMoney(needed, goal.currency)} a month',
                          ].join(' · '),
                    style: context.text.bodySmall?.copyWith(color: done ? context.colors.income : muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalDetail extends ConsumerWidget {
  const _GoalDetail({required this.goalId});

  final String goalId;

  Future<void> _move(BuildContext context, WidgetRef ref, Goal goal, {required bool add}) async {
    final amount = await promptAmount(
      context,
      title: add ? 'Add to ${goal.name}' : 'Take out of ${goal.name}',
      currency: goal.currency,
      confirmLabel: add ? 'Add' : 'Take out',
    );
    if (amount == null || amount <= 0) return;
    if (!add && amount > goal.saved) {
      toast('There is only ${formatMoney(goal.saved, goal.currency)} in this goal.');
      return;
    }
    final before = goal.saved;
    await ref.read(actionsProvider).contribute(goal, add ? amount : -amount);
    if (add && before < goal.target && before + amount >= goal.target) {
      toast('Goal reached: ${goal.name}!');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalsProvider).where((g) => g.id == goalId).firstOrNull;
    if (goal == null) return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    final muted = context.scheme.onSurfaceVariant;
    final history = goal.contributions.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(goal.name),
        actions: [
          IconButton(
            tooltip: 'Edit goal',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () => openGoalForm(context, existing: goal),
          ),
        ],
      ),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            GoalCard(goal, tappable: false),
            if (goal.note.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(goal.note, style: context.text.bodyMedium?.copyWith(color: muted)),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _move(context, ref, goal, add: true),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add money'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: goal.saved > 0 ? () => _move(context, ref, goal, add: false) : null,
                    icon: const Icon(Icons.remove_rounded),
                    label: const Text('Take out'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const SectionTitle('History'),
            if (history.isEmpty)
              Text('Nothing added yet.', style: context.text.bodyMedium?.copyWith(color: muted))
            else
              for (final c in history)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: IconBadge(
                    icon: c.amount >= 0 ? Icons.south_west_rounded : Icons.north_east_rounded,
                    color: c.amount >= 0 ? context.colors.income : context.colors.expense,
                    size: 38,
                  ),
                  title: Text(c.amount >= 0 ? 'Added' : 'Taken out'),
                  subtitle: Text(friendlyDay(c.date)),
                  trailing: MoneyText(
                    c.amount,
                    goal.currency,
                    sign: true,
                    colorize: true,
                    style: context.text.titleSmall,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class GoalForm extends ConsumerStatefulWidget {
  const GoalForm({super.key, this.existing});

  final Goal? existing;

  @override
  ConsumerState<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends ConsumerState<GoalForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late final TextEditingController _target;
  late String _currency = widget.existing?.currency ?? ref.read(settingsProvider).baseCurrency;
  late DateTime? _deadline = widget.existing?.deadline;
  late Color _color = Color(widget.existing?.color ?? argb(appPalette[6]));
  late String _icon = widget.existing?.icon ?? 'savings';
  late bool _archived = widget.existing?.archived ?? false;

  @override
  void initState() {
    super.initState();
    final g = widget.existing;
    _target = TextEditingController(text: g == null ? '' : plainAmount(g.target, g.currency));
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final target = parseMoney(_target.text, _currency) ?? 0;
    if (name.isEmpty) {
      toast('Give the goal a name.');
      return;
    }
    if (target <= 0) {
      toast('Enter the amount you want to save.');
      return;
    }
    final old = widget.existing;
    await ref
        .read(goalsProvider.notifier)
        .upsert(
          Goal(
            id: old?.id ?? newId(),
            name: name,
            target: target,
            currency: _currency,
            contributions: old?.contributions ?? const [],
            deadline: _deadline,
            color: argb(_color),
            icon: _icon,
            note: _note.text.trim(),
            archived: _archived,
            createdAt: old?.createdAt ?? DateTime.now(),
          ),
        );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.existing;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(old == null ? 'New goal' : 'Edit goal'),
        actions: [
          if (old != null)
            IconButton(
              tooltip: 'Delete goal',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await confirm(context, title: 'Delete "${old.name}"?');
                if (!ok) return;
                await ref.read(goalsProvider.notifier).remove(old.id);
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
              children: [
                GestureDetector(
                  onTap: () async {
                    final icon = await pickIcon(context, selected: _icon, color: _color);
                    if (icon != null) setState(() => _icon = icon);
                  },
                  child: IconBadge(icon: iconFor(_icon), color: _color, size: 60),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: old == null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Saving for', hintText: 'Trip to Japan'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _target,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Target', prefixText: '${currencyOf(_currency).symbol} '),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 56,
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
            const SizedBox(height: 12),
            FieldTile(
              icon: Icons.flag_rounded,
              label: 'Target date',
              value: _deadline == null ? 'No date' : shortDate(_deadline!),
              trailing: _deadline == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() => _deadline = null),
                    ),
              onTap: () async {
                final d = await pickDate(
                  context,
                  _deadline ?? addMonths(today(), 6),
                  first: today(),
                  last: DateTime(today().year + 50),
                );
                if (d != null) setState(() => _deadline = dayOf(d));
              },
            ),
            const SizedBox(height: 20),
            Text('Color', style: context.text.labelLarge),
            const SizedBox(height: 10),
            ColorSwatches(selected: _color, onChanged: (c) => setState(() => _color = c)),
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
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
    );
  }
}
