import 'dart:js_interop';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/widgets.dart';

// These are in `web/page.js`. The camera plugin is not used here: it starts
// every camera of the phone in turn before the first picture, and mirrors what
// a browser doesn't say is at the back.
@JS('openCamera')
external JSPromise<_Opened> _open();
@JS('takePicture')
external JSPromise<JSUint8Array> _take(JSObject video);

extension type _Opened._(JSObject _) implements JSObject {
  /// Why it could not be opened: refused, missing or something else.
  external String? get problem;
  external JSObject get video;
  external bool get hasLight;
  external void show(JSObject parent);
  external JSPromise<JSAny?> light(bool on);
  external void close();
}

class CameraRefused implements Exception {}

class CameraMissing implements Exception {}

class LiveCamera {
  LiveCamera._(this._camera);

  static Future<LiveCamera> open() async {
    final camera = await _open().toDart;
    return switch (camera.problem) {
      null => LiveCamera._(camera),
      'refused' => throw CameraRefused(),
      'missing' => throw CameraMissing(),
      final other => throw Exception(other),
    };
  }

  final _Opened _camera;

  bool get hasLight => _camera.hasLight;

  late final Widget preview = HtmlElementView.fromTagName(
    tagName: 'div',
    onElementCreated: (div) => _camera.show(div as JSObject),
  );

  Future<XFile> take() async => XFile.fromData((await _take(_camera.video).toDart).toDart, mimeType: 'image/jpeg');

  Future<void> light(bool on) => _camera.light(on).toDart;

  Future<void> close() async => _camera.close();
}
