import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Lets a new page build before it starts to move.
///
/// The first frame of a page takes the longest. A transition that is already
/// running then skips ahead, which looks like a stutter, so this one waits
/// that frame out.
mixin _SmoothStart<T> on TransitionRoute<T> {
  @override
  Simulation? createSimulation({required bool forward}) {
    if (MediaQuery.disableAnimationsOf(navigator!.context)) return null;
    return _AfterFirstFrame(
      controller!.value,
      forward ? 1 : 0,
      forward ? transitionDuration : reverseTransitionDuration,
    );
  }
}

class _AfterFirstFrame extends Simulation {
  _AfterFirstFrame(this.from, this.to, Duration duration)
    : seconds = (to - from).abs() * duration.inMicroseconds / Duration.microsecondsPerSecond;

  final double from;
  final double to;
  final double seconds;

  /// When the second frame came, with the first one out of the way.
  double? _start;

  @override
  double x(double time) {
    if (time > 0) _start ??= time;
    final t = seconds == 0 ? 1.0 : ((time - (_start ?? time)) / seconds).clamp(0.0, 1.0);
    return from + (to - from) * t;
  }

  @override
  double dx(double time) => isDone(time) || seconds == 0 ? 0 : (to - from) / seconds;

  @override
  bool isDone(double time) => _start != null && time - _start! >= seconds;
}

/// Lays a page out at the size of the window.
///
/// Flutter doesn't resize a page that another one covers, but does tell it the
/// new size of the window when a phone is unfolded. A layout for that size in
/// the space of the old one would fail.
class WindowSized extends StatelessWidget {
  const WindowSized({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Size(:width, :height) = MediaQuery.sizeOf(context);
    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: width,
      maxWidth: width,
      minHeight: height,
      maxHeight: height,
      child: child,
    );
  }
}

/// The platform's own page transition, with a smooth start.
class SmoothPageRoute<T> extends MaterialPageRoute<T> with _SmoothStart<T> {
  SmoothPageRoute({required super.builder, super.fullscreenDialog});

  @override
  Widget buildContent(BuildContext context) => WindowSized(child: super.buildContent(context));
}

/// A bottom sheet with a smooth start, set up as `showModalBottomSheet` does.
class SmoothSheetRoute<T> extends ModalBottomSheetRoute<T> with _SmoothStart<T> {
  SmoothSheetRoute(BuildContext context, {required super.builder, required super.isScrollControlled})
    : super(
        capturedThemes: InheritedTheme.capture(from: context, to: Navigator.of(context, rootNavigator: true).context),
        barrierLabel: MaterialLocalizations.of(context).scrimLabel,
        barrierOnTapHint: MaterialLocalizations.of(context)
            .scrimOnTapHint(MaterialLocalizations.of(context).bottomSheetLabel),
        modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor ?? Colors.black54,
        constraints: const BoxConstraints(maxWidth: 640),
        useSafeArea: true,
      );
}

/// A button that grows into the page it opens, and back again.
///
/// The page is laid out at its full size once and only uncovered, never
/// scaled: drawing every letter anew at a slightly larger size in each frame
/// is what makes a phone miss frames.
class GrowButton extends StatelessWidget {
  const GrowButton({super.key, required this.color, required this.child, required this.page});

  final Color color;
  final Widget child;
  final Widget page;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.of(context, rootNavigator: true).push(
        _GrowRoute<String>(button: context.findRenderObject()! as RenderBox, color: color, label: child, page: page),
      ),
      child: child,
    ),
  );
}

class _GrowRoute<T> extends PageRoute<T> with _SmoothStart<T> {
  _GrowRoute({required this.button, required this.color, required this.label, required this.page});

  final RenderBox button;
  final Color color;
  final Widget label;
  final Widget page;

  late final _curve = CurvedAnimation(
    parent: animation!,
    curve: Curves.fastOutSlowIn,
    reverseCurve: Curves.fastOutSlowIn.flipped,
  );
  late final _labelOpacity = animation!.drive(
    Tween<double>(begin: 1, end: 0).chain(CurveTween(curve: const Interval(0, 0.2))),
  );
  late Rect _from = _measure()!;

  /// Where the button is now, or null once it is gone.
  Rect? _measure() => button.attached && button.hasSize ? button.localToGlobal(Offset.zero) & button.size : null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      Semantics(scopesRoute: true, explicitChildNodes: true, child: WindowSized(child: page));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The window can change size while the page is open.
    _from = _measure() ?? _from;
    return CustomPaint(
      painter: _ScrimPainter(animation),
      child: ClipRRect(
        clipper: _GrowClipper(_curve, () => _from = _measure() ?? _from),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: child),
            IgnorePointer(
              child: CustomPaint(painter: _CoverPainter(animation, color, Theme.of(context).colorScheme.surface)),
            ),
            Positioned.fromRect(
              rect: _from,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: FadeTransition(opacity: _labelOpacity, child: label),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dims the screen behind while the page grows over it.
class _ScrimPainter extends CustomPainter {
  _ScrimPainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    if (animation.isCompleted) return;
    final opacity = 0.4 * const Interval(0, 0.5).transform(animation.value);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: opacity));
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.animation != animation;
}

/// The part of the page that shows: the button's shape, growing to fill the
/// screen.
class _GrowClipper extends CustomClipper<RRect> {
  _GrowClipper(this.growth, this.from) : super(reclip: growth);

  final Animation<double> growth;
  final ValueGetter<Rect> from;

  @override
  RRect getClip(Size size) {
    final t = growth.value;
    final start = from();
    return RRect.fromRectAndRadius(
      Rect.lerp(start, Offset.zero & size, t)!,
      Radius.circular(lerpDouble(start.height / 2, 0, t)!),
    );
  }

  @override
  bool shouldReclip(_GrowClipper old) => old.growth != growth;
}

/// What hides the page at first: the button's color, which turns into the
/// page's background and then clears. A plain color costs far less to draw
/// than fading the page itself.
class _CoverPainter extends CustomPainter {
  _CoverPainter(this.animation, this.color, this.surface) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    final opacity = 1 - const Interval(0.2, 0.75, curve: Curves.easeOut).transform(t);
    if (opacity == 0) return;
    final tint = Color.lerp(color, surface, const Interval(0, 0.25).transform(t))!;
    canvas.drawRect(Offset.zero & size, Paint()..color = tint.withValues(alpha: opacity));
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.animation != animation || old.color != color || old.surface != surface;
}
