import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Unlocking the app with the device's fingerprint, face or screen lock.
abstract final class AppLock {
  static final _auth = LocalAuthentication();

  static bool get _platformSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Whether this device has a screen lock or biometrics to unlock with.
  static Future<bool> available() async {
    if (!_platformSupported) return false;
    try {
      return await _auth.isDeviceSupported();
    } on PlatformException {
      return false;
    } on LocalAuthException {
      return false;
    }
  }

  static Future<bool> unlock({String reason = 'Unlock your expenses'}) async {
    if (!_platformSupported) return true;
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } on PlatformException {
      return false;
    } on LocalAuthException {
      return false;
    }
  }
}
