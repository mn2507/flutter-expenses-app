import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The user has not allowed the camera.
class CameraRefused implements Exception {}

/// There is none, or this build can't reach it.
class CameraMissing implements Exception {}

/// The camera on the back of the phone, with what it sees in [preview].
class LiveCamera {
  LiveCamera._(this._camera);

  static Future<LiveCamera> open() async {
    CameraController? camera;
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraMissing();
      camera = CameraController(
        all.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => all.first),
        ResolutionPreset.ultraHigh,
        enableAudio: false,
      );
      await camera.initialize();
      // Sharp enough to read, and small enough to keep with the entry.
      await camera.setJpegImageQuality(80);
      return LiveCamera._(camera);
    } catch (e) {
      await camera?.dispose();
      if (e is MissingPluginException) throw CameraMissing();
      if (e is CameraException && e.code.toLowerCase().contains('denied')) throw CameraRefused();
      rethrow;
    }
  }

  final CameraController _camera;

  bool get hasLight => true;

  /// Fills the space it is given.
  Widget get preview => ClipRect(
    child: FittedBox(
      fit: BoxFit.cover,
      // The size only sets the shape here.
      child: SizedBox(width: 400, child: CameraPreview(_camera)),
    ),
  );

  Future<XFile> take() => _camera.takePicture();

  Future<void> light(bool on) => _camera.setFlashMode(on ? FlashMode.torch : FlashMode.off);

  Future<void> close() => _camera.dispose();
}
