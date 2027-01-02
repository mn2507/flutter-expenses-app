import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../transactions/transactions_screen.dart';
import '../transactions/txn_form.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/period_bar.dart';
import '../widgets/pickers.dart';
import '../widgets/private.dart';

/// Opens the transactions of one account.
Future<void> openAccount(BuildContext context, Account a) => openPage<void>(
  context,
  TransactionsScreen(
    title: a.name,
    account: a,
    initialFilter: TxFilter(accountIds: {a.id}),
    initialPeriod: PeriodSelection(Period.all, DateTime.now()),
  ),
);

Future<Account?> openAccountForm(BuildContext context, {Account? existing}) =>
    openModal<Account>(context, AccountForm(existing: existing), maxWidth: 520);

/// All accounts with their balances and the net worth they add up to.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = [...ref.watch(accountsProvider)]
      ..sort((a, b) {
        if (a.archived != b.archived) return a.archived ? 1 : -1;
        final c = a.order.compareTo(b.order);
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final balances = ref.watch(balancesProvider);
    final fx = ref.watch(fxProvider);
    final muted = context.scheme.onSurfaceVariant;

    var assets = 0;
    var debts = 0;
    for (final a in accounts) {
      if (a.archived || !a.includeInTotal) continue;
      final v = fx.toBase(balances[a.id] ?? 0, a.currency);
      if (v >= 0) {
        assets += v;
      } else {
        debts += v;
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'accounts-add',
        onPressed: () => openAccountForm(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add account'),
      ),
      body: accounts.isEmpty
          ? EmptyState(
              icon: Icons.account_balance_wallet_rounded,
              title: 'Add your first account',
              message: 'Cash, bank accounts, cards and e-wallets. Each keeps its own balance and currency.',
              actionLabel: 'Add account',
              onAction: () => openAccountForm(context),
            )
          : ContentWidth(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset(context)),
                children: [
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total balance', style: context.text.labelLarge?.copyWith(color: muted)),
                        MoneyText(assets + debts, fx.base, style: context.text.headlineMedium, animate: true),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('You have', style: context.text.labelSmall?.copyWith(color: muted)),
                                  MoneyText(
                                    assets,
                                    fx.base,
                                    style: context.text.titleSmall,
                                    color: context.colors.income,
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('You owe', style: context.text.labelSmall?.copyWith(color: muted)),
                                  MoneyText(
                                    -debts,
                                    fx.base,
                                    style: context.text.titleSmall,
                                    color: context.colors.expense,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final (i, a) in accounts.indexed)
                    if ([
                          if (a.type.label != a.name) a.type.label,
                          if (a.archived) 'archived',
                          if (!a.includeInTotal) 'not in the total',
                        ]
                        case final about)
                      Opacity(
                        opacity: a.archived ? 0.55 : 1,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minTileHeight: 64,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                          leading: IconBadge(icon: iconFor(a.icon), color: Color(a.color), size: 48),
                          title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          // Says nothing twice, as for an account called "Cash".
                          subtitle: about.isEmpty ? null : Text(about.join(' · ')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  MoneyText(
                                    balances[a.id] ?? 0,
                                    a.currency,
                                    style: context.text.titleSmall,
                                    color: (balances[a.id] ?? 0) < 0 ? context.colors.expense : null,
                                  ),
                                  if (a.currency != fx.base)
                                    MoneyText(
                                      fx.toBase(balances[a.id] ?? 0, a.currency),
                                      fx.base,
                                      style: context.text.labelSmall?.copyWith(color: muted),
                                    ),
                                  if (a.creditLimit != null && a.creditLimit! > 0)
                                    Text(
                                      '${formatMoney(a.creditLimit! + (balances[a.id] ?? 0), a.currency)} available',
                                      style: context.text.labelSmall?.copyWith(color: muted),
                                    ),
                                ],
                              ),
                              IconButton(
                                tooltip: 'Edit account',
                                icon: const Icon(Icons.edit_rounded, size: 20),
                                onPressed: () => openAccountForm(context, existing: a),
                              ),
                            ],
                          ),
                          onTap: () => openAccount(context, a),
                        ),
                      ).entrance(i),
                ],
              ),
            ),
    ).private(PrivateScreen.wallet);
  }
}

class AccountForm extends ConsumerStatefulWidget {
  const AccountForm({super.key, this.existing});

  final Account? existing;

  @override
  ConsumerState<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<AccountForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late final TextEditingController _balance;
  late final TextEditingController _limit;
  late AccountType _type = widget.existing?.type ?? AccountType.bank;
  late String _currency = widget.existing?.currency ?? ref.read(settingsProvider).baseCurrency;
  late Color _color = Color(widget.existing?.color ?? argb(appPalette[10]));
  late String? _icon = widget.existing?.icon;
  late bool _include = widget.existing?.includeInTotal ?? true;
  late bool _archived = widget.existing?.archived ?? false;

  @override
  void initState() {
    super.initState();
    final a = widget.existing;
    // When editing, the field shows today's balance; changing it records an
    // adjustment so history stays intact.
    final current = a == null ? null : (ref.read(balancesProvider)[a.id] ?? 0);
    _balance = TextEditingController(text: current == null ? '' : plainAmount(current, a!.currency));
    _limit = TextEditingController(text: a?.creditLimit == null ? '' : plainAmount(a!.creditLimit!, a.currency));
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _balance.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast('Give the account a name.');
      return;
    }
    final old = widget.existing;
    final typed = _balance.text.trim().isEmpty ? 0 : parseMoney(_balance.text, _currency);
    if (typed == null) {
      toast('The balance is not a number.');
      return;
    }
    final account = Account(
      id: old?.id ?? newId(),
      name: name,
      type: _type,
      currency: _currency,
      openingBalance: old?.openingBalance ?? typed,
      color: argb(_color),
      icon: _icon ?? _type.icon,
      includeInTotal: _include,
      archived: _archived,
      creditLimit: _type == AccountType.card ? parseMoney(_limit.text, _currency) : null,
      note: _note.text.trim(),
      order: old?.order ?? ref.read(accountsProvider).length,
    );
    await ref.read(accountsProvider.notifier).upsert(account);

    if (old != null) {
      final current = ref.read(balancesProvider)[old.id] ?? 0;
      final diff = typed - current;
      if (diff != 0) {
        await ref
            .read(actionsProvider)
            .saveTxn(
              Txn(
                id: newId(),
                type: diff > 0 ? TxType.income : TxType.expense,
                amount: diff.abs(),
                currency: _currency,
                accountId: account.id,
                accountAmount: diff.abs(),
                date: DateTime.now(),
                payee: 'Balance adjustment',
                excludeFromReports: true,
                createdAt: DateTime.now(),
              ),
            );
      }
    } else if (ref.read(settingsProvider).defaultAccountId == null) {
      await ref.read(settingsProvider.notifier).change((s) => s.copyWith(defaultAccountId: account.id));
    }
    if (mounted) Navigator.pop(context, account);
  }

  Future<void> _delete() async {
    final a = widget.existing!;
    final count = ref.read(transactionsProvider).where((t) => t.accountId == a.id || t.toAccountId == a.id).length;
    final ok = await confirm(
      context,
      title: 'Delete "${a.name}"?',
      message: count == 0
          ? null
          : 'Its $count transactions are deleted too. To keep them, archive the account instead.',
    );
    if (!ok) return;
    await ref.read(actionsProvider).deleteAccount(a);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.existing;
    final currency = currencyOf(_currency);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(old == null ? 'New account' : 'Edit account'),
        actions: [
          if (old != null)
            IconButton(tooltip: 'Delete account', icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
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
                    final icon = await pickIcon(context, selected: _icon ?? _type.icon, color: _color);
                    if (icon != null) setState(() => _icon = icon);
                  },
                  child: IconBadge(icon: iconFor(_icon ?? _type.icon), color: _color, size: 60),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: old == null,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name', hintText: 'Everyday account'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Type', style: context.text.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in AccountType.values)
                  ChoiceChip(
                    avatar: Icon(iconFor(t.icon), size: 18, color: _type == t ? context.scheme.onPrimary : null),
                    label: Text(t.label),
                    selected: _type == t,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FieldTile(
              icon: Icons.payments_rounded,
              label: 'Currency',
              value: '${currency.flag}  ${currency.code} · ${currency.name}',
              // Changing the currency of an account with history would
              // silently change what its transactions mean.
              trailing: old == null ? null : const Icon(Icons.lock_outline_rounded, size: 18),
              onTap: old != null
                  ? () => toast('The currency of an existing account cannot be changed.')
                  : () async {
                      final c = await pickCurrency(context, ref, selected: _currency);
                      if (c != null) setState(() => _currency = c);
                    },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balance,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(
                labelText: old == null ? 'Current balance' : 'Balance today',
                prefixText: '${currency.symbol} ',
                helperText: _type.isLiability
                    ? 'Use a negative number for what you owe, such as -250.'
                    : (old == null ? null : 'Changing this records a balance adjustment.'),
              ),
            ),
            if (_type == AccountType.card) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _limit,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Credit limit (optional)', prefixText: '${currency.symbol} '),
              ),
            ],
            const SizedBox(height: 20),
            Text('Color', style: context.text.labelLarge),
            const SizedBox(height: 10),
            ColorSwatches(selected: _color, onChanged: (c) => setState(() => _color = c)),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Count in my total'),
              value: _include,
              onChanged: (v) => setState(() => _include = v),
            ),
            if (old != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Archived'),
                subtitle: const Text('Hidden when adding transactions. History is kept.'),
                value: _archived,
                onChanged: (v) => setState(() => _archived = v),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            if (old != null) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  openTxnForm(rootNavigatorKey.currentContext!, type: TxType.transfer, accountId: old.id);
                },
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Transfer from this account'),
              ),
            ],
          ],
        ),
      ),
    ).private(PrivateScreen.wallet);
  }
}
