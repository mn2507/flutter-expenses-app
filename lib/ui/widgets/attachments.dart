import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/temp_files.dart';
import '../../state/providers.dart';
import '../theme.dart';
import 'adaptive.dart';

/// Loads the bytes of a stored receipt photo.
final attachmentProvider = FutureProvider.autoDispose.family<Uint8List?, String>(
  (ref, id) => ref.watch(dbProvider).readFile(id),
);

/// Whether this device can take a photo from inside the app.
bool get hasCamera =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Lets the user take a photo or choose one. Returns its bytes, shrunk to a
/// size that keeps receipts readable without filling the phone.
Future<Uint8List?> pickPhoto(BuildContext context) async {
  var source = ImageSource.gallery;
  if (hasCamera) {
    final chosen = await openSheet<ImageSource>(
      context,
      (context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
      scrollable: false,
    );
    if (chosen == null) return null;
    source = chosen;
  }
  try {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 1800, imageQuality: 80);
    final bytes = await file?.readAsBytes();
    await clearTempFiles();
    return bytes;
  } catch (_) {
    return null;
  }
}

/// A small square preview of a stored photo that opens full screen.
class AttachmentThumb extends ConsumerWidget {
  const AttachmentThumb(this.id, {super.key, this.size = 72, this.onRemove});

  final String id;
  final double size;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentProvider(id)).value;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: bytes == null ? null : () => showPhoto(context, bytes),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: size,
              height: size,
              color: context.scheme.surfaceContainerHighest,
              child: bytes == null
                  ? Icon(Icons.image_rounded, color: context.scheme.onSurfaceVariant)
                  : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: -6,
            right: -6,
            child: GestureDetector(
              onTap: onRemove,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: context.scheme.inverseSurface,
                child: Icon(Icons.close_rounded, size: 14, color: context.scheme.onInverseSurface),
              ),
            ),
          ),
      ],
    );
  }
}

/// Shows a photo full screen with pinch to zoom.
void showPhoto(BuildContext context, Uint8List bytes) {
  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Receipt')),
        body: InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(bytes))),
      ),
    ),
  );
}
