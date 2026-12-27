import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';

Future<Directory> _root() async {
  final dir = await getApplicationDocumentsDirectory();
  return dir.create(recursive: true);
}

Future<Database> openAppDatabase() async {
  final dir = await _root();
  return databaseFactoryIo.openDatabase(p.join(dir.path, 'expense_tracker.db'));
}

// Receipt photos are kept as plain files next to the database so the
// database itself stays small and fast to open.

Future<File> _file(String id) async {
  final dir = Directory(p.join((await _root()).path, 'attachments'));
  await dir.create(recursive: true);
  return File(p.join(dir.path, id));
}

Future<void> writeAttachment(String id, Uint8List bytes) async {
  await (await _file(id)).writeAsBytes(bytes, flush: true);
}

Future<Uint8List?> readAttachment(String id) async {
  final f = await _file(id);
  return await f.exists() ? f.readAsBytes() : null;
}

Future<void> removeAttachment(String id) async {
  final f = await _file(id);
  if (await f.exists()) await f.delete();
}
