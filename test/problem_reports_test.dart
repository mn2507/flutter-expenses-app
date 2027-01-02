import 'dart:convert';
import 'dart:io';

import 'package:expense_tracker/services/problem_reports.dart';
import 'package:expense_tracker/services/sync/drive.dart';
import 'package:expense_tracker/ui/account.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'backup_test.dart' show freshApp;

/// What a library could quote in an error.
const _secrets = ['RM98.70', 'Klinik Aman', 'salary note', 'john@example.com', 'ya29.token', '/receipts/scan.jpg'];
final _secret = _secrets.join(' ');

class _Sent implements Transport {
  final bodies = <String>[];

  @override
  Future<SentryId?> send(SentryEnvelope envelope) async {
    final bytes = <int>[];
    await envelope.envelopeStream(SentryOptions()).forEach(bytes.addAll);
    bodies.add(utf8.decode(bytes, allowMalformed: true));
    return envelope.header.eventId;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Sent sent;
  late ProblemReports reports;

  setUp(() {
    sent = _Sent();
    reports = ProblemReports(available: true, configure: (options) => options.transport = sent);
  });
  tearDown(() => reports.choose(false));

  Future<List<String>> events() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return [...sent.bodies.where((b) => b.contains('"type":"event"'))];
  }

  test('sends nothing before the person agreed, or after they changed their mind', () async {
    reports.report(StateError(_secret), StackTrace.current, 'test');
    await reports.choose(true);
    await reports.choose(false);
    reports.report(StateError(_secret), StackTrace.current, 'test');
    expect(await events(), isEmpty);
  });

  test('asks the phone for the answer', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('expense_tracker/reports');
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'choice' ? false : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await reports.load();
    expect(reports.choice, isFalse);

    final working = ProblemReports(available: false);
    await working.load();
    expect(working.choice, isNull);
  });

  test('leaves what was entered, read or typed out of every kind of error', () async {
    final errors = <Object>[
      StateError(_secret),
      ArgumentError.value(_secret, _secret, _secret),
      FormatException(_secret, _secret),
      Exception(_secret),
      FileSystemException(_secret, _secret, const OSError('broken', 5)),
      PlatformException(code: 'KeyStoreException', message: _secret, details: _secret),
      PlatformException(code: _secret),
      FlutterError(_secret),
      _secret,
      BadAnswer(503),
      const GoogleSignInException(code: GoogleSignInExceptionCode.clientConfigurationError, description: 'ya29.token'),
    ];
    for (final error in errors) {
      // Not more than five come from one.
      final one = ProblemReports(available: true, configure: (options) => options.transport = sent);
      await one.choose(true);
      one.report(error, StackTrace.current, 'test.area');
      await events();
      await one.choose(false);
    }
    final all = (await events()).join('\n');
    expect('"type":"event"'.allMatches(all), hasLength(errors.length));
    for (final word in _secrets) {
      expect(all, isNot(contains(word)));
    }
    for (final kept in ['errno 5', 'KeyStoreException', 'Answered 503', 'clientConfigurationError', 'test.area']) {
      expect(all, contains(kept));
    }
    expect(all, contains('"infer_ip":"never"'));
    expect('"user":{"geo":{}}'.allMatches(all), hasLength(errors.length));
    for (final left in ['breadcrumbs', 'server_name', '"extra"', 'message']) {
      expect(all, isNot(contains(left)));
    }
  });

  test('sends each cause once, and at most five', () async {
    await reports.choose(true);
    for (var i = 0; i < 20; i++) {
      reports.report(BadAnswer(500), StackTrace.current, 'same');
    }
    expect(await events(), hasLength(1));
    for (var i = 0; i < 20; i++) {
      reports.report(BadAnswer(500 + i), StackTrace.current, 'other');
    }
    expect(await events(), hasLength(5));
  });

  test('reports what fails while it is drawn', () async {
    await reports.choose(true);
    FlutterError.reportError(
      FlutterErrorDetails(exception: FlutterError('setState() called after dispose(): $_secret')),
    );
    final all = (await events()).join('\n');
    expect(all, allOf(contains('setState() called after dispose'), isNot(contains('Klinik'))));
  });

  test('takes no connection, a full phone and a refusal for no fault', () {
    for (final error in [
      DriveUnavailable(),
      SignInExpired(),
      ClientException('offline'),
      const SocketException('offline'),
      const FileSystemException('', '', OSError('', 28)),
      PlatformException(code: 'camera_access_denied'),
      PlatformException(code: 'photo_access_denied'),
      const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
    ]) {
      expect(ProblemReports.expected(error), isTrue, reason: '$error');
    }
  });

  testWidgets('asks once on Home', (tester) async {
    problemReports = reports;
    addTearDown(() => problemReports = ProblemReports());
    final app = (await tester.runAsync(freshApp))!;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: const MaterialApp(home: Scaffold(body: AccountHint())),
      ),
    );
    expect(find.text('Help fix problems?'), findsOneWidget);
    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    expect(find.text('Help fix problems?'), findsNothing);
    expect(reports.choice, isFalse);
  });

  test('times hold the kind of device and the version, nothing else', () {
    final metric = SentryDistributionMetric(
      timestamp: DateTime.now(),
      name: 'app.start',
      value: 5,
      traceId: SentryId.newId(),
      attributes: {
        'device.model': SentryAttribute.string('Pixel 9'),
        'user.id': SentryAttribute.string(_secret),
        'server.address': SentryAttribute.string(_secret),
      },
    );
    expect(ProblemReports.cleanMetric(metric).attributes.keys, ['device.model']);
  });
}
