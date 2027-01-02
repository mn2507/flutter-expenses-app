import 'package:flutter/services.dart';
import 'package:sentry_flutter/sentry_flutter.dart' show Transport;

/// The phone keeps the answer, because what runs without the app, such as a
/// widget, has to know it too: ProblemReports.kt and ProblemReports.swift.
const _channel = MethodChannel('expense_tracker/reports');

Future<bool?> readChoice() => _channel.invokeMethod<bool>('choice');

Future<void> start(String dsn) => _channel.invokeMethod('start', {'dsn': dsn});

Future<void> stop() => _channel.invokeMethod('stop');

/// Null leaves the sending to Sentry.
Transport? get transport => null;
