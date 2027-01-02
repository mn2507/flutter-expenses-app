import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/dates.dart';
import '../data/models.dart';
import 'problem_reports.dart';

/// Local notifications: the daily "add today's spending" nudge and reminders
/// for upcoming repeating transactions. Available on Android and iOS.
abstract final class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _dailyId = 1;
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Daily reminder and upcoming bills',
    ),
    iOS: DarwinNotificationDetails(),
  );

  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  /// Asks the user to allow notifications. Returns whether they are allowed.
  static Future<bool> requestPermission() async {
    if (!supported) return false;
    await _init();
    if (defaultTargetPlatform == TargetPlatform.android) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
  }

  // The moment is passed as UTC, which pins the exact instant without
  // needing the device's time zone database. A repeating reminder is
  // re-created on every app start, so it follows daylight-saving changes.
  static tz.TZDateTime _at(DateTime local) => tz.TZDateTime.from(local, tz.UTC);

  /// Takes away every reminder, also those already showing.
  static Future<void> clear() async {
    if (!supported) return;
    try {
      await _init();
      await _plugin.cancelAll();
    } catch (e, stack) {
      debugPrint('Could not clear the reminders: $e');
      problemReports.report(e, stack, 'reminders.clear');
    }
  }

  /// Replaces every scheduled reminder with what the settings and repeating
  /// transactions call for now.
  static Future<void> sync(AppSettings settings, List<Recurring> rules) async {
    if (!supported) return;
    try {
      await _init();
      await _plugin.cancelAllPendingNotifications();
      final now = DateTime.now();

      if (settings.dailyReminder) {
        var first = DateTime(now.year, now.month, now.day, settings.reminderHour, settings.reminderMinute);
        if (!first.isAfter(now)) first = first.add(const Duration(days: 1));
        await _plugin.zonedSchedule(
          id: _dailyId,
          title: 'Anything to add today?',
          body: 'Record today\'s spending while it is fresh.',
          scheduledDate: _at(first),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
        );
      }

      var id = 100;
      for (final r in rules) {
        final days = r.remindDaysBefore;
        if (!r.active || days == null) continue;
        final day = dayOf(r.nextDate).subtract(Duration(days: days));
        final when = DateTime(day.year, day.month, day.day, 9);
        if (!when.isAfter(now)) continue;
        final kind = r.template.type == TxType.income ? 'Income' : 'Payment';
        // Notifications can show while the phone is locked.
        final name = settings.lockEnabled ? kind : r.template.title(kind);
        await _plugin.zonedSchedule(
          id: id++,
          title: days == 0 ? '$name is due today' : '$name is due ${relativeDays(r.nextDate)}',
          body: r.autoPost ? 'It will be recorded automatically.' : 'Open the app to record it.',
          scheduledDate: _at(when),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (e, stack) {
      // Reminders are a convenience; a failure here must not break the app.
      debugPrint('Could not schedule reminders: $e');
      problemReports.report(e, stack, 'reminders.schedule');
    }
  }
}
