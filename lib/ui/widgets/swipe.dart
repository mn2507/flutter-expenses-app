import 'package:material_ui/material_ui.dart';

/// Swiping sideways anywhere over [child] steps through time: to the right for
/// what came before, to the left for what comes next. What is wrapped in
/// [FollowSwipe] moves with the finger; the rest stays where it is.
///
/// Rows that scroll sideways themselves keep the finger.
class SwipeSteps extends StatefulWidget {
  const SwipeSteps({super.key, required this.onPrevious, required this.onNext, required this.child});

  /// Null where there is nothing further that way.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final Widget child;

  @override
  State<SwipeSteps> createState() => _SwipeStepsState();
}

class _SwipeStepsState extends State<SwipeSteps> with SingleTickerProviderStateMixin {
  /// How far what follows the finger is from its place.
  late final _shift = AnimationController.unbounded(vsync: this, value: 0);
  double _dragged = 0;

  /// The step to take once the old content has left.
  VoidCallback? _waiting;

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  VoidCallback? _stepFor(double direction) => direction > 0 ? widget.onPrevious : widget.onNext;

  void _takeStep() {
    final step = _waiting;
    _waiting = null;
    step?.call();
  }

  void _start(DragStartDetails _) {
    // Swiping again before the last step was done must not lose that step.
    _takeStep();
    _dragged = 0;
    _shift.value = 0;
  }

  void _update(DragUpdateDetails d) {
    _dragged += d.primaryDelta!;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _shift.value = _stepFor(_dragged) == null ? _dragged * 0.15 : _dragged;
  }

  void _end(DragEndDetails d) {
    final width = context.size!.width;
    final speed = d.primaryVelocity!;
    // A quick flick is enough; a slow drag has to go some way. Flicking back
    // takes it back.
    final direction = speed.abs() > 300
        ? speed.sign
        : _dragged.abs() > width / 4
        ? _dragged.sign
        : 0.0;
    final step = direction == _dragged.sign && direction != 0 ? _stepFor(direction) : null;
    if (step == null) return _settle();
    if (MediaQuery.disableAnimationsOf(context)) return step();

    _waiting = step;
    _shift.animateTo(direction * width, duration: const Duration(milliseconds: 120)).then((_) {
      if (!mounted) return;
      _takeStep();
      _shift.value = -direction * width;
      // The new content is built first, so that it doesn't stutter coming in.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _settle();
      });
    });
  }

  void _settle() => _shift.animateTo(0, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final on = widget.onPrevious != null || widget.onNext != null;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      // Screen readers have the arrows.
      excludeFromSemantics: true,
      onHorizontalDragStart: on ? _start : null,
      onHorizontalDragUpdate: on ? _update : null,
      onHorizontalDragEnd: on ? _end : null,
      child: ClipRect(
        child: _Shift(shift: _shift, child: widget.child),
      ),
    );
  }
}

class _Shift extends InheritedWidget {
  const _Shift({required this.shift, required super.child});

  final Animation<double> shift;

  @override
  bool updateShouldNotify(_Shift old) => old.shift != shift;
}

/// Content that moves with the finger inside [SwipeSteps].
class FollowSwipe extends StatelessWidget {
  const FollowSwipe({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MatrixTransition(
    animation: context.dependOnInheritedWidgetOfExactType<_Shift>()!.shift,
    onTransform: (x) => Matrix4.translationValues(x, 0, 0),
    child: child,
  );
}
