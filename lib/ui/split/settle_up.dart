import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';
import '../widgets/private.dart';
import 'split_widgets.dart';

/// A payment that would settle a debt, in the group it belongs to.
class _Suggestion {
  const _Suggestion(this.debt, this.groupId);

  final Debt debt;
  final String? groupId;
}

/// Lets the user record a payment. With [friendId] it lists what stands
/// between me and that friend; with [groupId] every open debt in the group.
Future<void> openSettleUp(BuildContext context, WidgetRef ref, {String? friendId, String? groupId}) async {
  final me = ref.read(meProvider).id;
  final suggestions = <_Suggestion>[];
  if (groupId != null) {
    final group = ref.read(groupMapProvider)[groupId];
    final debts = groupDebts(ref.read(groupExpensesProvider(groupId)), simplify: group?.simplifyDebts ?? true);
    // My own debts first.
    debts.sort((a, b) {
      final am = a.from == me || a.to == me ? 0 : 1;
      final bm = b.from == me || b.to == me ? 0 : 1;
      return am != bm ? am - bm : b.amount.compareTo(a.amount);
    });
    suggestions.addAll(debts.map((d) => _Suggestion(d, groupId)));
  } else if (friendId != null) {
    for (final line in ref.read(friendBalancesProvider)[friendId] ?? const <BalanceLine>[]) {
      suggestions.add(
        _Suggestion(
          line.amount > 0
              ? Debt(friendId, me, line.amount, line.currency)
              : Debt(me, friendId, -line.amount, line.currency),
          line.groupId,
        ),
      );
    }
  }

  if (suggestions.isEmpty) {
    toast('Nothing to settle. Everyone is square.');
    return;
  }
  if (suggestions.length == 1) {
    await openModal<void>(context, _PaymentForm(suggestion: suggestions.single), maxWidth: 480);
    return;
  }
  final picked = await openSheet<_Suggestion>(
    context,
    (context) => Consumer(
      builder: (context, ref, _) {
        final people = ref.watch(personMapProvider);
        final groups = ref.watch(groupMapProvider);
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Which balance?', style: context.text.titleLarge),
            ),
            for (final s in suggestions)
              ListTile(
                leading: PersonAvatar(people[s.debt.from == me ? s.debt.to : s.debt.from]),
                title: Text(
                  '${shortName(people, s.debt.from)} ${s.debt.from == me ? 'pay' : 'pays'} ${shortName(people, s.debt.to)}',
                ),
                subtitle: Text(groups[s.groupId]?.name ?? 'Outside groups'),
                trailing: MoneyText(
                  s.debt.amount,
                  s.debt.currency,
                  style: context.text.titleMedium,
                  color: s.debt.to == me
                      ? context.colors.income
                      : s.debt.from == me
                      ? context.colors.expense
                      : null,
                ),
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        );
      },
    ),
  );
  if (picked == null || !context.mounted) return;
  await openModal<void>(context, _PaymentForm(suggestion: picked), maxWidth: 480);
}

/// Opens the payment form for one known debt.
Future<void> openPayment(BuildContext context, Debt debt, {String? groupId}) =>
    openModal<void>(context, _PaymentForm(suggestion: _Suggestion(debt, groupId)), maxWidth: 480);

class _PaymentForm extends ConsumerStatefulWidget {
  const _PaymentForm({required this.suggestion});

  final _Suggestion suggestion;

  @override
  ConsumerState<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends ConsumerState<_PaymentForm> {
  late final _amount = TextEditingController(
    text: plainAmount(widget.suggestion.debt.amount, widget.suggestion.debt.currency),
  );
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  String? _accountId;
  bool _saving = false;

  Debt get _debt => widget.suggestion.debt;

  @override
  void initState() {
    super.initState();
    final me = ref.read(meProvider).id;
    if (_debt.from == me || _debt.to == me) {
      final id = ref.read(settingsProvider).defaultAccountId;
      _accountId = ref.read(accountMapProvider).containsKey(id) ? id : null;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseMoney(_amount.text, _debt.currency) ?? 0;
    if (amount <= 0) {
      toast('Enter the amount that was paid.');
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    await ref
        .read(actionsProvider)
        .settleUp(
          from: _debt.from,
          to: _debt.to,
          amount: amount,
          currency: _debt.currency,
          groupId: widget.suggestion.groupId,
          date: _date,
          myAccountId: _accountId,
          note: _note.text.trim(),
        );
    tapFeedback(ref);
    if (!mounted) return;
    Navigator.pop(context);
    toast(amount >= _debt.amount ? 'All settled up' : 'Payment recorded');
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(personMapProvider);
    final me = ref.watch(meProvider).id;
    final involved = _debt.from == me || _debt.to == me;
    final account = ref.watch(accountMapProvider)[_accountId];
    final symbol = formatMoney(0, _debt.currency).replaceAll(RegExp(r'[\d.,\s]'), '');

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Settle up'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Column(
                  children: [
                    PersonAvatar(people[_debt.from], size: 64),
                    const SizedBox(height: 6),
                    Text(shortName(people, _debt.from), style: context.text.titleSmall),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Icon(Icons.arrow_forward_rounded, size: 32, color: context.colors.income),
                ),
                Column(
                  children: [
                    PersonAvatar(people[_debt.to], size: 64),
                    const SizedBox(height: 6),
                    Text(shortName(people, _debt.to), style: context.text.titleSmall),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _amount,
              autofocus: true,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: context.text.displaySmall?.copyWith(fontFeatures: tabularFigures),
              decoration: InputDecoration(prefixText: '$symbol '),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'Full balance: ${formatMoney(_debt.amount, _debt.currency)}',
                style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 20),
            FieldTile(
              icon: Icons.event_rounded,
              label: 'Date',
              value: friendlyDay(_date),
              onTap: () async {
                final d = await pickDate(context, _date, last: DateTime.now().add(const Duration(days: 1)));
                if (d != null) setState(() => _date = d);
              },
            ),
            if (involved) ...[
              const SizedBox(height: 10),
              FieldTile(
                icon: Icons.account_balance_wallet_rounded,
                label: _debt.from == me ? 'Paid from' : 'Received in',
                value: account?.name ?? 'Do not record in my accounts',
                leading: account == null
                    ? null
                    : IconBadge(icon: iconFor(account.icon), color: Color(account.color), size: 34),
                onTap: () async {
                  final a = await pickAccount(context, ref, selected: _accountId);
                  if (a != null) setState(() => _accountId = a.id);
                },
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Note, for example "bank transfer"',
                prefixIcon: Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Record payment'),
              ),
            ),
          ],
        ),
      ),
    ).private(PrivateScreen.friends);
  }
}
