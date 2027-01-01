import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/vault.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sembast/sembast_io.dart';

class _Folder extends PathProviderPlatform {
  _Folder(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

/// A phone whose key store fails.
class _NoKeys extends FlutterSecureStoragePlatform {
  static void install() => FlutterSecureStoragePlatform.instance = _NoKeys();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw PlatformException(code: 'keystore');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  AppDb? running;
  File file(String name) => File('${dir.path}/$name');

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('storage');
    PathProviderPlatform.instance = _Folder(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() async {
    await running?.close();
    running = null;
    await dir.delete(recursive: true);
  });

  /// Starts the app, after stopping it if it was running.
  Future<AppDb> open() async {
    await running?.close();
    running = null;
    return running = await AppDb.open();
  }

  /// Every byte the app left on the device, as text.
  String everything() => [
    for (final f in dir.listSync(recursive: true))
      if (f is File) latin1.decode(f.readAsBytesSync()),
  ].join('\n');

  /// What an earlier version of the app left behind.
  Future<void> oldInstall() async {
    final old = await databaseFactoryIo.openDatabase(file('expense_tracker.db').path);
    await stringMapStoreFactory.store('kv').record('device').put(old, {'id': 'abc'});
    final txns = stringMapStoreFactory.store(Stores.transactions);
    for (var i = 0; i < 50; i++) {
      await txns.record('t$i').put(old, {'id': 't$i', 'payee': 'Clinic', 'amount': i});
    }
    await StoreRef<String, String>('stamps').record('transactions/t1').put(old, '000000000000001-abc');
    await old.close();
    await file('attachments/photo-1').create(recursive: true);
    await file('attachments/photo-1').writeAsString('secret photo');
  }

  test('entries and photos are unreadable without the app', () async {
    final db = await open();
    await db.put(Stores.transactions, 't1', {'id': 't1', 'payee': 'Clinic'});
    await db.writeFile('photo-1', utf8.encode('secret photo'));
    expect(everything(), isNot(anyOf(contains('Clinic'), contains('secret photo'), contains('payee'))));

    final again = await open();
    expect(await again.get(Stores.transactions, 't1'), {'id': 't1', 'payee': 'Clinic'});
    expect(utf8.decode((await again.readFile('photo-1'))!), 'secret photo');
    expect(again.isProtected, isTrue);
  });

  test('an update encrypts what is there and keeps all of it', () async {
    await oldInstall();
    final db = await open();
    expect(await db.all(Stores.transactions), hasLength(50));
    expect(db.deviceId, 'abc');
    expect(db.wasStored(Stores.transactions, 't1'), isTrue);
    expect(utf8.decode((await db.readFile('photo-1'))!), 'secret photo');

    while (dir.listSync().any((f) => f.path.endsWith('attachments'))) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(utf8.decode((await db.readFile('photo-1'))!), 'secret photo');
    expect(everything(), isNot(anyOf(contains('Clinic'), contains('secret photo'))));
  });

  test('an update that was interrupted starts over', () async {
    await oldInstall();
    await file('whalespend.db.part').writeAsString('half a file');
    expect(await (await open()).all(Stores.transactions), hasLength(50));
  });

  test('a phone that cannot keep a key still opens its entries', () async {
    await oldInstall();
    _NoKeys.install();
    final db = await open();
    expect(await db.all(Stores.transactions), hasLength(50));
    await db.writeFile('photo-2', Uint8List.fromList([1, 2]));
    expect(await db.readFile('photo-2'), [1, 2]);
    // Settings then says so.
    expect(db.isProtected, isFalse);
  });

  test('when the phone does not answer, encrypted entries are left alone', () async {
    await (await open()).put(Stores.transactions, 't1', {'id': 't1'});
    final before = file('whalespend.db').readAsBytesSync();
    _NoKeys.install();
    await expectLater(open(), throwsA(anything));
    expect(file('whalespend.db').readAsBytesSync(), before);
  });

  test('the wrong key opens nothing and changes nothing', () async {
    await (await open()).put(Stores.transactions, 't1', {'id': 't1'});
    final before = file('whalespend.db').readAsBytesSync();
    FlutterSecureStorage.setMockInitialValues({'database-key': base64Encode(Vault.newKey())});
    await expectLater(open(), throwsA(anything));
    expect(file('whalespend.db').readAsBytesSync(), before);
  });

  test('entries that arrive without their key are set aside, not deleted', () async {
    await (await open()).put(Stores.transactions, 't1', {'id': 't1'});
    FlutterSecureStorage.setMockInitialValues({});
    expect(await (await open()).all(Stores.transactions), isEmpty);
    expect(dir.listSync().where((f) => f.path.contains('unreadable-')), hasLength(1));
  });

  test('the end of the file torn off by a crash loses only that entry', () async {
    final db = await open();
    await db.put(Stores.transactions, 't1', {'id': 't1'});
    await db.put(Stores.transactions, 't2', {'id': 't2'});
    final f = file('whalespend.db');
    final bytes = f.readAsBytesSync();
    f.writeAsBytesSync(bytes.sublist(0, bytes.length - 20));
    expect((await (await open()).all(Stores.transactions)).first, {'id': 't1'});
  });

  test('photo names cannot point at other files', () async {
    final db = await open();
    file('other').writeAsStringSync('other');
    for (final id in ['../other', '${dir.path}/other', '..', '']) {
      expect(await db.readFile(id), isNull);
      await expectLater(db.writeFile(id, Uint8List(1)), throwsArgumentError);
      await db.deleteFile(id);
    }
    expect(file('other').readAsStringSync(), 'other');
  });

  test('photos nothing refers to anymore are removed', () async {
    final db = await open();
    for (final id in ['kept', 'lost']) {
      await db.writeFile(id, Uint8List.fromList([1, 2, 3]));
    }
    await db.keepFiles({'kept'});
    expect(await db.readLocalFile('kept'), [1, 2, 3]);
    expect(Directory('${dir.path}/photos').listSync().length, 1);
    await db.keepFiles(const {});
    expect(Directory('${dir.path}/photos').listSync(), isEmpty);
  });

  test('erased entries do not linger in the file', () async {
    final db = await open();
    for (var i = 0; i < 5; i++) {
      await db.put(Stores.transactions, 't$i', {'id': 't$i', 'note': 'x' * 500});
    }
    await db.wipe();
    expect(file('whalespend.db').lengthSync(), lessThan(1000));
  });
}
