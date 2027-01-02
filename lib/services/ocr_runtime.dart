import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

bool get mayHaveDocumentCamera => Platform.isAndroid;

/// One of the models in assets/ocr.
class TextModel {
  TextModel._(this._session);

  static Future<TextModel> open(String name) async =>
      TextModel._(await OnnxRuntime().createSessionFromAsset('assets/ocr/$name.onnx'));

  final OrtSession _session;

  /// What it makes of [input], one list for each of its outputs.
  Future<List<List<num>>> run(Float32List input, List<int> shape) async {
    final value = await OrtValue.fromList(input, shape);
    final out = await _session.run({_session.inputNames.first: value});
    await value.dispose();
    return [
      for (final name in _session.outputNames)
        await () async {
          final list = await out[name]!.asFlattenedList();
          await out[name]!.dispose();
          return list.cast<num>();
        }(),
    ];
  }

  Future<void> close() => _session.close();
}
