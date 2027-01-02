import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/planning.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../transactions/txn_form.dart';
import '../transactions/txn_tile.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';
import '../widgets/private.dart';

/// Whether a manual repeating transaction is waiting to be recorded.
bool isDue(Recurring r) => r.active && !dayOf(r.nextDate).isAfter(today());

/// Starts a new repeating transaction: first what it records, then when.
Future<void> addRecurring(BuildContext context, WidgetRef ref) async {
  Txn? template;
  await openModal<void>(context, TxnForm(onSubmit: (t) => template = t));
  final t = template;
  if (t == null || !context.mounted) return;
  final rule = Recurring(id: newId(), template: t, frequency: Frequency.monthly, startDate: t.date, nextDate: t.date);
  await openModal<void>(context, _ScheduleForm(rule: rule, isNew: true), maxWidth: 480);
}

/// Subscriptions, bills, salary and anything else that repeats.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = [...ref.watch(recurringProvider)]
      ..sort((a, b) {
        if (a.active != b.active) return a.active ? -1 : 1;
        return a.nextDate.compareTo(b.nextDate);
      });
    final fx = ref.watch(fxProvider);
    final muted = context.scheme.onSurfaceVariant;

    var out = 0;
    var into = 0;
    for (final r in rules) {
      if (!r.active) continue;
      final monthly = fx.toBase(monthlyCost(r), r.template.currency);
      if (r.template.type == TxType.expense) out += monthly;
      if (r.template.type == TxType.income) into += monthly;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Repeating and bills')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'recurring-add',
        onPressed: () => addRecurring(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add repeating'),
      ),
      body: rules.isEmpty
          ? EmptyState(
              icon: Icons.autorenew_rounded,
              title: 'Nothing repeats yet',
              message: 'Add rent, subscriptions, loan payments or your salary once and they record themselves.',
              actionLabel: 'Add repeating',
              onAction: () => addRecurring(context, ref),
            )
          : ContentWidth(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset(context)),
                children: [
                  Panel(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Going out each month', style: context.text.labelMedium?.copyWith(color: muted)),
                              MoneyText(out, fx.base, style: context.text.titleLarge, animate: true),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Coming in', style: context.text.labelMedium?.copyWith(color: muted)),
                              MoneyText(
                                into,
                                fx.base,
                                income: true,
                                taps: true,
                                style: context.text.titleLarge,
                                color: context.colors.income,
                                animate: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final (i, r) in rules.indexed) RecurringTile(r).entrance(i),
                ],
              ),
            ),
    ).private(PrivateScreen.wallet);
  }
}

class RecurringTile extends ConsumerWidget {
  const RecurringTile(this.rule, {super.key});

  final Recurring rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = TxnLook(rule.template, ref.watch(categoryMapProvider), ref.watch(accountMapProvider));
    final muted = context.scheme.onSurfaceVariant;
    final due = isDue(rule) && !rule.autoPost;
    return Opacity(
      opacity: rule.active ? 1 : 0.55,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: look.badge(context),
        title: Text(look.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          rule.active
              ? '${rule.frequency.describe(rule.interval)} · ${due ? 'due' : 'next'} ${relativeDays(rule.nextDate)}'
              : 'Paused',
          style: context.text.bodySmall?.copyWith(color: due ? context.colors.expense : muted),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyText(
              rule.template.amount,
              rule.template.currency,
              sign: rule.template.type == TxType.income,
              income: rule.template.type == TxType.income,
              color: look.amountColor(context),
              style: context.text.titleSmall,
            ),
            if (due) ...[
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: () async {
                  await ref.read(actionsProvider).postOccurrence(rule);
                  toast('Recorded ${look.title}');
                },
                child: const Text('Record'),
              ),
            ],
          ],
        ),
        onTap: () => _showActions(context, ref, rule),
      ),
    );
  }
}

void _showActions(BuildContext context, WidgetRef ref, Recurring r) {
  openSheet<void>(
    context,
    (sheet) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      children: [
        if (r.active) ...[
          ListTile(
            leading: const Icon(Icons.check_circle_outline_rounded),
            title: const Text('Record the next one now'),
            subtitle: Text(friendlyDay(r.nextDate)),
            onTap: () async {
              Navigator.pop(sheet);
              await ref.read(actionsProvider).postOccurrence(r);
              toast('Recorded');
            },
          ),
          ListTile(
            leading: const Icon(Icons.skip_next_rounded),
            title: const Text('Skip the next one'),
            onTap: () async {
              Navigator.pop(sheet);
              await ref.read(actionsProvider).skipOccurrence(r);
              toast('Skipped');
            },
          ),
        ],
        ListTile(
          leading: const Icon(Icons.event_repeat_rounded),
          title: const Text('Change the schedule'),
          onTap: () {
            Navigator.pop(sheet);
            openModal<void>(context, _ScheduleForm(rule: r, isNew: false), maxWidth: 480);
          },
        ),
        ListTile(
          leading: const Icon(Icons.edit_rounded),
          title: const Text('Change amount and details'),
          onTap: () {
            Navigator.pop(sheet);
            openModal<void>(
              context,
              TxnForm(
                template: r.template,
                type: r.template.type,
                onSubmit: (t) => ref
                    .read(recurringProvider.notifier)
                    .upsert(
                      r.copyWith(
                        template: t.copyWith(id: r.template.id, date: r.template.date),
                      ),
                    ),
              ),
            );
          },
        ),
        ListTile(
          leading: Icon(r.active ? Icons.pause_circle_outline_rounded : Icons.play_circle_outline_rounded),
          title: Text(r.active ? 'Pause' : 'Resume'),
          onTap: () async {
            Navigator.pop(sheet);
            var next = r.copyWith(active: !r.active);
            // Resuming continues from today instead of catching up on
            // everything missed while paused.
            if (next.active) {
              var d = next.nextDate;
              while (dayOf(d).isBefore(today())) {
                d = advance(d, r.frequency, r.interval, r.startDate.day);
              }
              next = next.copyWith(nextDate: d);
            }
            await ref.read(recurringProvider.notifier).upsert(next);
          },
        ),
        ListTile(
          leading: Icon(Icons.delete_outline_rounded, color: context.scheme.error),
          title: Text('Delete', style: TextStyle(color: context.scheme.error)),
          subtitle: const Text('Transactions already recorded are kept.'),
          onTap: () async {
            Navigator.pop(sheet);
            await ref.read(recurringProvider.notifier).remove(r.id);
          },
        ),
      ],
    ),
  );
}

class _ScheduleForm extends ConsumerStatefulWidget {
  const _ScheduleForm({required this.rule, required this.isNew});

  final Recurring rule;
  final bool isNew;

  @override
  ConsumerState<_ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends ConsumerState<_ScheduleForm> {
  late Frequency _frequency = widget.rule.frequency;
  late int _interval = widget.rule.interval;
  late DateTime _next = widget.rule.nextDate;
  late DateTime? _end = widget.rule.endDate;
  late bool _auto = widget.rule.autoPost;
  late int? _remind = widget.rule.remindDaysBefore;

  Future<void> _save() async {
    final r = widget.rule;
    await ref
        .read(recurringProvider.notifier)
        .upsert(
          Recurring(
            id: r.id,
            template: r.template,
            frequency: _frequency,
            interval: _interval,
            // The start date fixes the day of the month a monthly rule falls on.
            startDate: _next,
            endDate: _end,
            nextDate: _next,
            autoPost: _auto,
            remindDaysBefore: _remind,
            active: r.active,
          ),
        );
    if (!mounted) return;
    Navigator.pop(context);
    if (widget.isNew) {
      final created = await ref.read(actionsProvider).processRecurring();
      toast(created > 0 ? 'Saved and recorded $created so far' : 'Repeating transaction saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.scheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Schedule'),
        actions: [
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
            Text('Repeats', style: context.text.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in Frequency.values)
                  ChoiceChip(
                    label: Text(f.describe(1)),
                    selected: _frequency == f,
                    onSelected: (_) => setState(() => _frequency = f),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Every $_interval ${_frequency.noun}${_interval == 1 ? '' : 's'}',
                    style: context.text.bodyLarge,
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: _interval > 1 ? () => setState(() => _interval--) : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: _interval < 99 ? () => setState(() => _interval++) : null,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FieldTile(
              icon: Icons.event_rounded,
              label: 'Next on',
              value: friendlyDay(_next),
              onTap: () async {
                final d = await pickDate(context, _next);
                if (d != null) setState(() => _next = d);
              },
            ),
            const SizedBox(height: 10),
            FieldTile(
              icon: Icons.event_busy_rounded,
              label: 'Ends',
              value: _end == null ? 'Never' : friendlyDay(_end!),
              trailing: _end == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Close',
                      onPressed: () => setState(() => _end = null),
                    ),
              onTap: () async {
                final d = await pickDate(context, _end ?? _next, first: _next);
                if (d != null) setState(() => _end = d);
              },
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Record automatically'),
              subtitle: Text(
                _auto
                    ? 'Added to your transactions on the day.'
                    : 'Shown as due until you record it, useful when the amount changes.',
              ),
              value: _auto,
              onChanged: (v) => setState(() => _auto = v),
            ),
            const SizedBox(height: 10),
            Text('Remind me', style: context.text.labelLarge),
            const SizedBox(height: 2),
            Text('Needs notifications to be allowed.', style: context.text.bodySmall?.copyWith(color: muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, days) in const [
                  ('No', null),
                  ('On the day', 0),
                  ('1 day before', 1),
                  ('3 days before', 3),
                  ('A week before', 7),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _remind == days,
                    onSelected: (_) => setState(() => _remind = days),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
