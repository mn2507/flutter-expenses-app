import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../services/problem_reports.dart';
import '../../services/temp_files.dart';
import '../../state/providers.dart';
import '../theme.dart';
import 'adaptive.dart';
import 'private.dart';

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
    return await file?.readAsBytes();
  } catch (e, stack) {
    problemReports.report(e, stack, 'photo.pick');
    return null;
  } finally {
    await clearTempFiles();
  }
}

/// A photo that fills its place, or with no [size] shows all of it.
///
/// A receipt takes some 15 MB of memory at its full size, however small it is
/// shown. So a preview is only unpacked as large as it needs to be, and what
/// was unpacked is let go of as soon as it is off the screen.
class Photo extends StatefulWidget {
  const Photo(this.bytes, {super.key, this.size});

  final Uint8List bytes;

  /// The longer side of a preview.
  final double? size;

  @override
  State<Photo> createState() => _PhotoState();
}

class _PhotoState extends State<Photo> {
  ImageProvider? _image;

  void _load() {
    final size = widget.size;
    final full = MemoryImage(widget.bytes);
    // Twice the size keeps a long receipt sharp across its short side.
    final side = size == null ? null : (size * 2 * MediaQuery.devicePixelRatioOf(context)).round();
    final ImageProvider next = side == null
        ? full
        : ResizeImage(full, width: side, height: side, policy: ResizeImagePolicy.fit);
    if (next == _image) return;
    _image?.evict();
    _image = next;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(Photo old) {
    super.didUpdateWidget(old);
    _load();
  }

  @override
  void dispose() {
    _image?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Image(image: _image!, fit: widget.size == null ? null : BoxFit.cover, gaplessPlayback: true);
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
                  : Photo(bytes, size: size),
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
  final income = PrivateArea.isBlocked(context);
  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Receipt')),
        body: InteractiveViewer(maxScale: 6, child: Center(child: Photo(bytes))),
      ).private(PrivateScreen.entries, income: income),
    ),
  );
}
