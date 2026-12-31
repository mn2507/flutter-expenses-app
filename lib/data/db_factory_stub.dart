import 'dart:typed_data';

import 'package:sembast/sembast.dart';

Future<Database> openAppDatabase() => throw UnsupportedError('No database on this platform');

bool get storageProtected => throw UnsupportedError('No database on this platform');

Future<void> writeAttachment(String id, Uint8List bytes) => throw UnsupportedError('No file storage on this platform');

Future<Uint8List?> readAttachment(String id) => throw UnsupportedError('No file storage on this platform');

Future<void> removeAttachment(String id) => throw UnsupportedError('No file storage on this platform');

Future<void> keepAttachments(Set<String> ids) => throw UnsupportedError('No file storage on this platform');

void restartOtherTabs() {}
