import 'dart:async';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/live_camera.dart' if (dart.library.js_interop) '../../services/live_camera_web.dart';
import '../../services/problem_reports.dart';
import '../theme.dart';

/// Whether there is a camera to hold over a receipt. A computer's looks at
/// whoever sits there, so a browser on one starts with choosing a picture.
bool get hasViewfinder =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// The camera, live, with one button that takes the picture. Around it are the
/// other ways to add: [onChoose] for pictures that exist already, and [onPaste]
/// for text.
class Viewfinder extends StatefulWidget {
  const Viewfinder({
    super.key,
    required this.onTaken,
    required this.onChoose,
    required this.onPaste,
    required this.onClose,
    this.message,
  });

  final ValueChanged<XFile> onTaken;
  final VoidCallback onChoose;
  final VoidCallback onPaste;
  final VoidCallback onClose;

  /// Why the last picture could not be used.
  final String? message;

  @override
  State<Viewfinder> createState() => _ViewfinderState();
}

class _ViewfinderState extends State<Viewfinder> with WidgetsBindingObserver {
  LiveCamera? _camera;
  String? _problem;
  bool _starting = false;
  bool _taking = false;
  bool _light = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (hasViewfinder) _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.close();
    super.dispose();
  }

  /// Other apps can only use the camera while this one doesn't.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!hasViewfinder || _starting) return;
    if (state == AppLifecycleState.resumed && _camera == null) _start();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      final camera = _camera;
      setState(() {
        _camera = null;
        _light = false;
      });
      camera?.close();
    }
  }

  Future<void> _start() async {
    _starting = true;
    try {
      final camera = await LiveCamera.open();
      // Left in the meantime.
      if (!mounted) return await camera.close();
      setState(() {
        _camera = camera;
        _problem = null;
      });
    } catch (e, stack) {
      final refused = e is CameraRefused;
      if (!refused && e is! CameraMissing) problemReports.report(e, stack, 'scan.camera');
      if (!mounted) return;
      setState(
        () => _problem = refused
            ? 'Whalespend may not use the camera. Allow it in the settings of your ${kIsWeb ? 'browser' : 'phone'}, '
                  'or choose a picture.'
            : 'The camera could not be opened. You can choose a picture instead.',
      );
    } finally {
      _starting = false;
    }
  }

  Future<void> _take() async {
    final camera = _camera;
    if (camera == null || _taking) return;
    setState(() => _taking = true);
    HapticFeedback.mediumImpact();
    try {
      final picture = await camera.take();
      if (mounted) widget.onTaken(picture);
    } catch (e, stack) {
      problemReports.report(e, stack, 'scan.camera');
      if (mounted) setState(() => _problem = 'The picture could not be taken. Try again, or choose one.');
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _switchLight() async {
    final on = !_light;
    try {
      await _camera?.light(on);
      if (mounted) setState(() => _light = on);
    } catch (_) {
      // Not every camera has one.
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final message = _problem ?? widget.message;
    const white = Colors.white;
    Widget round(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: white, size: 28),
              const SizedBox(height: 4),
              Text(
                label,
                style: context.text.labelMedium?.copyWith(color: white),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );

    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ?camera?.preview,
          // The buttons are white, and so are most receipts.
          const Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 140,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: white),
                      tooltip: 'Close',
                      onPressed: widget.onClose,
                    ),
                    const Spacer(),
                    if (camera != null && camera.hasLight)
                      IconButton(
                        icon: Icon(_light ? Icons.flash_on_rounded : Icons.flash_off_rounded, color: white),
                        tooltip: _light ? 'Light off' : 'Light on',
                        onPressed: _switchLight,
                      ),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: message == null && hasViewfinder
                        ? null
                        : Padding(
                            padding: const EdgeInsets.all(32),
                            child: DecoratedBox(
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Text(
                                  message ?? 'Choose a picture of a receipt, or a screenshot of a payment.',
                                  style: context.text.bodyLarge?.copyWith(color: white),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
                DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black54],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    child: Row(
                      children: [
                        round(Icons.photo_library_rounded, 'Pictures', widget.onChoose),
                        if (hasViewfinder)
                          Tooltip(
                            message: 'Take the picture',
                            child: GestureDetector(
                              onTap: _take,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: 78,
                                height: 78,
                                padding: EdgeInsets.all(_taking ? 12 : 6),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: white, width: 4),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: camera == null ? Colors.white38 : white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        round(Icons.content_paste_rounded, 'Paste text', widget.onPaste),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
