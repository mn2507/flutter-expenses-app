import 'dart:typed_data';

import 'package:sembast/blob.dart';
import 'package:sembast_web/sembast_web.dart';

import '../services/app_lock_web.dart';

/// The app lock is what encrypts in a browser, and says so itself.
bool get storageProtected => true;

Future<Database> openAppDatabase() => WebStorage.openMain();

// In the browser, receipt photos live in their own IndexedDB database so
// they are only read when a receipt is opened.

Database? _files;
final _store = StoreRef<String, Blob>('attachments');

Future<Database> _db() async => _files ??= await WebStorage.open(WebStorage.files);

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

Future<void> keepAttachments(Set<String> ids) async {
  final db = await _db();
  final gone = [
    for (final id in await _store.findKeys(db))
      if (!ids.contains(id)) id,
  ];
  await _store.records(gone).delete(db);
}

void restartOtherTabs() => WebStorage.restartOtherTabs();
