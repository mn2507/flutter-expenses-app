import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../logic/ledger.dart';
import '../logic/quick.dart';
import '../services/reminders.dart';
import '../services/quick_entry.dart';
import '../services/sync/sync.dart';
import '../state/actions.dart';
import '../state/providers.dart';
import 'app_keys.dart';
import 'home/home_screen.dart';
import 'lock_gate.dart';
import 'more/budgets.dart';
import 'nav.dart';
import 'scan/scan_receipt.dart';
import 'sea/whale.dart';
import 'split/split_screen.dart';
import 'theme.dart';
import 'transactions/speak.dart';
import 'transactions/transactions_screen.dart';
import 'transactions/txn_form.dart';
import 'wallet/wallet_screen.dart';
import 'widgets/adaptive.dart';
import 'widgets/arrival.dart';
import 'widgets/common.dart';
import 'widgets/routes.dart';

const _destinations = [
  (AppTab.home, Icons.home_outlined, Icons.home_rounded, 'Home'),
  (AppTab.friends, Icons.people_outline_rounded, Icons.people_rounded, 'Friends'),
  (AppTab.wallet, Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, 'Wallet'),
];

/// How wide Add and Scan are on the rail where it shows names.
const _railButtonWidth = 188.0;

/// The frame around the three tabs and the Add button: a bar at the bottom on
/// phones, a rail at the side on tablets, unfolded foldables and desktops.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  /// Keeps the tabs as they are when the bar turns into a rail, such as when a
  /// phone is unfolded.
  final _tabs = GlobalKey();

  // The other tabs are built in quiet moments after Home, so that opening one
  // for the first time doesn't stutter, and then kept alive.
  final _visited = <AppTab>{AppTab.home};

  /// Whether the add screen is being drawn once behind Home, unseen, so that
  /// opening it for the first time is as quick as every time after.
  bool _rehearsing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    QuickEntry.pending.addListener(_openPendingLink);
    onAppUnlocked = _openPendingLink;
    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh();
      _openPendingLink();
      _prepareTabs();
    });
  }

  Future<void> _prepareTabs() async {
    for (final tab in AppTab.values) {
      await SchedulerBinding.instance.scheduleTask(() {
        if (mounted && !_visited.contains(tab)) setState(() => _visited.add(tab));
      }, Priority.idle);
    }
    await SchedulerBinding.instance.scheduleTask(() {
      if (mounted) setState(() => _rehearsing = true);
    }, Priority.idle);
    await SchedulerBinding.instance.endOfFrame;
    if (mounted) setState(() => _rehearsing = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    QuickEntry.pending.removeListener(_openPendingLink);
    onAppUnlocked = null;
    HardwareKeyboard.instance.removeHandler(_onKey);
    _widgetsTimer?.cancel();
    super.dispose();
  }

  /// With a keyboard, N adds and / searches, when no page or text field is open.
  bool _onKey(KeyEvent event) {
    if (appLocked || event is! KeyDownEvent || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) return false;
    switch (event.character) {
      case 'n' || 'N':
        openTxnForm(context, split: ref.read(tabProvider) == AppTab.friends);
      case '/':
        openPage<void>(context, const TransactionsScreen(search: true));
      default:
        return false;
    }
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Another time of day has other usual purchases.
      ref.invalidate(repeatSuggestionsProvider);
      _refresh();
    }
    if (state == AppLifecycleState.hidden && (_widgetsTimer?.isActive ?? false)) _updateWidgets();
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.hidden) {
      ref.read(syncProvider.notifier).setActive(state == AppLifecycleState.resumed);
    }
  }

  /// Work that keeps the app current: bring in what was added on a widget,
  /// record repeating transactions that fell due, refresh exchange rates and
  /// reschedule reminders.
  Future<void> _refresh() async {
    await QuickEntry.takeEntries(ref.read(actionsProvider).importWidgetEntries);
    if (!mounted) return;
    _updateWidgets();
    // Another device may already have recorded what fell due.
    await ref.read(syncProvider.notifier).sync().timeout(const Duration(seconds: 10), onTimeout: () {});
    if (!mounted) return;
    final created = await ref.read(actionsProvider).processRecurring();
    if (created > 0) {
      toast(created == 1 ? 'Recorded 1 repeating transaction' : 'Recorded $created repeating transactions');
    }
    await ref.read(ratesProvider.notifier).refreshIfStale();
    await Reminders.sync(ref.read(settingsProvider), ref.read(recurringProvider));
    _updateWidgets();
  }

  Timer? _widgetsTimer;

  /// Updates the widgets once what just happened on screen has come to rest.
  void _updateWidgetsSoon() {
    if (!QuickEntry.supported) return;
    _widgetsTimer?.cancel();
    _widgetsTimer = Timer(const Duration(seconds: 1), _updateWidgets);
  }

  void _updateWidgets() {
    _widgetsTimer?.cancel();
    if (!QuickEntry.supported) return;
    final settings = ref.read(settingsProvider);
    final fx = ref.read(fxProvider);
    final accounts = ref.read(accountMapProvider);
    final txns = ref.read(transactionsProvider);
    final now = DateTime.now();
    final day = totalsFor(txns, rangeFor(Period.day, now), fx, accounts).expense;
    final thisMonth = rangeFor(Period.month, now, monthStartDay: settings.monthStartDay);
    final month = totalsFor(txns, thisMonth, fx, accounts).expense;
    String show(int v) => settings.hideOutside ? hiddenAmount : formatMoney(v, fx.base);
    final categories = ref.read(categoryMapProvider);
    QuickEntry.updateWidgets(
      today: show(day),
      month: show(month),
      zero: show(0),
      day: now,
      pad: {
        ...ref.read(actionsProvider).quickPad(now: now, today: day, month: month, monthEnd: thisMonth.end),
        ...ref.read(actionsProvider).widgetFigures(now: now, budgets: ref.read(budgetStatusesProvider)),
      },
      alerts: ref.read(actionsProvider).alertConfig(),
      repeats: [
        for (final t in ref.read(widgetRepeatsProvider).take(QuickEntry.widgetRepeats))
          (
            id: t.id,
            name: repeatName(t, categories, hidden: settings.hideOutside),
            amount: settings.hideOutside ? hiddenAmount : formatMoney(t.amount, t.currency),
          ),
      ],
    );
  }

  /// Opens what a widget, quick settings tile or app icon shortcut asked for.
  /// With the app lock on that waits for the user to unlock: another app can
  /// send a link too, and some add an entry or start listening on their own.
  void _openPendingLink() {
    final link = QuickEntry.pending.value;
    if (link == null || appLocked || !mounted) return;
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
        _addThenLeave(TxType.expense, link: link);
      case QuickKind.income:
        _addThenLeave(TxType.income, link: link);
      case QuickKind.transfer:
        _addThenLeave(TxType.transfer);
      case QuickKind.scan:
        startScanFlow(context, ref);
      case QuickKind.shared:
        final pictures = await QuickEntry.takeShared();
        if (pictures.isEmpty || !mounted) return;
        final saved = await startScanFlow(context, ref, pictures: pictures);
        if (saved != null) await QuickEntry.leave(saved);
      case QuickKind.split:
        _addThenLeave(TxType.expense, split: true);
      case QuickKind.speak:
        addBySpeaking(context, ref);
      case QuickKind.home || QuickKind.wallet:
        ref.read(tabProvider.notifier).go(link.kind == QuickKind.home ? AppTab.home : AppTab.wallet);
      case QuickKind.edit:
        // It may only just have been saved on the widget.
        await QuickEntry.takeEntries(ref.read(actionsProvider).importWidgetEntries);
        final txn = ref.read(transactionsProvider).where((t) => t.id == link.id).firstOrNull;
        if (txn == null || !mounted) return;
        openTxnForm(context, existing: txn, hold: ref.read(categoryMapProvider)[txn.categoryId]);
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
  Future<void> _addThenLeave(TxType type, {bool split = false, QuickLink? link}) async {
    final saved = await openTxnForm(
      context,
      type: type,
      split: split,
      amount: link?.amount,
      found: link?.found == null ? null : ref.read(actionsProvider).completed(link!.found!),
      hold: ref.read(categoryMapProvider)[link?.category],
      items: [for (final name in link?.items ?? const <String>[]) LineItem(name: name, amount: 0)],
    );
    if (saved != null) await QuickEntry.leave(saved);
  }

  Widget _screen(AppTab tab) => switch (tab) {
    AppTab.home => const HomeScreen(),
    AppTab.friends => const SplitScreen(),
    AppTab.wallet => const WalletScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(tabProvider);
    _visited.add(tab);
    ref.listen(transactionsProvider, (_, _) => _updateWidgetsSoon());
    ref.listen(categoriesProvider, (_, _) => _updateWidgetsSoon());
    ref.listen(accountsProvider, (_, _) => _updateWidgetsSoon());
    ref.listen(budgetsProvider, (_, _) => _updateWidgetsSoon());
    ref.listen(recurringProvider, (_, _) => _updateWidgetsSoon());
    ref.listen(
      settingsProvider.select(
        (s) => (s.hideOutside, s.defaultAccountId, s.baseCurrency, s.monthStartDay, s.privateScreens),
      ),
      (_, _) => _updateWidgetsSoon(),
    );

    void select(int i) {
      tapFeedback(ref);
      ref.read(tabProvider.notifier).go(_destinations[i].$1);
    }

    final body = _TabStack(
      key: _tabs,
      index: tab.index,
      children: [
        for (final t in AppTab.values)
          // What moves when a tab appears waits until it is seen.
          _visited.contains(t) ? TickerMode(enabled: t == tab, child: _screen(t)) : const SizedBox.shrink(),
      ],
    );
    // Adding from the Friends tab starts by asking who shares the cost.
    final split = tab == AppTab.friends;

    // On a small foldable held like a book, a rail would leave too little of
    // the left page.
    final hinge = verticalHingeOf(context);
    final Widget content;
    if (isCompact(context) || (hinge != null && hinge.left < 400)) {
      content = Scaffold(
        // The page ends where the bar does, except under the wave that lifts
        // the Add button: that one rises over the page.
        extendBody: true,
        body: Builder(
          builder: (context) => Padding(
            padding: EdgeInsets.only(bottom: math.max(0, MediaQuery.paddingOf(context).bottom - _BottomBar.crest)),
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _rehearsing
                      ? const ExcludeSemantics(
                          child: ExcludeFocus(child: TickerMode(enabled: false, child: TxnForm())),
                        )
                      : const SizedBox.shrink(),
                  body,
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: _BottomBar(selected: tab.index, onSelect: select, split: split),
      );
    } else {
      final extended = MediaQuery.sizeOf(context).width >= 1240;
      // Without the logo everything fits beside a phone held sideways, and above
      // the fold of one that stands on a table.
      final tight = isShort(context) || tableFoldOf(context) != null;
      void add() => openTxnForm(context, split: split);
      content = Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                extended: extended,
                scrollable: tight,
                minExtendedWidth: 220,
                minWidth: 88,
                selectedIndex: tab.index,
                onDestinationSelected: select,
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                leading: Padding(
                  padding: EdgeInsets.symmetric(vertical: tight ? 4 : 16),
                  child: Column(
                    children: [
                      if (!tight) ...[_Logo(name: extended), const SizedBox(height: 20)],
                      extended
                          ? SizedBox(
                              width: _railButtonWidth,
                              child: FloatingActionButton.extended(
                                heroTag: 'rail-add',
                                onPressed: add,
                                tooltip: 'Add (N)',
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('Add'),
                              ),
                            )
                          : FloatingActionButton(
                              heroTag: 'rail-add',
                              tooltip: 'Add',
                              onPressed: add,
                              child: const Icon(Icons.add_rounded, size: 28),
                            ),
                      SizedBox(height: tight ? 8 : 12),
                      _ScanButton(wide: extended),
                    ],
                  ),
                ),
                destinations: [
                  for (final (_, icon, selected, label) in _destinations)
                    NavigationRailDestination(
                      icon: Icon(icon),
                      selectedIcon: Icon(selected),
                      label: Text(label),
                      padding: EdgeInsets.symmetric(vertical: tight ? 0 : 4),
                    ),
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
      child: WindowSized(child: content),
    );
  }
}

/// The tabs with Add raised in the middle, where either thumb reaches it, on a
/// wave in the bar's edge. Scan at the end evens out the two sides.
class _BottomBar extends ConsumerWidget {
  const _BottomBar({required this.selected, required this.onSelect, required this.split});

  final int selected;
  final ValueChanged<int> onSelect;
  final bool split;

  /// How far the wave rises above the rest of the bar.
  static const crest = 16.0;

  /// Where each tab stands among the five places of the bar.
  static const _places = [0, 1, 3];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    Widget tab(int i) {
      final (_, icon, selectedIcon, label) = _destinations[i];
      return Expanded(
        child: _BarItem(
          icon: i == selected ? selectedIcon : icon,
          label: label,
          selected: i == selected,
          onTap: () => onSelect(i),
        ),
      );
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: CustomPaint(
        painter: _WavePainter(
          color: context.scheme.surfaceContainerLow,
          line: context.scheme.outlineVariant,
          center: _width(context) / 2,
        ),
        child: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topLeft,
            heightFactor: 1,
            child: SizedBox(
              width: _width(context),
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, crest + 6, 4, 6),
                    child: Stack(
                      children: [
                        // One mark that swims from tab to tab.
                        Positioned.fill(
                          child: AnimatedAlign(
                            duration: const Duration(milliseconds: 420),
                            curve: Curves.easeOutBack,
                            alignment: Alignment(_places[selected] / 2 - 1, -1),
                            child: FractionallySizedBox(
                              widthFactor: 1 / 5,
                              child: Center(
                                heightFactor: 1,
                                child: Container(
                                  margin: const EdgeInsets.only(top: 3),
                                  width: 54,
                                  height: 30,
                                  decoration: ShapeDecoration(
                                    color: context.scheme.primaryContainer,
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            tab(0),
                            tab(1),
                            const Expanded(child: SizedBox.shrink()),
                            tab(2),
                            Expanded(
                              child: Tooltip(
                                message: 'Scan a receipt',
                                child: _BarItem(
                                  icon: Icons.document_scanner_outlined,
                                  label: 'Scan',
                                  onTap: () {
                                    tapFeedback(ref);
                                    startScanFlow(context, ref);
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Tooltip(
                      message: 'Add',
                      // The button grows into the screen it opens.
                      child: GrowButton(
                        color: colors.accent,
                        page: ModalPage(child: TxnForm(split: split)),
                        child: SizedBox.square(
                          dimension: 62,
                          child: Icon(Icons.add_rounded, color: colors.onAccent, size: 34),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The room for the buttons. On a foldable held like a book that is the left
  /// page, clear of the hinge.
  static double _width(BuildContext context) => verticalHingeOf(context)?.left ?? MediaQuery.sizeOf(context).width;
}

/// The bar, whose top edge swells into a wave around [center].
class _WavePainter extends CustomPainter {
  const _WavePainter({required this.color, required this.line, required this.center});

  final Color color;
  final Color line;
  final double center;

  Path _edge(Size size) => Path()
    ..moveTo(0, _BottomBar.crest)
    ..lineTo(center - 62, _BottomBar.crest)
    ..cubicTo(center - 38, _BottomBar.crest, center - 32, 0.5, center, 0.5)
    ..cubicTo(center + 32, 0.5, center + 38, _BottomBar.crest, center + 62, _BottomBar.crest)
    ..lineTo(size.width, _BottomBar.crest);

  Path _shape(Size size) => _edge(size)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(_shape(size), Paint()..color = color);
    canvas.drawPath(
      _edge(size),
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke,
    );
  }

  /// Beside the wave, a tap is meant for the page.
  @override
  bool hitTest(Offset position) => position.dy >= _BottomBar.crest || (position.dx - center).abs() < 40;

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color || old.line != line || old.center != center;
}

/// Scans a receipt from any tab, on the rail. Quieter than Add, and not in the
/// color of the chosen tab.
class _ScanButton extends ConsumerWidget {
  const _ScanButton({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = context.scheme.onSurface;
    return Tooltip(
      message: 'Scan a receipt',
      child: Material(
        color: context.scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            tapFeedback(ref);
            startScanFlow(context, ref);
          },
          child: SizedBox(
            width: wide ? _railButtonWidth : 56,
            height: 56,
            child: Flex(
              direction: wide ? Axis.horizontal : Axis.vertical,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.document_scanner_outlined, size: 24, color: color),
                SizedBox(width: wide ? 8 : 0, height: 3),
                Text(
                  'Scan',
                  style: wide
                      ? context.text.labelLarge?.copyWith(color: color, fontSize: 16)
                      : context.text.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The whale, with the app's name where there is room for it.
class _Logo extends StatelessWidget {
  const _Logo({required this.name});

  final bool name;

  @override
  Widget build(BuildContext context) {
    final dark = context.theme.brightness == Brightness.dark;
    final whale = Whale(width: 44, color: dark ? Colors.white : null, belly: dark ? const Color(0xFF15171C) : null);
    if (!name) return whale;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        whale,
        const SizedBox(width: 10),
        Text('Whalespend', style: context.text.titleLarge?.copyWith(fontSize: 20)),
      ],
    );
  }
}

class _BarItem extends StatelessWidget {
  const _BarItem({required this.icon, required this.label, this.selected = false, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? context.scheme.onSurface : context.scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 44,
        child: SizedBox(
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(height: 28, child: Icon(icon, color: color, size: 24)),
              const SizedBox(height: 3),
              Text(
                label,
                style: context.text.labelMedium?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps every tab alive and tells the newly chosen one to come in.
class _TabStack extends StatefulWidget {
  const _TabStack({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<_TabStack> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);
  late final _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_TabStack old) {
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
  Widget build(BuildContext context) => TabArrival(
    animation: _curve,
    child: IndexedStack(index: widget.index, children: widget.children),
  );
}
