import 'dart:typed_data';

import 'package:sembast/sembast_memory.dart';

import 'db_factory_stub.dart'
    if (dart.library.io) 'db_factory_io.dart'
    if (dart.library.js_interop) 'db_factory_web.dart'
    as platform;
import 'models.dart';

/// Names of the record stores in the local database.
abstract final class Stores {
  static const accounts = 'accounts';
  static const categories = 'categories';
  static const transactions = 'transactions';
  static const budgets = 'budgets';
  static const recurring = 'recurring';
  static const goals = 'goals';
  static const people = 'people';
  static const groups = 'groups';
  static const sharedExpenses = 'sharedExpenses';
  static const activity = 'activity';

  /// Single documents: settings and exchange rates.
  static const kv = 'kv';

  static const collections = [
    accounts,
    categories,
    transactions,
    budgets,
    recurring,
    goals,
    people,
    groups,
    sharedExpenses,
    activity,
  ];
}

/// The on-device database. Every record is a JSON map stored under its id.
class AppDb {
  AppDb(this._db, {this.inMemory = false});

  final Database _db;
  final bool inMemory;
  final Map<String, Uint8List> _memoryFiles = {};

  static Future<AppDb> open() async => AppDb(await platform.openAppDatabase());

  /// A throwaway database for tests.
  static Future<AppDb> memory() async => AppDb(
    await newDatabaseFactoryMemory().openDatabase('memory.db'),
    inMemory: true,
  );

  StoreRef<String, Json> _store(String name) => stringMapStoreFactory.store(name);

  Future<List<Json>> all(String store) async => [
    for (final r in await _store(store).find(_db)) r.value,
  ];

  Future<Json?> get(String store, String id) => _store(store).record(id).get(_db);

  Future<void> put(String store, String id, Json value) =>
      _store(store).record(id).put(_db, value);

  Future<void> putAll(String store, Map<String, Json> items) =>
      _db.transaction((t) async {
        for (final e in items.entries) {
          await _store(store).record(e.key).put(t, e.value);
        }
      });

  Future<void> delete(String store, String id) => _store(store).record(id).delete(_db);

  Future<void> deleteAll(String store, Iterable<String> ids) =>
      _store(store).records(ids.toList()).delete(_db);

  Future<void> clear(String store) => _store(store).delete(_db);

  /// Replaces the whole content of [store] in one transaction.
  Future<void> replace(String store, Map<String, Json> items) =>
      _db.transaction((t) async {
        await _store(store).delete(t);
        for (final e in items.entries) {
          await _store(store).record(e.key).put(t, e.value);
        }
      });

  // Attachments (receipt photos).

  Future<void> writeFile(String id, Uint8List bytes) async {
    if (inMemory) {
      _memoryFiles[id] = bytes;
    } else {
      await platform.writeAttachment(id, bytes);
    }
  }

  Future<Uint8List?> readFile(String id) async =>
      inMemory ? _memoryFiles[id] : platform.readAttachment(id);

  Future<void> deleteFile(String id) async {
    if (inMemory) {
      _memoryFiles.remove(id);
    } else {
      await platform.removeAttachment(id);
    }
  }
}
