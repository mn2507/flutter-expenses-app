import 'dart:async';
import 'dart:io' show FileSystemException, IOException;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:http/http.dart' show ClientException;
import 'package:sentry_flutter/sentry_flutter.dart';

import 'problem_reports_mobile.dart' if (dart.library.js_interop) 'problem_reports_web.dart' as device;

/// Where reports go. This is public: it only allows sending them.
const _dsn = 'https://1264d920694164445d78c6fb6dfd3e46@o4512654469693440.ingest.de.sentry.io/4512703305613392';

/// What the app expects to go wrong now and then, and tells the person itself.
abstract interface class ExpectedFailure implements Exception {}

/// A service gave an answer it should not. What it said stays out of this.
class BadAnswer implements Exception {
  BadAnswer(this.status);

  final int status;

  @override
  String toString() => 'Answered $status';
}

/// Only tests replace it.
ProblemReports problemReports = ProblemReports();

/// Tells Sentry what goes wrong, once the person agreed on this device.
///
/// A report is made from a short list of allowed facts instead of being cleaned
/// up. So amounts, shops, notes, names and bank texts stay out of it, even when
/// a library quotes them in an error. The parts outside Dart do the same:
/// ProblemReports.kt, ProblemReports.swift, web/reports.js and server/src.
class ProblemReports {
  ProblemReports({this.available = kReleaseMode, @visibleForTesting this.configure});

  /// Only release builds send anything, so only they ask.
  final bool available;
  final void Function(SentryFlutterOptions options)? configure;

  /// Null until the person has answered.
  bool? get choice => _choice;
  bool? _choice;

  bool _running = false;

  /// Everyone shares a small number of reports, and a fault in something that
  /// is drawn comes back with every frame.
  static const _most = 5;
  final _sent = <String>{};

  /// Never keeps the app from opening.
  Future<void> load() async {
    if (!available) return;
    try {
      _choice = await device.readChoice();
      if (_choice == true) await _start().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Whalespend works without reports.
    }
  }

  Future<void> choose(bool on) async {
    _choice = on;
    try {
      await (on ? _start() : _stop());
    } catch (_) {
      // Whalespend works without reports.
    }
  }

  /// Reports a failure that the app itself deals with. [area] is a fixed word
  /// for the part of the app, never anything that was typed or read.
  void report(Object error, StackTrace stack, String area) {
    if (!_running || expected(error)) return;
    unawaited(Sentry.captureException(error, stackTrace: stack, hint: Hint.withMap({'area': area})));
  }

  /// Records how long something took. [name] is a fixed word, as in [report].
  void timing(String name, Duration time) {
    if (_running) Sentry.metrics.distribution(name, time.inMilliseconds, unit: SentryMetricUnit.millisecond);
  }

  AppLifecycleListener? _lifecycle;
  int _frames = 0, _slow = 0;

  void _onFrames(List<FrameTiming> timings) {
    _frames += timings.length;
    _slow += timings.where((t) => t.totalSpan.inMilliseconds > 32).length;
  }

  /// The share of frames that were visibly late since the app was last opened.
  void _reportFrames() {
    if (_frames >= 300) {
      Sentry.metrics.distribution('frames.slow', 100 * _slow / _frames, unit: SentryMetricUnit.percent);
    }
    _frames = _slow = 0;
  }

  Future<void> _start() async {
    if (_running) return;
    if (configure == null) await device.start(_dsn);
    await SentryFlutter.init((options) {
      options
        ..dsn = _dsn
        ..environment = 'release'
        // The parts outside Dart start by themselves, with the same filter.
        ..autoInitializeNativeSdk = false
        ..sendDefaultPii = false
        ..maxBreadcrumbs = 0
        ..enablePrintBreadcrumbs = false
        ..enableAutoNativeBreadcrumbs = false
        ..enableUserInteractionBreadcrumbs = false
        ..enableUserInteractionTracing = false
        ..enableAutoSessionTracking = false
        ..enableAutoPerformanceTracing = false
        ..enableFramesTracking = false
        ..captureFailedRequests = false
        ..sendClientReports = false
        ..reportPackages = false
        ..beforeSend = ((event, hint) => _once(clean(event, area: hint.get('area') as String?)))
        ..beforeSendMetric = cleanMetric;
      if (device.transport case final transport?) options.transport = transport;
      configure?.call(options);
    });
    _running = true;
    SchedulerBinding.instance.addTimingsCallback(_onFrames);
    _lifecycle = AppLifecycleListener(onHide: _reportFrames);
  }

  Future<void> _stop() async {
    if (configure == null) await device.stop();
    if (!_running) return;
    _running = false;
    SchedulerBinding.instance.removeTimingsCallback(_onFrames);
    _lifecycle?.dispose();
    _frames = _slow = 0;
    await Sentry.close();
  }

  /// Each cause once, and not too many, until the app starts again.
  SentryEvent? _once(SentryEvent? event) {
    final error = event?.exceptions?.firstOrNull;
    if (event == null || error == null || _sent.length >= _most) return null;
    final frames = error.stackTrace?.frames ?? const [];
    // The last frame of the app is where it went wrong.
    final frame = frames.where((frame) => frame.inApp ?? false).lastOrNull ?? frames.lastOrNull;
    final cause = [
      event.tags?['area'],
      error.type,
      error.value,
      frame?.fileName,
      frame?.function,
      frame?.lineNo,
    ].join(' ');
    return _sent.add(cause) ? event : null;
  }

  /// No connection, a full phone, a permission that was refused or someone who
  /// changed their mind. None of it is a fault in the app.
  @visibleForTesting
  static bool expected(Object? error) => switch (error) {
    ExpectedFailure() || TimeoutException() || ClientException() => true,
    // 28 is a full disk.
    FileSystemException(:final osError) => osError?.errorCode == 28,
    IOException() => true,
    GoogleSignInException(:final code) =>
      code == GoogleSignInExceptionCode.canceled || code == GoogleSignInExceptionCode.interrupted,
    PlatformException(:final code) => RegExp('cancel|denied|permission|already_active').hasMatch(code.toLowerCase()),
    _ => false,
  };

  /// What can be said about [error] without repeating a text that may hold
  /// something private.
  @visibleForTesting
  static String describe(Object? error) => switch (error) {
    // These name only types from the code.
    TypeError() => '$error',
    BadAnswer() => '$error',
    RangeError(:final start, :final end) => 'Not in range $start..$end',
    StateError(:final message)
        when const {
          'No element',
          'Too many elements',
          'Stream has already been listened to.',
          'Future already completed',
          'The encrypted copy of the entries is not complete',
        }.contains(message) =>
      message,
    FlutterError() =>
      RegExp(
            r'A Render\w+ overflowed by [\d.]+ pixels on the \w+'
            r'|(setState|markNeedsBuild)\(\) called (after dispose|during build)'
            r'|Duplicate keys found'
            r'|Multiple widgets used the same GlobalKey'
            r'|deactivated widget'
            r'|given an infinite size'
            r'|not attached to any scroll views',
          ).stringMatch('$error') ??
          '',
    FileSystemException(:final osError) => 'errno ${osError?.errorCode}',
    // A word that the plugin chose, unlike its message.
    PlatformException(:final code) => RegExp(r'^[\w-]{1,40}$').stringMatch(code) ?? '',
    GoogleSignInException(:final code) => code.name,
    FormatException(:final message)
        when const {
          'Unexpected character',
          'Unexpected end of input',
          'Invalid date format',
          'Unexpected answer from the rate service',
        }.contains(message) =>
      message,
    _ => '',
  };

  /// Builds a new event from the allowed facts in [event].
  @visibleForTesting
  static SentryEvent? clean(SentryEvent event, {String? area}) {
    final error = event.throwable;
    if (expected(error)) return null;
    final device = event.contexts.device;
    final system = event.contexts.operatingSystem;
    final browser = event.contexts.browser;
    return SentryEvent(
      eventId: event.eventId,
      timestamp: event.timestamp,
      platform: event.platform,
      level: event.level,
      release: event.release,
      dist: event.dist,
      environment: event.environment,
      sdk: switch (event.sdk) {
        // Sentry shall not note where a report comes from.
        final sdk? => SdkVersion(
          name: sdk.name,
          version: sdk.version,
          unknown: const {
            'settings': {'infer_ip': 'never'},
          },
        ),
        null => null,
      },
      // Without an empty place, Sentry works out the country and city from the
      // sender's address. SentryUser leaves an empty one out.
      unknown: const {
        'user': {'geo': <String, Object>{}},
      },
      tags: {'area': ?area},
      // Without this, Sentry takes different failures of a plugin for one.
      fingerprint: error is PlatformException ? ['{{ default }}', area ?? '', describe(error)] : null,
      exceptions: [
        for (final (index, exception) in (event.exceptions ?? const <SentryException>[]).indexed)
          SentryException(
            type: exception.type,
            value: index == 0 ? describe(error) : '',
            mechanism: Mechanism(type: exception.mechanism?.type ?? 'generic', handled: exception.mechanism?.handled),
            stackTrace: switch (exception.stackTrace) {
              final trace? => SentryStackTrace(
                frames: [
                  for (final frame in trace.frames)
                    SentryStackFrame(
                      absPath: frame.absPath == '<asynchronous suspension>' ? frame.absPath : null,
                      function: frame.function,
                      package: frame.package,
                      fileName: frame.fileName,
                      lineNo: frame.lineNo,
                      colNo: frame.colNo,
                      inApp: frame.inApp,
                      platform: frame.platform,
                    ),
                ],
              ),
              null => null,
            },
          ),
      ],
      contexts: Contexts(
        device: SentryDevice(
          manufacturer: device?.manufacturer,
          brand: device?.brand,
          family: device?.family,
          model: device?.model,
          arch: device?.arch,
          memorySize: device?.memorySize,
        ),
        operatingSystem: SentryOperatingSystem(name: system?.name, version: system?.version),
        browser: browser == null ? null : SentryBrowser(name: browser.name, version: browser.version),
      ),
    );
  }

  @visibleForTesting
  static SentryMetric cleanMetric(SentryMetric metric, [Hint? _]) {
    const allowed = {
      'sentry.sdk.name',
      'sentry.sdk.version',
      'sentry.environment',
      'sentry.release',
      'device.brand',
      'device.model',
      'device.family',
      'os.name',
      'os.version',
      'browser.name',
    };
    metric.attributes.removeWhere((name, _) => !allowed.contains(name));
    return metric;
  }
}
