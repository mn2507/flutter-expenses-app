import 'package:material_ui/material_ui.dart';

/// The navigator above the tab bar. Used to open pages from places that have
/// no context of their own, such as a home screen widget tap.
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final messengerKey = GlobalKey<ScaffoldMessengerState>(debugLabel: 'messenger');

/// Shows a short message at the bottom of the screen, whichever page is open.
void toast(String message, {String? actionLabel, VoidCallback? onAction}) {
  final context = messengerKey.currentContext;
  final wide = context != null && MediaQuery.sizeOf(context).width >= 600;
  messengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        width: wide ? 440 : null,
        // One with a button would otherwise stay, in front of what is below it.
        persist: false,
        action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}
