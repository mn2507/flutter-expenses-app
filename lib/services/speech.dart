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

  static Future<void> start({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onDone,
    required ValueChanged<SpeechProblem> onProblem,
  }) async {
    _channel.setMethodCallHandler((call) async {
      final text = call.arguments as String;
      switch (call.method) {
        case 'partial':
          onPartial(text);
        case 'done':
          onDone(text);
        case 'error':
          onProblem(SpeechProblem.values.byName(text));
      }
    });
    await _channel.invokeMethod<void>('start');
  }

  /// Lets go of the microphone.
  static Future<void> stop() async {
    _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('stop');
  }
}
