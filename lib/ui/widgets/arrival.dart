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

/// Content of a tab that fades and slides in when the tab is chosen. The sea
/// behind it does not: it carries on from the tab before.
class Arrive extends StatelessWidget {
  const Arrive({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final arrival = TabArrival.of(context);
    return FadeTransition(
      opacity: arrival,
      child: SlideTransition(
        position: arrival.drive(Tween(begin: const Offset(0, 0.03), end: Offset.zero)),
        child: child,
      ),
    );
  }
}
