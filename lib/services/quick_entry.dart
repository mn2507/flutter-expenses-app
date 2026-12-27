import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:quick_actions/quick_actions.dart';

/// What a tap on a home screen widget, lock screen widget or app icon
/// shortcut asks the app to open.
enum QuickLink { expense, income, transfer, scan, split }

/// Home and lock screen widgets and the long-press shortcuts on the app
/// icon. Both exist on Android and iOS only.
abstract final class QuickEntry {
  static const _androidWidgets = ['QuickAddWidgetProvider', 'AddButtonWidgetProvider'];
  static const _iosWidget = 'ExpenseWidgets';

  /// Shared container the iOS widget extension reads from. It must match
  /// the App Group added in Xcode (see docs/ios-setup.md).
  static const iosAppGroup = 'group.com.example.expenseTracker';

  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// The link waiting to be opened. The navigation shell listens to this and
  /// clears it once handled, so a tap that arrives while the app is still
  /// starting or locked is not lost.
  static final pending = ValueNotifier<QuickLink?>(null);

  static QuickLink? parse(Uri? uri) {
    if (uri == null) return null;
    // expensetracker://add?type=income, expensetracker://scan, ...
    switch (uri.host) {
      case 'scan':
        return QuickLink.scan;
      case 'split':
        return QuickLink.split;
      case 'add':
        return switch (uri.queryParameters['type']) {
          'income' => QuickLink.income,
          'transfer' => QuickLink.transfer,
          _ => QuickLink.expense,
        };
    }
    return null;
  }

  static StreamSubscription<Uri?>? _clicks;

  static Future<void> init() async {
    if (!supported) return;
    try {
      await HomeWidget.setAppGroupId(iosAppGroup);
      pending.value = parse(await HomeWidget.initiallyLaunchedFromHomeWidget()) ?? pending.value;
      _clicks ??= HomeWidget.widgetClicked.listen((uri) {
        final link = parse(uri);
        if (link != null) pending.value = link;
      });

      const actions = QuickActions();
      await actions.initialize((type) {
        final link = QuickLink.values.where((l) => l.name == type).firstOrNull;
        if (link != null) pending.value = link;
      });
      await actions.setShortcutItems(const [
        ShortcutItem(type: 'expense', localizedTitle: 'Add expense', icon: 'ic_shortcut_expense'),
        ShortcutItem(type: 'income', localizedTitle: 'Add income', icon: 'ic_shortcut_income'),
        ShortcutItem(type: 'scan', localizedTitle: 'Scan receipt', icon: 'ic_shortcut_scan'),
        ShortcutItem(type: 'split', localizedTitle: 'Split a bill', icon: 'ic_shortcut_split'),
      ]);
    } catch (e) {
      debugPrint('Could not set up widgets and shortcuts: $e');
    }
  }

  /// Sends the figures the widgets display and redraws them.
  ///
  /// [day] and [zero] let a widget show a fresh zero once the day or month has
  /// rolled over, instead of yesterday's figure, until the app is opened again.
  static Future<void> updateWidgets({
    required String today,
    required String month,
    required String zero,
    required DateTime day,
  }) async {
    if (!supported) return;
    String two(int n) => n.toString().padLeft(2, '0');
    try {
      await HomeWidget.saveWidgetData<String>('today', today);
      await HomeWidget.saveWidgetData<String>('month', month);
      await HomeWidget.saveWidgetData<String>('zero', zero);
      await HomeWidget.saveWidgetData<String>('day', '${day.year}-${two(day.month)}-${two(day.day)}');
      for (final name in _androidWidgets) {
        await HomeWidget.updateWidget(androidName: name, iOSName: _iosWidget);
      }
    } catch (e) {
      debugPrint('Could not update widgets: $e');
    }
  }
}
