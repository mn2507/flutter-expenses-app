import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../app_lock_web.dart';
import 'drive.dart';

/// Google access in the browser. A page on its own can only get access for an
/// hour at a time, so the small server that hosts the web app (see `server/`)
/// renews it. The permission itself stays in this browser, in an encrypted
/// cookie that no script can read.
class GoogleAuth {
  String? _token;
  DateTime _expires = DateTime(0);

  static bool get supported => true;

  static const _started = 'signing-in';

  /// Whether the page was just opened by coming back from Google: true after
  /// signing in, false when that was refused or failed, null otherwise.
  static bool? takeReturn() {
    final result = Uri.base.queryParameters['signin'];
    if (result == null) return null;
    web.window.history.replaceState(web.window.history.state, '', Uri.base.path);
    // Any site can link to this address. Only a sign-in started here counts.
    final started = web.window.localStorage.getItem(_started) != null;
    web.window.localStorage.removeItem(_started);
    return started ? result == 'done' : null;
  }

  /// Leaves for Google. The page opens again afterwards, see [takeReturn].
  Future<bool> signIn() {
    web.window.localStorage.setItem(_started, 'yes');
    web.window.location.assign(Uri.base.resolve('/auth/login').toString());
    return Completer<bool>().future;
  }

  Future<String> token({bool renew = false}) async {
    final now = DateTime.now();
    if (_token != null && !renew && now.isBefore(_expires)) return _token!;
    _token = null;
    final http.Response r;
    try {
      r = await _post('/auth/token', {'X-Lock': ?WebStorage.session});
    } catch (_) {
      throw DriveUnavailable();
    }
    if (r.statusCode == 401) throw SignInExpired();
    if (r.statusCode != 200) throw DriveUnavailable();
    final body = jsonDecode(r.body) as Map<String, Object?>;
    _expires = now.add(Duration(seconds: (body['expires_in']! as int) - 60));
    return _token = body['access_token']! as String;
  }

  /// Asks the server, one request at a time across all open tabs. An answer to
  /// an earlier request could otherwise bring the cookie back after signing out.
  Future<http.Response> _post(String path, [Map<String, String>? headers]) async {
    late http.Response response;
    Future<void> send() async {
      response = await http.post(Uri.base.resolve(path), headers: headers).timeout(const Duration(seconds: 30));
    }

    await web.window.navigator.locks.request('auth', ((web.Lock? _) => send().toJS).toJS).toDart;
    return response;
  }

  Future<void> signOut() async {
    _token = null;
    try {
      final r = await _post('/auth/logout');
      if (r.statusCode == 204) return;
    } catch (_) {}
    throw DriveUnavailable();
  }
}
