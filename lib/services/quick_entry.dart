import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:quick_actions/quick_actions.dart';

import '../core/currencies.dart';
import '../core/dates.dart';
import '../data/models.dart' show TxType;
import '../logic/quick.dart';
import 'problem_reports.dart';

/// What a quick entry point can ask for.
enum QuickKind { expense, income, transfer, scan, split, speak, repeat, edit, shared, home, wallet }

/// What a tap on a home screen widget, lock screen widget, quick settings
/// tile or app icon shortcut asks the app to do.
class QuickLink {
  const QuickLink(this.kind, {this.id, this.amount, this.category, this.items = const [], this.found});

  final QuickKind kind;

  /// For [QuickKind.repeat] the transaction to record again, for
  /// [QuickKind.edit] the one to add details to.
  final String? id;

  /// What was already typed on a widget before the app was asked for, if anything.
  final String? amount;

  /// The id of the category held on a widget, and the items picked there.
  final String? category;
  final List<String> items;

  /// The payment read from a notification that was tapped.
  final Found? found;
}

/// One purchase a widget offers to record again with a single tap.
typedef WidgetRepeat = ({String id, String name, String amount});

/// Home and lock screen widgets, the quick settings tile and the long-press
/// shortcuts on the app icon. On the web, the installed app's shortcuts.
abstract final class QuickEntry {
  static const _iosWidget = 'ExpenseWidgets';

  /// The full class name of a widget. It holds even when the app is installed
  /// under another application id.
  static String androidClass(String name) => 'com.example.expense_tracker.$name';

  /// How many one-tap repeats a widget has room for.
  static const widgetRepeats = 3;

  /// Shared container the iOS widget extension reads from. It must match
  /// the App Group added in Xcode (see docs/ios-setup.md).
  static const iosAppGroup = 'group.com.whalespend.app';

  /// Talks to MainActivity on Android.
  static const _channel = MethodChannel('expense_tracker/quick');

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Whether this device has widgets and app icon shortcuts.
  static bool get supported => _android || (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  /// The link waiting to be opened. The navigation shell listens to this and
  /// clears it once handled, so a tap that arrives while the app is still
  /// starting or locked is not lost.
  static final pending = ValueNotifier<QuickLink?>(null);

  /// Reads a widget or tile link such as `expensetracker://add?type=income&amount=12.5`,
  /// `expensetracker://scan` or `expensetracker://repeat?id=...`.
  static QuickLink? parse(Uri? uri) {
    if (uri == null) return null;
    final query = uri.queryParameters;
    return _link(
      uri.host == 'add' ? (query['type'] ?? 'expense') : uri.host,
      query['id'],
      amount: query['amount'],
      category: query['category'],
      items: uri.queryParametersAll['item'] ?? const [],
      found: _found(query),
    );
  }

  /// The payment in a link made by MoneyAlerts.kt.
  static Found? _found(Map<String, String> query) {
    final amount = int.tryParse(query['minor'] ?? '');
    final currency = query['currency'];
    if (amount == null || amount <= 0 || currency == null || !isKnownCurrency(currency)) return null;
    return Found(
      type: query['type'] == 'income' ? TxType.income : TxType.expense,
      amount: amount,
      currency: currency,
      payee: query['payee'] ?? '',
    );
  }

  /// Reads `?quick=expense` from the address the web app was opened with.
  static QuickLink? fromWebAddress(Uri address) =>
      _link(address.queryParameters['quick'], address.queryParameters['id']);

  static QuickLink? _link(
    String? name,
    String? id, {
    String? amount,
    String? category,
    List<String> items = const [],
    Found? found,
  }) {
    final kind = QuickKind.values.where((k) => k.name == name).firstOrNull;
    if (kind == null) return null;
    // Pictures come from ShareActivity, never from a link.
    if (kind == QuickKind.shared) return null;
    if (kind != QuickKind.repeat && kind != QuickKind.edit) {
      return QuickLink(kind, amount: amount, category: category, items: items, found: found);
    }
    return id == null || id.isEmpty ? null : QuickLink(kind, id: id);
  }

  static StreamSubscription<Uri?>? _clicks;

  static Future<void> init() async {
    if (kIsWeb) {
      pending.value = fromWebAddress(Uri.base);
      return;
    }
    if (!supported) return;
    if (_android) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'shared') pending.value = const QuickLink(QuickKind.shared);
      });
    }
    try {
      await HomeWidget.setAppGroupId(iosAppGroup);
      pending.value = parse(await HomeWidget.initiallyLaunchedFromHomeWidget()) ?? pending.value;
      if (_android && (await _channel.invokeMethod<bool>('hasShared') ?? false)) {
        pending.value = const QuickLink(QuickKind.shared);
      }
      _clicks ??= HomeWidget.widgetClicked.listen((uri) {
        final link = parse(uri);
        if (link != null) pending.value = link;
      });

      const actions = QuickActions();
      await actions.initialize((type) {
        final link = _link(type, null);
        if (link != null) pending.value = link;
      });
      await actions.setShortcutItems(const [
        ShortcutItem(type: 'expense', localizedTitle: 'Add expense', icon: 'ic_shortcut_expense'),
        ShortcutItem(type: 'income', localizedTitle: 'Add income', icon: 'ic_shortcut_income'),
        ShortcutItem(type: 'scan', localizedTitle: 'Scan receipt', icon: 'ic_shortcut_scan'),
        ShortcutItem(type: 'split', localizedTitle: 'Split a bill', icon: 'ic_shortcut_split'),
      ]);
    } catch (e, stack) {
      debugPrint('Could not set up widgets and shortcuts: $e');
      problemReports.report(e, stack, 'widgets.setup');
    }
  }

  /// What the widgets were last given, and when.
  static String? _sent;
  static DateTime? _sentAt;

  /// Sends the figures and one-tap repeats the widgets display and redraws
  /// them. On Android all of it is in [pad], and kept encrypted.
  ///
  /// [day] and [zero] let a widget show a fresh zero once the day or month has
  /// rolled over, instead of yesterday's figure, until the app is opened again.
  /// [pad] is what the number pad works with (AppActions.quickPad).
  static Future<void> updateWidgets({
    required String today,
    required String month,
    required String zero,
    required DateTime day,
    required Map<String, Object?> pad,
    required Map<String, Object?> alerts,
    List<WidgetRepeat> repeats = const [],
  }) async {
    if (!supported) return;
    // Opening the app asks for this twice in a row, usually with nothing new
    // the second time. Later on it is sent again all the same, in case a
    // widget could not read it before.
    final sent = jsonEncode([
      today,
      month,
      zero,
      dayKey(day),
      pad,
      alerts,
      for (final r in repeats) [r.id, r.name, r.amount],
    ]);
    final last = _sentAt;
    if (sent == _sent && last != null && day.difference(last).abs() < const Duration(minutes: 1)) return;
    _sent = sent;
    _sentAt = day;
    try {
      if (_android) {
        await _channel.invokeMethod<void>('setWidgets', {'pad': jsonEncode(pad), 'alerts': jsonEncode(alerts)});
        return;
      }
      // Widgets read this unencrypted, so without one it isn't there.
      final shown = (await HomeWidget.getInstalledWidgets()).isNotEmpty;
      await _saveIos({
        'today': today,
        'month': month,
        'zero': zero,
        'day': dayKey(day),
        for (final (i, r) in repeats.take(widgetRepeats).indexed) ...{
          'repeat${i}_id': r.id,
          'repeat${i}_name': r.name,
          'repeat${i}_amount': r.amount,
        },
      }, keep: shown);
    } catch (e, stack) {
      _sent = null;
      debugPrint('Could not update widgets: $e');
      problemReports.report(e, stack, 'widgets.update');
    }
  }

  static Future<void> _saveIos(Map<String, String> data, {bool keep = true}) async {
    for (final key in [
      // Earlier versions also left "pad", which no iPhone widget uses.
      ...['today', 'month', 'zero', 'day', 'pad'],
      for (var i = 0; i < widgetRepeats; i++) ...['repeat${i}_id', 'repeat${i}_name', 'repeat${i}_amount'],
    ]) {
      await HomeWidget.saveWidgetData<String>(key, keep ? data[key] : null);
    }
    await HomeWidget.updateWidget(iOSName: _iosWidget);
  }

  /// Removes everything the widgets show and work with, once the user logged
  /// out. They then say to open the app. Payments from notifications are off
  /// until whoever logs in next turns them on.
  static Future<void> clearWidgets() async {
    if (!supported) return;
    _sent = null;
    try {
      if (_android) {
        await _channel.invokeMethod<void>('clearWidgets');
      } else {
        await _saveIos(const {});
      }
    } catch (e, stack) {
      debugPrint('Could not clear the widgets: $e');
      problemReports.report(e, stack, 'widgets.clear');
    }
  }

  /// The paths of pictures shared from another app, each handed out once.
  static Future<List<String>> takeShared() async => await _channel.invokeListMethod<String>('takeShared') ?? const [];

  static Future<void>? _taking;

  /// Hands the entries made on a widget while the app was closed to [record],
  /// and takes them off the widget's list once that is done.
  static Future<void> takeEntries(Future<void> Function(List<Map<String, Object?>>) record) {
    // One at a time, or an entry added in between could be dropped unread.
    return _taking ??= _takeEntries(record).whenComplete(() => _taking = null);
  }

  static Future<void> _takeEntries(Future<void> Function(List<Map<String, Object?>>) record) async {
    if (!_android) return;
    try {
      final entries = (jsonDecode(await _channel.invokeMethod<String>('inbox') ?? '[]') as List)
          .cast<Map<String, Object?>>();
      if (entries.isEmpty) return;
      await record(entries);
      await _channel.invokeMethod<void>('clearInbox', {'count': entries.length});
    } catch (e, stack) {
      debugPrint('Could not take over the entries made on widgets: $e');
      problemReports.report(e, stack, 'widgets.take');
    }
  }

  /// After a quick entry is saved: shows [message] as a system message and
  /// puts the app away, so the user is straight back where they were.
  ///
  /// Only Android lets an app do this. Elsewhere this returns false and the
  /// app stays open.
  static Future<bool> leave(String message) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('leave', {'message': message}) ?? false;
    } catch (e, stack) {
      debugPrint('Could not leave the app: $e');
      problemReports.report(e, stack, 'app.leave');
      return false;
    }
  }

  /// Whether payments can be read from the notifications of other apps.
  /// Not in ordinary builds, because Play Protect blocks installing those
  /// that can, see android/app/build.gradle.kts.
  static bool get hasAlerts => _android && const bool.fromEnvironment('BANK_NOTIFICATIONS');

  /// Whether Android allows it, and the ids of the apps that were picked.
  static Future<({bool access, Set<String> apps})> alerts() async {
    final state = (await _channel.invokeMapMethod<String, Object?>('alerts'))!;
    return (access: state['access']! as bool, apps: {...(state['apps']! as List).cast<String>()});
  }

  /// The apps on this phone that can be picked, by name.
  static Future<List<({String id, String name})>> alertApps() async => [
    for (final a in await _channel.invokeListMethod<Map<Object?, Object?>>('alertApps') ?? const [])
      (id: a['id']! as String, name: a['name']! as String),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Reads the notifications of [apps] only. With none, it is off.
  static Future<void> setAlerts(Set<String> apps) => _channel.invokeMethod('setAlerts', {
    'apps': [...apps],
  });

  static Future<void> openAlertAccess() => _channel.invokeMethod('openAlertAccess');

  static Future<void> openAppInfo() => _channel.invokeMethod('openAppInfo');

  /// Whether adding from the lock screen can be set up in the app, and how
  /// that is now (LockScreen.kt). `brand` is the phone's maker.
  static bool get hasLockScreen => _android;

  static Future<({bool button, bool icon, String brand})> lockScreen() async {
    final state = (await _channel.invokeMapMethod<String, Object?>('lockScreen'))!;
    return (button: state['button']! as bool, icon: state['icon']! as bool, brand: state['brand']! as String);
  }

  /// The Android widgets that are on the home screen now, by class name.
  static Future<Set<String>> placedWidgets() async => {
    for (final w in await HomeWidget.getInstalledWidgets()) ?w.androidClassName?.split('.').last,
  };

  /// A picture of one of the Android widgets.
  static Future<Uint8List> widgetPicture(String name) async =>
      (await _channel.invokeMethod<Uint8List>('widgetPicture', {'name': name}))!;

  /// A silent notification that stays and opens the number pad.
  static Future<void> setLockButton(bool on) => _channel.invokeMethod('setLockButton', {'on': on});

  /// A second app icon that opens the number pad.
  static Future<void> setLockIcon(bool on) => _channel.invokeMethod('setLockIcon', {'on': on});

  /// Where some brands let an app show over the lock screen.
  static Future<void> openLockPermissions() => _channel.invokeMethod('openLockPermissions');

  /// Whether the quick settings panel can hold an "Add expense" tile.
  static bool get hasTile => _android;

  /// Asks Android to add the "Add expense" tile to the quick settings panel.
  /// Returns false when the phone cannot ask (before Android 13), in which
  /// case the user adds it by editing the panel.
  static Future<bool> requestTile() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('addTile') ?? false;
    } catch (e, stack) {
      debugPrint('Could not offer the quick settings tile: $e');
      problemReports.report(e, stack, 'tile.offer');
      return false;
    }
  }
}
