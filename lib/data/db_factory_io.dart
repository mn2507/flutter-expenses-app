import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';
import 'package:sembast/utils/sembast_import_export.dart';

import '../services/problem_reports.dart';
import 'vault.dart';

// The key is kept by the phone: in the Android Keystore or the iOS Keychain.
const _keyName = 'database-key';
const _keys = FlutterSecureStorage(
  // The default would delete the key, and with it every entry, on any error.
  aOptions: AndroidOptions(resetOnError: false),
  // Moves to a new iPhone with an encrypted backup, but not with a plain one.
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
);

/// Null only on a phone that cannot keep a key. Entries are then protected
/// by the phone's own encryption alone, as in earlier versions.
Vault? _vault;

bool get storageProtected => _vault != null;

Future<Directory> _root() async {
  final dir = await getApplicationDocumentsDirectory();
  return dir.create(recursive: true);
}

Future<Uint8List?> _readKey() async {
  final stored = await _keys.read(key: _keyName);
  return stored == null ? null : base64Decode(stored);
}

/// Makes the key, and only trusts it once it was read back.
Future<Uint8List?> _makeKey() async {
  try {
    final key = Vault.newKey();
    await _keys.write(key: _keyName, value: base64Encode(key));
    return const ListEquality<int>().equals(await _readKey(), key) ? key : null;
  } catch (e, stack) {
    debugPrint('This phone cannot keep a key: $e');
    problemReports.report(e, stack, 'storage.key.make');
    return null;
  }
}

Future<Database> openAppDatabase() async {
  _vault = null;
  final root = (await _root()).path;
  final plain = File(p.join(root, 'expense_tracker.db'));
  final sealed = File(p.join(root, 'whalespend.db'));

  if (await sealed.exists()) {
    // Not caught: when the phone fails to answer for now, the entries must
    // not be mistaken for lost ones.
    final key = await _readKey();
    if (key != null) {
      _vault = Vault(key);
      final db = await databaseFactoryIo.openDatabase(sealed.path, codec: _vault!.codec);
      // Still here if the app was stopped right after encrypting it.
      if (await plain.exists()) await plain.delete();
      _sealOldPhotos();
      return db;
    }
    // The file came here without its key, from a backup of another phone. It
    // cannot be read anymore. Google Drive or a saved backup still can.
    problemReports.report(StateError('No key'), StackTrace.current, 'storage.key.gone');
    await sealed.rename(p.join(root, 'unreadable-${DateTime.now().millisecondsSinceEpoch}.db'));
  }

  Uint8List? key;
  try {
    key = await _readKey();
  } catch (e, stack) {
    debugPrint('Could not read the key: $e');
    problemReports.report(e, stack, 'storage.key.read');
  }
  key ??= await _makeKey();
  if (key == null) return databaseFactoryIo.openDatabase(plain.path);
  _vault = Vault(key);
  if (await plain.exists()) await _sealDatabase(plain, sealed, _vault!);
  final db = await databaseFactoryIo.openDatabase(sealed.path, codec: _vault!.codec);
  _sealOldPhotos();
  return db;
}

/// Turns the unencrypted database of earlier versions into an encrypted one.
/// The old file goes only once the new one is complete and was compared.
Future<void> _sealDatabase(File plain, File sealed, Vault vault) async {
  final part = '${sealed.path}.part';
  await databaseFactoryIo.deleteDatabase(part);
  final old = await databaseFactoryIo.openDatabase(plain.path);
  final content = await exportDatabase(old);
  await old.close();

  await (await importDatabase(content, databaseFactoryIo, part, codec: vault.codec)).close();
  final copy = await databaseFactoryIo.openDatabase(part, codec: vault.codec);
  final copied = await exportDatabase(copy);
  await copy.close();
  if (!const DeepCollectionEquality().equals(content['stores'], copied['stores'])) {
    throw StateError('The encrypted copy of the entries is not complete');
  }
  await File(part).rename(sealed.path);
  await plain.delete();
}

// Receipt photos are files next to the database, so the database itself
// stays small and fast to open. Those in `attachments` are not encrypted.

Future<File> _file(String folder, String id) async => File(p.join((await _root()).path, folder, id));

/// Encrypts the photos of earlier versions, one by one while the app is in use.
Future<void> _sealOldPhotos() async {
  try {
    final old = Directory(p.join((await _root()).path, 'attachments'));
    if (!await old.exists()) return;
    await for (final f in old.list()) {
      if (f is! File) continue;
      await writeAttachment(p.basename(f.path), await f.readAsBytes());
    }
    await old.delete(recursive: true);
  } catch (e, stack) {
    // What is left can still be read, and is tried again next time.
    debugPrint('Could not encrypt all photos yet: $e');
    problemReports.report(e, stack, 'storage.photos');
  }
}

Future<void> writeAttachment(String id, Uint8List bytes) async {
  final vault = _vault;
  final old = await _file('attachments', id);
  if (vault == null) {
    await old.parent.create(recursive: true);
    await old.writeAsBytes(bytes, flush: true);
    return;
  }
  final file = await _file('photos', id);
  await file.parent.create(recursive: true);
  final part = File('${file.path}.part');
  await part.writeAsBytes(await vault.seal(bytes, context: id), flush: true);
  await part.rename(file.path);
  if (await old.exists()) await old.delete();
}

Future<Uint8List?> readAttachment(String id) async {
  final vault = _vault;
  final file = await _file('photos', id);
  if (vault != null && await file.exists()) {
    try {
      return await vault.open(await file.readAsBytes(), context: id);
    } catch (e, stack) {
      problemReports.report(e, stack, 'photo.open');
      return null;
    }
  }
  final old = await _file('attachments', id);
  return await old.exists() ? old.readAsBytes() : null;
}

Future<void> removeAttachment(String id) async {
  for (final folder in ['photos', 'attachments']) {
    final f = await _file(folder, id);
    if (await f.exists()) await f.delete();
  }
}

Future<void> keepAttachments(Set<String> ids) async {
  for (final folder in ['photos', 'attachments']) {
    final dir = Directory(p.join((await _root()).path, folder));
    if (!await dir.exists()) continue;
    await for (final f in dir.list()) {
      if (!ids.contains(p.basename(f.path))) await f.delete(recursive: true);
    }
  }
}

/// There is only one of the app on a phone.
void restartOtherTabs() {}
