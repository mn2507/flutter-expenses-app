import 'package:material_ui/material_ui.dart';

/// Tells the screen of a tab how far it has come in since it was chosen.
class TabArrival extends InheritedWidget {
  const TabArrival({super.key, required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabArrival>()?.animation ?? kAlwaysCompleteAnimation;

  @override
  bool updateShouldNotify(TabArrival old) => old.animation != animation;
}

/// Content of a tab that slides in out of the page's background when the tab
/// is chosen. The sea above it does not: it carries on from the tab before.
///
/// The background clears over the content, which costs far less to draw than
/// fading the content itself.
class Arrive extends StatelessWidget {
  const Arrive({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final arrival = TabArrival.of(context);
    return CustomPaint(
      foregroundPainter: _Cover(arrival, Theme.of(context).colorScheme.surface),
      child: MatrixTransition(
        animation: arrival,
        onTransform: (t) => Matrix4.translationValues(0, 14 * (1 - t), 0),
        child: child,
      ),
    );
  }
}

class _Cover extends CustomPainter {
  _Cover(this.arrival, this.color) : super(repaint: arrival);

  final Animation<double> arrival;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (arrival.value == 1) return;
    // A little more than its size, for what slides in below its edge.
    canvas.drawRect(
      Rect.fromLTRB(0, 0, size.width, size.height + 14),
      Paint()..color = color.withValues(alpha: 1 - arrival.value),
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_Cover old) => old.arrival != arrival || old.color != color;
}
