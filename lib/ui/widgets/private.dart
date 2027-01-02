import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../services/app_lock.dart';
import '../../state/providers.dart';

/// Whether the user chose to see income on screens where it is otherwise shown
/// as dots. Over once the app is out of view.
final incomeShownProvider = NotifierProvider<IncomeShown, bool>(IncomeShown.new);

class IncomeShown extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool shown) => state = shown;
}

/// How a screen keeps what the user chose to keep private out of screenshots.
typedef Privacy = ({
  /// The whole screen can't be in screenshots.
  bool blocked,

  /// Income is shown as dots, because the rest of the screen can be.
  bool dots,

  /// A tap on income shows it, or turns it back into dots.
  bool taps,
});

/// The privacy of [screen], where [income] is whether it is about income now.
/// Android blocks screenshots of a whole window only, so a screen with both
/// spending and income can't block just a part.
Privacy privacyOf(WidgetRef ref, PrivateScreen screen, {bool income = false}) {
  final private = ref.watch(settingsProvider.select((s) => s.privateScreens));
  final shown = ref.watch(incomeShownProvider);
  if (!AppLock.blocksScreenshots) return (blocked: false, dots: false, taps: false);
  final mixed = private.contains(PrivateScreen.income) && !income && !private.contains(screen);
  return (
    blocked: private.contains(screen) || (private.contains(PrivateScreen.income) && income) || (mixed && shown),
    dots: mixed && !shown,
    taps: mixed,
  );
}

/// Blocks screenshots while [child] is on the screen, if the user wants
/// [screen] private.
class PrivateArea extends ConsumerStatefulWidget {
  const PrivateArea(this.screen, {super.key, this.income = false, required this.child});

  final PrivateScreen screen;

  /// Whether what it shows now is income.
  final bool income;
  final Widget child;

  /// For a page opened from within one, such as a photo.
  static bool isBlocked(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PrivacyScope>()?.privacy.blocked ?? false;

  static Privacy? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_PrivacyScope>()?.privacy;

  @override
  ConsumerState<PrivateArea> createState() => _PrivateAreaState();
}

class _PrivateAreaState extends ConsumerState<PrivateArea> {
  @override
  void dispose() {
    _Screenshots.block(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final privacy = privacyOf(ref, widget.screen, income: widget.income);
    // Off while another page or tab is in front.
    _Screenshots.block(this, privacy.blocked && TickerMode.valuesOf(context).enabled);
    return _PrivacyScope(privacy: privacy, child: widget.child);
  }
}

class _PrivacyScope extends InheritedWidget {
  const _PrivacyScope({required this.privacy, required super.child});

  final Privacy privacy;

  @override
  bool updateShouldNotify(_PrivacyScope old) => privacy != old.privacy;
}

/// Blocks screenshots while anything private is on the screen.
abstract final class _Screenshots {
  static final _private = <Object>{};
  static bool _blocked = false;

  static void block(Object part, bool on) {
    if (on) {
      _private.add(part);
      _apply();
    } else if (_private.remove(part)) {
      // Not before the next screen has taken its place.
      WidgetsBinding.instance.addPostFrameCallback((_) => _apply());
    }
  }

  static void _apply() {
    if (_blocked == _private.isNotEmpty) return;
    _blocked = !_blocked;
    AppLock.setPrivate(_blocked);
  }
}

extension KeepPrivate on Widget {
  Widget private(PrivateScreen screen, {bool income = false}) => PrivateArea(screen, income: income, child: this);
}
