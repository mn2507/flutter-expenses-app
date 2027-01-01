import 'dart:js_interop';
import 'dart:typed_data';

const mayHaveDocumentCamera = false;

// These are in `web/page.js`.
@JS('openTextModel')
external JSPromise<JSObject> _open(String name);
@JS('runTextModel')
external JSPromise<JSArray<JSObject>> _run(JSObject session, JSFloat32Array input, JSArray<JSNumber> shape);
@JS('closeTextModel')
external JSPromise<JSAny?> _close(JSObject session);

/// One of the models in assets/ocr.
class TextModel {
  TextModel._(this._session);

  static Future<TextModel> open(String name) async => TextModel._(await _open(name).toDart);

  final JSObject _session;

  /// What it makes of [input], one list for each of its outputs.
  Future<List<List<num>>> run(Float32List input, List<int> shape) async {
    final out = await _run(_session, input.toJS, [for (final n in shape) n.toJS].toJS).toDart;
    return [
      for (final list in out.toDart)
        list.isA<JSInt32Array>() ? (list as JSInt32Array).toDart : (list as JSFloat32Array).toDart,
    ];
  }

  Future<void> close() => _close(_session).toDart;
}
