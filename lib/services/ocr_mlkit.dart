import 'dart:io';
import 'dart:math' show Point;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;

import '../logic/receipt_parser.dart';
import 'problem_reports.dart';

/// On-device text recognition is available on Android and iOS. On iOS its model is added to the app by hand
/// (docs/ios-setup.md), and without it the recognizer would stop the app.
bool get ocrAvailable =>
    Platform.isAndroid ||
    (Platform.isIOS &&
        Directory(p.join(p.dirname(Platform.resolvedExecutable), 'LatinOCRResources.bundle')).existsSync());

/// The readers that are part of the Android app (android/app/build.gradle.kts).
const _scripts = {
  OcrScript.chinese: TextRecognitionScript.chinese,
  OcrScript.japanese: TextRecognitionScript.japanese,
  OcrScript.korean: TextRecognitionScript.korean,
  OcrScript.devanagari: TextRecognitionScript.devanagiri,
};

/// Reads the text on a receipt photo, entirely on the device and in whichever
/// of these languages it is, and returns it row by row so each price sits next
/// to its item.
Future<String> recognizeReceiptText(String imagePath) async {
  if (!ocrAvailable) return '';
  final latin = await _read(imagePath, TextRecognitionScript.latin);
  final others = <OcrScript, List<OcrPiece>>{};
  if (Platform.isAndroid) {
    // One after the other: each works with a copy of the whole photo.
    for (final e in _scripts.entries) {
      try {
        others[e.key] = await _read(imagePath, e.value);
      } catch (e, stack) {
        // The others may still read it.
        problemReports.report(e, stack, 'scan.script');
      }
    }
  }
  return rowsFromLines(straighten(mergeScripts(latin, others)));
}

Future<List<OcrPiece>> _read(String imagePath, TextRecognitionScript script) async {
  final recognizer = TextRecognizer(script: script);
  try {
    final result = await recognizer.processImage(InputImage.fromFilePath(imagePath));
    return [
      for (final block in result.blocks)
        for (final line in block.lines)
          OcrPiece(line.text, [
            for (final c in line.cornerPoints) Point(c.x.toDouble(), c.y.toDouble()),
          ], confidence: line.confidence ?? 1),
    ];
  } finally {
    await recognizer.close();
  }
}

/// Opens the phone's document camera, which finds the edges of a receipt, cuts
/// it out, straightens it and removes shadows. Returns the pictures taken, none
/// when the user left it, or null where there is no such camera.
Future<List<String>?> scanPages() async {
  if (!Platform.isAndroid) return null;
  final scanner = DocumentScanner(options: DocumentScannerOptions(pageLimit: 10));
  try {
    return (await scanner.scanDocument()).images ?? const [];
  } on Exception catch (e) {
    if ('$e'.contains('cancelled')) return const [];
    // It comes with Google Play services, which some phones don't have.
    debugPrint('No document camera: $e');
    return null;
  } finally {
    await scanner.close();
  }
}
