import 'package:uuid/uuid.dart';

typedef Json = Map<String, Object?>;

/// Something stored in the local database under its [id].
abstract class Entity {
  String get id;
  Json toJson();
}

const _uuid = Uuid();

String newId() => _uuid.v4();

// Lenient readers so data written by older versions or imported from a
// backup never crashes the app on a missing or mistyped field.

String str(Json j, String k, [String fallback = '']) {
  final v = j[k];
  return v is String ? v : fallback;
}

String? strOrNull(Json j, String k) {
  final v = j[k];
  return v is String && v.isNotEmpty ? v : null;
}

int integer(Json j, String k, [int fallback = 0]) {
  final v = j[k];
  return v is num ? v.round() : fallback;
}

int? integerOrNull(Json j, String k) {
  final v = j[k];
  return v is num ? v.round() : null;
}

double decimal(Json j, String k, [double fallback = 0]) {
  final v = j[k];
  return v is num ? v.toDouble() : fallback;
}

bool boolean(Json j, String k, [bool fallback = false]) {
  final v = j[k];
  return v is bool ? v : fallback;
}

DateTime dt(Json j, String k, [DateTime? fallback]) {
  final v = j[k];
  return (v is String ? DateTime.tryParse(v) : null) ?? fallback ?? DateTime.now();
}

DateTime? dtOrNull(Json j, String k) {
  final v = j[k];
  return v is String ? DateTime.tryParse(v) : null;
}

List<String> strings(Json j, String k) {
  final v = j[k];
  return v is List
      ? [
          for (final e in v)
            if (e is String) e,
        ]
      : <String>[];
}

List<T> objects<T>(Json j, String k, T Function(Json) fromJson) {
  final v = j[k];
  if (v is! List) return <T>[];
  return [
    for (final e in v)
      if (e is Map) fromJson(e.cast<String, Object?>()),
  ];
}

T enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// Local wall-clock timestamp without a zone suffix, so "8 pm on Friday"
/// stays 8 pm on Friday wherever the user travels.
String iso(DateTime d) => DateTime(d.year, d.month, d.day, d.hour, d.minute, d.second, d.millisecond).toIso8601String();
