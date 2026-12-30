import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/temp_files.dart';

/// Lets the user choose where to save [bytes] (a download in the browser).
/// Returns false when they cancel.
Future<bool> saveBytes(String fileName, String mimeType, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType);
  await clearTempFiles();
  return kIsWeb || uri != null;
}

/// Sends [bytes] as a file through the system share sheet. In the browser,
/// where sharing files is often unavailable, the file is downloaded instead.
Future<void> shareBytes(String fileName, String mimeType, Uint8List bytes) async {
  if (kIsWeb) {
    await saveBytes(fileName, mimeType, bytes);
    return;
  }
  keepTempFilesForSharing();
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
      fileNameOverrides: [fileName],
    ),
  );
}

/// Asks the user for one file and returns its content, or null if cancelled.
Future<Uint8List?> pickFileBytes(List<String> extensions) async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: extensions);
  if (files.isEmpty) return null;
  final bytes = await files.first.xFile.readAsBytes();
  await clearTempFiles();
  return bytes;
}
