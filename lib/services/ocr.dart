import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../logic/receipt_parser.dart';
import '../logic/text_finder.dart';
import 'ocr_runtime.dart' if (dart.library.js_interop) 'ocr_runtime_web.dart';

/// The models every receipt needs, one that finds text and one that reads it.
Future<(TextModel, _Reader)>? _models;
Future<void> _reading = Future.value();

Future<(TextModel, _Reader)> _openModels() async => (await TextModel.open('find'), await _Reader.open('main'));

/// Gets the models ready while the user is still aiming the camera, so that
/// reading starts as soon as the picture is taken. Call [endReading] after.
void prepareReading() {
  final opening = _models ??= _openModels();
  // Reading tries again, and says what went wrong.
  opening.then<void>(
    (_) {},
    onError: (_) {
      if (identical(_models, opening)) _models = null;
    },
  );
}

/// Frees the memory that the models take.
Future<void> endReading() async {
  final open = _models;
  _models = null;
  if (open == null) return;
  // One may still be in the middle of a picture.
  await _reading;
  try {
    final (find, main) = await open;
    await find.close();
    await main.close();
  } catch (_) {
    // They never opened.
  }
}

/// Reads the text on a receipt photo, printed or handwritten and in whichever
/// language, entirely on the device, and returns it row by row so each price
/// sits next to its item.
///
/// The models are in assets/ocr, which says where they come from.
Future<String> recognizeReceiptText(Uint8List photo) {
  final text = _recognize(photo);
  _reading = text.then<void>((_) {}, onError: (_) {});
  return text;
}

Future<String> _recognize(Uint8List photo) async {
  prepareReading();
  final models = _models!;
  final image = (await (await ui.instantiateImageCodec(photo)).getNextFrame()).image;
  final Pixels small, large;
  try {
    small = await _pixels(image, 1280, multipleOf: 32);
    large = await _pixels(image, 2400);
  } finally {
    image.dispose();
  }
  final (find, main) = await models;
  final boxes = await _findText(find, small, large);
  final lines = await _readLines(main, large, boxes);
  await _readOtherScript(large, lines);
  return rowsFromLines(
    straighten([
      for (final l in lines)
        if (l.text.isNotEmpty && l.sure > 0.5) OcrPiece(l.text, l.corners, confidence: l.sure),
    ]),
  );
}

class _Line {
  _Line(this.corners, this.text, this.sure);

  final List<Corner> corners;
  String text;
  double sure;

  double get length => corners[0].distanceTo(corners[1]);
}

/// [image] with its longer side at most [longest].
Future<Pixels> _pixels(ui.Image image, int longest, {int multipleOf = 1}) async {
  final scale = math.min(1, longest / math.max(image.width, image.height));
  int size(int v) => math.max(1, (v * scale / multipleOf).round()) * multipleOf;
  final width = size(image.width), height = size(image.height);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final scaled = await picture.toImage(width, height);
  picture.dispose();
  final bytes = await scaled.toByteData();
  scaled.dispose();
  return Pixels(bytes!.buffer.asUint8List(), width, height);
}

Future<List<List<Corner>>> _findText(TextModel model, Pixels small, Pixels large) async {
  final out = await model.run(pictureInput(small), [1, 3, small.height, small.width]);
  return findText(
    out.single.cast<double>(),
    small.width,
    small.height,
    large.width / small.width,
    large.height / small.height,
  );
}

/// A model that reads lines, with the letters it knows.
class _Reader {
  _Reader._(this._model, this._letters);

  static Future<_Reader> open(String name) async =>
      _Reader._(await TextModel.open(name), (await rootBundle.loadString('assets/ocr/$name.txt')).split('\n'));

  final TextModel _model;
  final List<String> _letters;

  Future<(String, double)> read(Pixels picture, List<Corner> corners) async {
    Future<(String, double)> at(double stretch) async {
      final (input, width) = lineInput(picture, corners, stretch: stretch);
      final out = await _model.run(input, [1, 3, lineHeight, width]);
      return lineText(out[0].cast<int>(), out[1].cast<double>(), _letters);
    }

    final plain = await at(1);
    if (plain.$2 >= 0.93) return plain;
    final wider = await at(1.5);
    return wider.$2 > plain.$2 ? wider : plain;
  }

  Future<void> close() => _model.close();
}

Future<List<_Line>> _readLines(_Reader reader, Pixels picture, List<List<Corner>> boxes) async {
  double length(List<Corner> c) => c[0].distanceTo(c[1]);
  List<Corner> turned(List<Corner> c) => [c[2], c[3], c[0], c[1]];
  // On a photo taken upside down, the long lines make sense the other way.
  final longest = [...boxes]..sort((a, b) => length(b).compareTo(length(a)));
  final read = <List<Corner>, (String, double)>{};
  var ahead = 0.0, back = 0.0;
  for (final box in longest.take(4)) {
    ahead += (read[box] = await reader.read(picture, box)).$2;
  }
  // Nothing can be 0.4 surer than this, so don't spend time on it.
  if (ahead < 3.6) {
    for (final box in longest.take(4)) {
      back += (await reader.read(picture, turned(box))).$2;
    }
  }
  final upsideDown = back > ahead + 0.4;
  final lines = <_Line>[];
  for (final box in boxes) {
    final corners = upsideDown ? turned(box) : box;
    final (text, sure) = (upsideDown ? null : read[box]) ?? await reader.read(picture, corners);
    lines.add(_Line(corners, text, sure));
  }
  return lines;
}

/// The scripts that the main model doesn't know, each with its own.
const _others = {
  'korean': r'[\uAC00-\uD7AF\u3131-\u318E]',
  'thai': r'[\u0E00-\u0E7F]',
  'devanagari': r'[\u0900-\u097F]',
  'tamil': r'[\u0B80-\u0BFF]',
  'arabic': r'[\u0600-\u06FF]',
};

/// Reads the lines again that the main model is unsure of, in the script they
/// are in if it is another.
Future<void> _readOtherScript(Pixels picture, List<_Line> lines) async {
  final unsure = [
    for (final l in lines)
      if (l.sure < 0.85) l,
  ]..sort((a, b) => b.length.compareTo(a.length));
  if (unsure.length < 2 || unsure.length < lines.length / 4) return;
  final sample = unsure.take(5).toList();
  _Reader? best;
  var most = 0.4;
  String? script;
  try {
    for (final MapEntry(key: name, value: letters) in _others.entries) {
      final reader = await _Reader.open(name);
      var sum = 0.0;
      for (final l in sample) {
        final (text, sure) = await reader.read(picture, l.corners);
        final own = RegExp(letters).allMatches(text).length;
        final foreign = RegExp('[A-Za-z]').allMatches(text).length;
        if (own > 0) sum += sure * own / (own + foreign);
      }
      if (sum / sample.length > most) {
        await best?.close();
        (best, most, script) = (reader, sum / sample.length, letters);
        if (most > 0.8) break;
      } else {
        await reader.close();
      }
    }
    if (best == null) return;
    for (final l in lines) {
      if (l.sure > 0.97) continue;
      final (text, sure) = await best.read(picture, l.corners);
      if (sure < l.sure && !(sure > 0.5 && text.contains(RegExp(script!)))) continue;
      // Arabic comes out from left to right, but for its numbers.
      l.text = script == _others['arabic']
          ? [for (final m in RegExp(r'[A-Za-z0-9][A-Za-z0-9.,:/-]*|[^]').allMatches(text)) m[0]!].reversed.join()
          : text;
      l.sure = sure;
    }
  } finally {
    await best?.close();
  }
}
