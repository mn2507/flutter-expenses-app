import 'dart:ui' show DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Material window size classes.
enum WindowSize { compact, medium, expanded }

WindowSize windowSizeOf(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < 600) return WindowSize.compact;
  if (width < 840) return WindowSize.medium;
  return WindowSize.expanded;
}

/// A phone held sideways.
bool isShort(BuildContext context) => MediaQuery.sizeOf(context).height < 480 && !isCompact(context);

bool isCompact(BuildContext context) => windowSizeOf(context) == WindowSize.compact;

/// The vertical hinge or fold of an open foldable, if the screen has one.
Rect? verticalHingeOf(BuildContext context) {
  for (final f in MediaQuery.displayFeaturesOf(context)) {
    final separates =
        f.type == DisplayFeatureType.hinge ||
        (f.type == DisplayFeatureType.fold && f.state == DisplayFeatureState.postureHalfOpened);
    if (separates && f.bounds.height > f.bounds.width) return f.bounds;
  }
  return null;
}

/// Whether there is room for a list and its detail side by side: a wide
/// window, or a foldable opened flat like a book.
bool hasTwoPanes(BuildContext context) => verticalHingeOf(context) != null || MediaQuery.sizeOf(context).width >= 840;

/// Shows [list] and [detail] side by side when there is room. On a foldable
/// the panes meet exactly at the hinge so nothing is hidden behind it.
class TwoPane extends StatelessWidget {
  const TwoPane({super.key, required this.list, required this.detail, this.listWidth = 400});

  final Widget list;
  final Widget detail;
  final double listWidth;

  @override
  Widget build(BuildContext context) {
    final hinge = verticalHingeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (hinge != null) {
          // Translate the hinge from screen to local coordinates. The panes
          // fill the screen to the right of the navigation rail.
          final origin = MediaQuery.sizeOf(context).width - constraints.maxWidth;
          final left = (hinge.left - origin).clamp(200.0, constraints.maxWidth - 200.0);
          return Row(
            children: [
              SizedBox(width: left, child: list),
              SizedBox(width: hinge.width),
              Expanded(child: detail),
            ],
          );
        }
        return Row(
          children: [
            SizedBox(width: listWidth.clamp(280.0, constraints.maxWidth * 0.45), child: list),
            VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4)),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

/// Centers [child] and keeps it from stretching too wide on large screens.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = 720});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Lays [children] out in as many balanced columns as fit, for dashboards.
class ColumnsLayout extends StatelessWidget {
  const ColumnsLayout({
    super.key,
    required this.children,
    this.minColumnWidth = 360,
    this.maxColumns = 3,
    this.gap = 16,
  });

  final List<Widget> children;
  final double minColumnWidth;
  final int maxColumns;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = (constraints.maxWidth / minColumnWidth).floor().clamp(1, maxColumns);
      if (count == 1) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: gap), c],
          ],
        );
      }
      final columns = List.generate(count, (_) => <Widget>[]);
      for (final (i, c) in children.indexed) {
        final column = columns[i % count];
        if (column.isNotEmpty) column.add(SizedBox(height: gap));
        column.add(c);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, column) in columns.indexed) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: column),
            ),
          ],
        ],
      );
    },
  );
}

/// Whether forms and choices open as dialogs: on tablets, unfolded foldables
/// and desktops. A phone on its side is wide, but far too short for one.
bool usesDialogs(BuildContext context) => !isCompact(context) && !isShort(context);

Future<T?> _openDialog<T>(BuildContext context, WidgetBuilder builder, double maxWidth, double maxHeight) =>
    showDialog<T>(
      context: context,
      useRootNavigator: true,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
          child: CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)},
            // A dialog is closed, not gone back from.
            child: ActionIconTheme(
              data: ActionIconThemeData(backButtonIconBuilder: (_) => const Icon(Icons.close_rounded)),
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    );

/// Opens [page] as a full-screen page on phones and as a dialog where there is
/// room for one.
Future<T?> openModal<T>(BuildContext context, Widget page, {double maxWidth = 560, double maxHeight = 820}) =>
    usesDialogs(context)
    ? _openDialog<T>(context, (_) => page, maxWidth, maxHeight)
    : Navigator.of(
        context,
        rootNavigator: true,
      ).push<T>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => page));

/// Opens a short choice: a bottom sheet on phones, a dialog where there is
/// room for one.
Future<T?> openSheet<T>(BuildContext context, WidgetBuilder builder, {bool scrollable = true}) => usesDialogs(context)
    ? _openDialog<T>(
        context,
        (context) => Padding(padding: const EdgeInsets.only(top: 22), child: builder(context)),
        480,
        720,
      )
    : showModalBottomSheet<T>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: scrollable,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (context) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: builder(context),
        ),
      );

/// Pushes [page] over the whole app, above the navigation bar.
Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push<T>(MaterialPageRoute(builder: (_) => page));
