import 'dart:io';

import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../problem_reports.dart';
import 'drive.dart';

/// Google access on phones, kept and renewed by the phone's own Google
/// services.
class GoogleAuth {
  bool _ready = false;
  String? _token;

  /// Whether this device can sign in with Google.
  static bool get supported => Platform.isAndroid || Platform.isIOS;

  /// Null on phones: signing in never leaves the app.
  static bool? takeReturn() => null;

  Future<String?> _authorize({required bool ask}) async {
    final google = GoogleSignInPlatform.instance;
    if (!_ready) {
      await google.init(const InitParameters());
      _ready = true;
    }
    final result = await google.clientAuthorizationTokensForScopes(
      ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: const [DriveFolder.scope],
          userId: null,
          email: null,
          promptIfUnauthorized: ask,
        ),
      ),
    );
    return _token = result?.accessToken;
  }

  /// Asks the user to choose an account. Returns false when they cancel.
  Future<bool> signIn() async {
    try {
      return await _authorize(ask: true) != null;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
  }

  Future<String> token({bool renew = false}) async {
    final old = _token;
    if (old != null && !renew) return old;
    try {
      if (old != null) {
        _token = null;
        await GoogleSignInPlatform.instance.clearAuthorizationToken(ClearAuthorizationTokenParams(accessToken: old));
      }
      return await _authorize(ask: false) ?? (throw SignInExpired());
    } on GoogleSignInException catch (e, stack) {
      // Without a connection Google services cannot say whether access holds.
      if (e.code != GoogleSignInExceptionCode.unknownError) problemReports.report(e, stack, 'account.token');
      throw DriveUnavailable();
    }
  }

  Future<void> signOut() async {
    _token = null;
    try {
      await GoogleSignInPlatform.instance.signOut(const SignOutParams());
    } on GoogleSignInException {
      // Nothing is kept here either way.
    }
  }
}
