import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;

import '../logic/receipt_parser.dart';

/// On-device text recognition is available on Android and iOS. On iOS its model is added to the app by hand
/// (docs/ios-setup.md), and without it the recognizer would stop the app.
bool get ocrAvailable =>
    Platform.isAndroid ||
    (Platform.isIOS &&
        Directory(p.join(p.dirname(Platform.resolvedExecutable), 'LatinOCRResources.bundle')).existsSync());

/// Reads the text on a receipt photo, entirely on the device, and returns it
/// row by row so each price sits next to its item.
Future<String> recognizeReceiptText(String imagePath) async {
  if (!ocrAvailable) return '';
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final result = await recognizer.processImage(InputImage.fromFilePath(imagePath));
    final lines = [
      for (final block in result.blocks)
        for (final line in block.lines)
          OcrLine(
            line.text,
            line.boundingBox.left,
            line.boundingBox.top,
            line.boundingBox.right,
            line.boundingBox.bottom,
          ),
    ];
    return rowsFromLines(lines);
  } finally {
    await recognizer.close();
  }
}
