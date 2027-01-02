import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum SpeechProblem { unavailable, permission, language, nothing, failed }

/// Turns one spoken sentence into text on the phone itself (Speech.kt). The
/// sound is not kept and does not leave the phone. Where that can't be
/// promised, which is everywhere but on newer Android phones, it is not
/// offered.
abstract final class Speech {
  static const _channel = MethodChannel('expense_tracker/speech');

  static Future<bool> available() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Listens for one sentence. [onDone] gets what was heard in up to five ways,
  /// the likeliest first. The [expected] words help to tell names apart, and
  /// like the sound they stay on the phone.
  static Future<void> start({
    required List<String> expected,
    required ValueChanged<String> onPartial,
    required ValueChanged<List<String>> onDone,
    required ValueChanged<SpeechProblem> onProblem,
  }) async {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'partial':
          onPartial((call.arguments as List).cast<String>().firstOrNull ?? '');
        case 'done':
          onDone((call.arguments as List).cast<String>());
        case 'error':
          onProblem(SpeechProblem.values.byName(call.arguments as String));
      }
    });
    await _channel.invokeMethod<void>('start', {'expected': expected});
  }

  /// Lets go of the microphone.
  static Future<void> stop() async {
    _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('stop');
  }
}
