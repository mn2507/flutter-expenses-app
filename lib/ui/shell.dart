import 'package:animations/animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../logic/ledger.dart';
import '../logic/quick.dart';
import '../services/reminders.dart';
import '../services/quick_entry.dart';
import '../state/actions.dart';
import '../state/providers.dart';
import 'app_keys.dart';
import 'home/dashboard.dart';
import 'more/more_screen.dart';
import 'nav.dart';
import 'reports/reports_screen.dart';
import 'scan/scan_receipt.dart';
import 'split/shared_expense_form.dart';
import 'split/split_screen.dart';
import 'theme.dart';
import 'transactions/transactions_screen.dart';
import 'transactions/txn_form.dart';
import 'widgets/adaptive.dart';
import 'widgets/common.dart';

const _destinations = [
  (AppTab.home, Icons.home_outlined, Icons.home_rounded, 'Home'),
  (AppTab.transactions, Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Activity'),
  (AppTab.split, Icons.call_split_rounded, Icons.call_split_rounded, 'Split'),
  (AppTab.reports, Icons.insights_outlined, Icons.insights_rounded, 'Reports'),
  (AppTab.more, Icons.grid_view_outlined, Icons.grid_view_rounded, 'More'),
];

/// The frame around the five tabs: a bottom bar on phones, a side rail on
/// tablets, unfolded foldables and desktops.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  // Tabs are built the first time they are opened and then kept alive.
  final _visited = <AppTab>{AppTab.home};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    QuickEntry.pending.addListener(_openPendingLink);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh();
      _openPendingLink();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    QuickEntry.pending.removeListener(_openPendingLink);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  /// Work that keeps the app current: record repeating transactions that
  /// fell due, refresh exchange rates and reschedule reminders.
  Future<void> _refresh() async {
    final created = await ref.read(actionsProvider).processRecurring();
    if (created > 0) {
      toast(created == 1 ? 'Recorded 1 repeating transaction' : 'Recorded $created repeating transactions');
    }
    await ref.read(ratesProvider.notifier).refreshIfStale();
    await Reminders.sync(ref.read(settingsProvider), ref.read(recurringProvider));
    _updateWidgets();
  }

  void _updateWidgets() {
    if (!QuickEntry.supported) return;
    final settings = ref.read(settingsProvider);
    final fx = ref.read(fxProvider);
    final accounts = ref.read(accountMapProvider);
    final txns = ref.read(transactionsProvider);
    final now = DateTime.now();
    final day = totalsFor(txns, rangeFor(Period.day, now), fx, accounts).expense;
    final month = totalsFor(
      txns,
      rangeFor(Period.month, now, monthStartDay: settings.monthStartDay),
      fx,
      accounts,
    ).expense;
    String show(int v) => settings.hideAmounts ? hiddenAmount : formatMoney(v, fx.base);
    final categories = ref.read(categoryMapProvider);
    QuickEntry.updateWidgets(
      today: show(day),
      month: show(month),
      zero: show(0),
      day: now,
      repeats: [
        for (final t in ref.read(repeatSuggestionsProvider).take(QuickEntry.widgetRepeats))
          (
            id: t.id,
            name: repeatName(t, categories),
            amount: settings.hideAmounts ? hiddenAmount : formatMoney(t.amount, t.currency),
          ),
      ],
    );
  }

  /// Opens what a widget, quick settings tile or app icon shortcut asked for.
  void _openPendingLink() {
    final link = QuickEntry.pending.value;
    if (link == null || !mounted) return;
    QuickEntry.pending.value = null;
    // The navigator is not ready while this screen is still being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open(link);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The purchase last recorded again from a widget, and when.
  (String, DateTime)? _lastRepeat;

  Future<void> _open(QuickLink link) async {
    switch (link.kind) {
      case QuickKind.expense:
        _addThenLeave(TxType.expense);
      case QuickKind.income:
        _addThenLeave(TxType.income);
      case QuickKind.transfer:
        _addThenLeave(TxType.transfer);
      case QuickKind.scan:
        startScanFlow(context, ref);
      case QuickKind.split:
        openSharedExpenseForm(context);
      case QuickKind.repeat:
        final source = ref.read(transactionsProvider).where((t) => t.id == link.id).firstOrNull;
        if (source == null) {
          // The purchase was deleted after the widget last refreshed.
          _addThenLeave(TxType.expense);
          return;
        }
        // A second tap while the app was still opening must not add it twice.
        final now = DateTime.now();
        final last = _lastRepeat;
        final what = '${source.categoryId}|${source.amount}|${source.payee}';
        if (last != null && last.$1 == what && now.difference(last.$2) < const Duration(seconds: 3)) return;
        _lastRepeat = (what, now);

        final actions = ref.read(actionsProvider);
        final txn = await actions.repeatTxn(source);
        if (!mounted) return;
        final message = savedMessage(ref, txn);
        if (!await QuickEntry.leave(message)) {
          toast(message, actionLabel: 'Undo', onAction: () => actions.deleteTxn(txn));
        }
    }
  }

  /// Opens the add screen for a quick entry. Once the entry is saved the app
  /// steps aside, where the device allows it, so the user is back where they
  /// came from.
  Future<void> _addThenLeave(TxType type) async {
    final txn = await openTxnForm(context, type: type);
    if (txn != null && mounted) await QuickEntry.leave(savedMessage(ref, txn));
  }

  Widget _screen(AppTab tab) => switch (tab) {
    AppTab.home => const Dashboard(),
    AppTab.transactions => const TransactionsScreen(),
    AppTab.split => const SplitScreen(),
    AppTab.reports => const ReportsScreen(),
    AppTab.more => const MoreScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(tabProvider);
    _visited.add(tab);
    ref.listen(transactionsProvider, (_, _) => _updateWidgets());
    ref.listen(settingsProvider.select((s) => s.hideAmounts), (_, _) => _updateWidgets());

    final onSplit = tab == AppTab.split;
    void select(int i) {
      tapFeedback(ref);
      ref.read(tabProvider.notifier).go(_destinations[i].$1);
    }

    final body = _FadeIndexedStack(
      index: tab.index,
      children: [for (final t in AppTab.values) _visited.contains(t) ? _screen(t) : const SizedBox.shrink()],
    );

    final Widget content;
    if (isCompact(context)) {
      content = Scaffold(
        body: body,
        // The add button grows into the form it opens.
        floatingActionButton: OpenContainer<void>(
          useRootNavigator: true,
          transitionType: ContainerTransitionType.fadeThrough,
          transitionDuration: const Duration(milliseconds: 420),
          closedElevation: 6,
          openElevation: 0,
          closedColor: context.scheme.primaryContainer,
          openColor: context.scheme.surface,
          middleColor: context.scheme.surface,
          closedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          closedBuilder: (context, open) => Tooltip(
            message: onSplit ? 'Add a shared bill' : 'Add a transaction',
            child: SizedBox(
              width: 60,
              height: 60,
              child: Icon(
                onSplit ? Icons.call_split_rounded : Icons.add_rounded,
                color: context.scheme.onPrimaryContainer,
                size: 28,
              ),
            ),
          ),
          openBuilder: (context, close) => onSplit ? const SharedExpenseForm() : const TxnForm(),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab.index,
          onDestinationSelected: select,
          destinations: [
            for (final (_, icon, selected, label) in _destinations)
              NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
          ],
        ),
      );
    } else {
      final extended = MediaQuery.sizeOf(context).width >= 1240;
      void add() => onSplit ? openSharedExpenseForm(context) : openTxnForm(context);
      content = Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                extended: extended,
                selectedIndex: tab.index,
                onDestinationSelected: select,
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: extended
                      ? FloatingActionButton.extended(
                          heroTag: 'rail-add',
                          elevation: 0,
                          onPressed: add,
                          icon: const Icon(Icons.add_rounded),
                          label: Text(onSplit ? 'Add bill' : 'Add'),
                        )
                      : FloatingActionButton(
                          heroTag: 'rail-add',
                          elevation: 0,
                          tooltip: onSplit ? 'Add a shared bill' : 'Add a transaction',
                          onPressed: add,
                          child: const Icon(Icons.add_rounded),
                        ),
                ),
                destinations: [
                  for (final (_, icon, selected, label) in _destinations)
                    NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }

    // Back returns to Home before it leaves the app.
    return PopScope(
      canPop: tab == AppTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(tabProvider.notifier).go(AppTab.home);
      },
      child: content,
    );
  }
}

/// Keeps every tab alive and fades the newly chosen one in.
class _FadeIndexedStack extends StatefulWidget {
  const _FadeIndexedStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<_FadeIndexedStack> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);
  late final _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: ScaleTransition(
      scale: Tween(begin: 0.985, end: 1.0).animate(_curve),
      child: IndexedStack(index: widget.index, children: widget.children),
    ),
  );
}
