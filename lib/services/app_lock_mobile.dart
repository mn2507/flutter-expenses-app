import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Unlocking the app with the device's fingerprint, face or screen lock.
abstract final class AppLock {
  static final _auth = LocalAuthentication();
  static const _channel = MethodChannel('expense_tracker/quick');

  static bool get _platformSupported =>
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether the user already unlocked while the app was starting.
  static bool get unlockedAtStart => false;

  /// What to know before turning the lock on, if anything.
  static String? get turnOnNote => null;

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

  /// Gets the lock ready to use. Returns false when the user cancels.
  static Future<bool> turnOn() => unlock(reason: 'Confirm to turn on the app lock');

  /// Called once the setting that turns the lock on or off is saved.
  static Future<void> apply() async {}

  /// Keeps the app's content out of screenshots, screen recordings and the
  /// list of recent apps. Only Android offers this.
  static Future<void> setPrivate(bool on) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setPrivate', {'on': on});
    } on MissingPluginException {
      // No Android activity, as in tests.
    }
  }
}
