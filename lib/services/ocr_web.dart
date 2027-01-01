import 'dart:convert';
import 'dart:js_interop';

import '../logic/receipt_parser.dart';

/// In `web/page.js`.
@JS('readReceiptText')
external JSPromise<JSString> _readReceiptText(String url);

/// Text recognition runs inside the browser.
bool get ocrAvailable => true;

/// Reads the text on a receipt photo and returns it row by row so each price
/// sits next to its item.
Future<String> recognizeReceiptText(String imagePath) async {
  final lines = jsonDecode((await _readReceiptText(imagePath).toDart).toDart) as List;
  double at(Object? v) => (v! as num).toDouble();
  return rowsFromLines([
    for (final l in lines.cast<List<Object?>>()) OcrLine(l[0]! as String, at(l[1]), at(l[2]), at(l[3]), at(l[4])),
  ]);
}

/// Browsers have no document camera.
Future<List<String>?> scanPages() async => null;
