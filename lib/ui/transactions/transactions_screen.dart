import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../services/backup.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../more/accounts.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/files.dart';
import '../widgets/period_bar.dart';
import '../widgets/private.dart';
import '../widgets/swipe.dart';
import 'filter_sheet.dart';
import 'txn_detail.dart';
import 'txn_form.dart';
import 'txn_tile.dart';

/// Everything recorded, by day, with search and filters. Opened to search, or
/// for one account, category or budget. On wide screens the chosen entry of a
/// search opens beside the list.
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({
    super.key,
    this.initialFilter,
    this.initialPeriod,
    this.title,
    this.account,
    this.search = false,
  });

  /// Used when this screen is opened as a page for one account or category.
  final TxFilter? initialFilter;
  final PeriodSelection? initialPeriod;
  final String? title;

  /// The account this list is about, which can then be edited from here.
  final Account? account;

  /// Look through all dates, ready to type.
  final bool search;

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  late PeriodSelection _period =
      widget.initialPeriod ?? PeriodSelection(widget.search ? Period.all : Period.month, DateTime.now());
  late TxFilter _filter = widget.initialFilter ?? const TxFilter();
  final _search = TextEditingController();
  late bool _searching = widget.search;
  final Set<String> _selected = {};
  String? _detailId;

  /// Keeps the list where it was when a second pane comes or goes.
  final _list = GlobalKey();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(Txn t) {
    if (_selected.isNotEmpty) {
      _toggle(t);
    } else if (hasTwoPanes(context) && widget.title == null) {
      setState(() => _detailId = t.id);
    } else {
      openTxn(context, t);
    }
  }

  void _toggle(Txn t) {
    tapFeedback(ref);
    setState(() => _selected.contains(t.id) ? _selected.remove(t.id) : _selected.add(t.id));
  }

  Future<void> _deleteSelected(List<Txn> shown) async {
    final picked = [
      for (final t in shown)
        if (_selected.contains(t.id)) t,
    ];
    final own = [
      for (final t in picked)
        if (t.sharedExpenseId == null) t,
    ];
    if (own.isEmpty) {
      toast('Entries from shared bills are removed by deleting the bill.');
      return;
    }
    final ok = await confirm(
      context,
      title: 'Delete ${own.length} ${own.length == 1 ? 'transaction' : 'transactions'}?',
      message: own.length < picked.length ? 'Entries that belong to shared bills are kept.' : null,
    );
    if (!ok) return;
    await ref.read(actionsProvider).deleteTxns(own);
    setState(_selected.clear);
    toast('Deleted ${own.length}');
  }

  Future<void> _editAccount() async {
    final id = widget.account!.id;
    await openAccountForm(context, existing: ref.read(accountMapProvider)[id]);
    // Nothing is left to show once the account is deleted.
    if (mounted && !ref.read(accountMapProvider).containsKey(id)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final categories = ref.watch(categoryMapProvider);
    final accounts = ref.watch(accountMapProvider);
    final fx = ref.watch(fxProvider);
    final all = ref.watch(sortedTxnsProvider);

    // A search looks through every date; otherwise the period applies.
    final searchingText = _filter.query.isNotEmpty;
    final range = _period.range(settings);
    final texts = searchingText ? ref.watch(searchTextsProvider) : const <String, String>{};
    final shown = _filter.pick(
      searchingText ? all : all.where((t) => range.contains(t.date)),
      categories,
      (t) => texts[t.id]!,
    );

    // Rows: a header for each day followed by that day's transactions.
    final rows = <Object>[];
    final dayNet = <DateTime, int>{};
    final withIncome = <DateTime>{};
    var income = 0;
    var expense = 0;
    var day = DateTime(0);
    for (final t in shown) {
      final d = dayOf(t.date);
      if (d != day) {
        day = d;
        rows.add(d);
        dayNet[d] = 0;
      }
      rows.add(t);
      if (!countsInReports(t)) continue;
      final v = fx.txnBase(t, accounts);
      if (t.type == TxType.income) {
        income += v;
        withIncome.add(d);
        dayNet[d] = dayNet[d]! + v;
      } else {
        expense += v;
        dayNet[d] = dayNet[d]! - v;
      }
    }

    final selecting = _selected.isNotEmpty;
    final muted = context.scheme.onSurfaceVariant;

    final appBar = selecting
        ? AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              tooltip: 'Close',
              onPressed: () => setState(_selected.clear),
            ),
            title: Text('${_selected.length} selected'),
            actions: [
              IconButton(
                tooltip: 'Select all',
                icon: const Icon(Icons.select_all_rounded),
                onPressed: () => setState(() => _selected.addAll(shown.map((t) => t.id))),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => _deleteSelected(shown),
              ),
            ],
          )
        : AppBar(
            title: _searching
                ? TextField(
                    controller: _search,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search everything',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                    onChanged: (v) => setState(() => _filter = _filter.copyWith(query: v.trim())),
                  )
                : Text(ref.watch(accountMapProvider)[widget.account?.id]?.name ?? widget.title ?? 'Everything'),
            actions: [
              IconButton(
                tooltip: _searching ? 'Close search' : 'Search',
                icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) {
                    _search.clear();
                    _filter = _filter.copyWith(query: '');
                  }
                }),
              ),
              IconButton(
                tooltip: 'Filter',
                icon: Badge(
                  isLabelVisible: _filter.count > 0,
                  label: Text('${_filter.count}'),
                  child: const Icon(Icons.tune_rounded),
                ),
                onPressed: () async {
                  final f = await openFilterSheet(context, _filter);
                  if (f != null) setState(() => _filter = f);
                },
              ),
              if (widget.account != null)
                IconButton(
                  tooltip: 'Edit account or correct its balance',
                  icon: const Icon(Icons.edit_rounded),
                  onPressed: _editAccount,
                ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (shown.isEmpty) {
                    toast('Nothing to export.');
                    return;
                  }
                  final file = ref.read(backupProvider).transactionsCsv(shown);
                  await shareBytes(
                    'transactions-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv',
                    'text/csv',
                    file,
                  );
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'export', child: Text('Export these as spreadsheet')),
                ],
              ),
            ],
          );

    final list = Scaffold(
      key: _list,
      appBar: appBar,
      body: SwipeSteps(
        onPrevious: _period.canStep && !searchingText ? () => setState(() => _period = _period.shifted(-1)) : null,
        onNext: _period.canStep && !searchingText ? () => setState(() => _period = _period.shifted(1)) : null,
        child: Column(
          children: [
            if (searchingText)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
                child: Row(
                  children: [
                    Expanded(child: Text('${shown.length} found', style: context.text.titleSmall)),
                    if (income > 0)
                      MoneyText(
                        income,
                        fx.base,
                        sign: true,
                        income: true,
                        taps: true,
                        color: context.colors.income,
                        style: context.text.titleSmall,
                      ),
                    if (income > 0 && expense > 0) const SizedBox(width: 12),
                    if (expense > 0) MoneyText(expense, fx.base, style: context.text.titleSmall),
                  ],
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: PeriodBar(value: _period, onChanged: (p) => setState(() => _period = p)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  radius: 20,
                  child: Row(
                    children: [
                      _Stat('Income', income, context.colors.income, fx.base, income: true),
                      _Stat('Spent', expense, context.colors.expense, fx.base),
                      _Stat('Net', income - expense, null, fx.base, sign: true, income: income > 0),
                    ],
                  ),
                ),
              ),
            ],
            Expanded(
              child: FollowSwipe(
                child: rows.isEmpty
                    ? EmptyState(
                        icon: _filter.isEmpty ? Icons.receipt_long_rounded : Icons.search_off_rounded,
                        title: _filter.isEmpty ? 'Nothing here yet' : 'No matches',
                        message: _filter.isEmpty
                            ? 'What you add in this period shows up here.'
                            : 'Try another search or clear the filters.',
                        actionLabel: _filter.isEmpty ? 'Add' : null,
                        onAction: () => openTxnForm(context, accountId: widget.initialFilter?.accountIds.firstOrNull),
                      )
                    : ListView.builder(
                        // Another period starts at its top.
                        key: ValueKey(range.start),
                        padding: EdgeInsets.fromLTRB(8, 0, 8, MediaQuery.paddingOf(context).bottom + 24),
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final row = rows[i];
                          if (row is DateTime) {
                            // As on Home, only money that came in has a sign.
                            final net = dayNet[row]!;
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      friendlyDay(row),
                                      style: context.text.labelLarge?.copyWith(color: muted),
                                    ),
                                  ),
                                  if (net != 0)
                                    MoneyText(
                                      net.abs(),
                                      fx.base,
                                      sign: net > 0,
                                      income: withIncome.contains(row),
                                      color: net > 0 ? context.colors.income : muted,
                                      style: context.text.labelMedium,
                                    ),
                                ],
                              ),
                            );
                          }
                          final t = row as Txn;
                          return TxnTile(
                            t,
                            checked: _selected.contains(t.id),
                            selected: !selecting && t.id == _detailId,
                            onTap: () => _open(t),
                            onLongPress: () => _toggle(t),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    ).private(PrivateScreen.entries, income: setEquals(_filter.types, const {TxType.income}));

    if (!hasTwoPanes(context) || widget.title != null) return list;
    final exists = _detailId != null && all.any((t) => t.id == _detailId);
    return TwoPane(
      list: list,
      detail: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: exists
            ? TxnDetail(key: ValueKey(_detailId), txnId: _detailId!, inPane: true)
            : const Scaffold(
                body: EmptyState(
                  icon: Icons.touch_app_rounded,
                  title: 'Choose an entry',
                  message: 'Its details show here.',
                ),
              ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color, this.currency, {this.sign = false, this.income = false});

  final String label;
  final int value;
  final Color? color;
  final String currency;
  final bool sign;
  final bool income;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.labelSmall?.copyWith(color: context.scheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        MoneyText(
          value,
          currency,
          color: color,
          sign: sign,
          income: income,
          taps: income,
          compact: true,
          animate: true,
          style: context.text.titleSmall,
        ),
      ],
    ),
  );
}
