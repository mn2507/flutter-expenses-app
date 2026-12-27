import 'dart:typed_data';

import 'package:sembast/blob.dart';
import 'package:sembast_web/sembast_web.dart';

Future<Database> openAppDatabase() =>
    databaseFactoryWeb.openDatabase('expense_tracker');

// In the browser, receipt photos live in their own IndexedDB database so
// they are only read when a receipt is opened.

Database? _files;
final _store = StoreRef<String, Blob>('attachments');

Future<Database> _db() async =>
    _files ??= await databaseFactoryWeb.openDatabase('expense_tracker_files');

Future<void> writeAttachment(String id, Uint8List bytes) async {
  await _store.record(id).put(await _db(), Blob(bytes));
}

Future<Uint8List?> readAttachment(String id) async {
  final blob = await _store.record(id).get(await _db());
  return blob?.bytes;
}

Future<void> removeAttachment(String id) async {
  await _store.record(id).delete(await _db());
}
