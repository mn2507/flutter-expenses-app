import 'package:http/http.dart' as http;
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:web/web.dart' as web;

/// Also read by `web/reports.js`, which watches the page around the app.
const _key = 'reports';

Future<bool?> readChoice() async => switch (web.window.localStorage.getItem(_key)) {
  'on' => true,
  'off' => false,
  _ => null,
};

Future<void> start(String dsn) async => web.window.localStorage.setItem(_key, 'on');

Future<void> stop() async => web.window.localStorage.setItem(_key, 'off');

Transport? get transport => _OwnServer();

/// Sends reports to the server the page came from, which passes them on. So
/// Sentry never sees where they come from, and the page needs to reach nobody
/// else.
class _OwnServer implements Transport {
  @override
  Future<SentryId?> send(SentryEnvelope envelope) async {
    final body = <int>[];
    await envelope.envelopeStream(SentryOptions()).forEach(body.addAll);
    try {
      await http.post(Uri.base.resolve('/api/problem'), body: body);
    } catch (_) {
      // Without a connection it is left out.
    }
    return envelope.header.eventId;
  }
}
