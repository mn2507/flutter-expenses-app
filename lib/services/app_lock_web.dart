/// Unlocking the web app. See app_lock_mobile.dart for what each part means.
abstract final class AppLock {
  static bool get unlockedAtStart => false;

  static String? get turnOnNote => null;

  static Future<bool> available() async => false;

  static Future<bool> unlock({String reason = ''}) async => true;

  static Future<bool> turnOn() async => false;

  static Future<void> apply() async {}

  static Future<void> setPrivate(bool on) async {}
}
