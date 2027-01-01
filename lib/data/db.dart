import 'dart:math';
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

/// Changes from the user's other devices, by store and id. A null record was
/// deleted there.
typedef Changes = Map<String, Map<String, Json?>>;

/// The on-device database. Every record is a JSON map stored under its id.
///
/// Every change also gets a stamp, saved in the same transaction, saying when
/// and on which device it was made. When devices sync, the later stamp wins.
/// The stamp of a deleted record stays, so the deletion reaches the others.
class AppDb {
  AppDb._(this._db, {this.inMemory = false});

  final Database _db;
  final bool inMemory;
  final Map<String, Uint8List> _memoryFiles = {};

  static Future<AppDb> open() async {
    final db = AppDb._(await platform.openAppDatabase());
    await db._loadStamps();
    return db;
  }

  /// A throwaway database for tests.
  static Future<AppDb> memory() async {
    final db = AppDb._(await newDatabaseFactoryMemory().openDatabase('memory.db'), inMemory: true);
    await db._loadStamps();
    return db;
  }

  /// False on a phone that cannot keep a key, where entries are not encrypted by the app.
  bool get isProtected => inMemory || platform.storageProtected;

  StoreRef<String, Json> _store(String name) => stringMapStoreFactory.store(name);

  // -------------------------------------------------------------------------
  // Stamps
  // -------------------------------------------------------------------------

  /// Settings that follow the user to other devices are stamped one by one
  /// under this name, as if each were a record.
  static const prefs = 'prefs';

  final _stampStore = StoreRef<String, String>('stamps');

  /// Kept in memory so that a stamp is given, and compared, the moment
  /// something changes, however long the write behind it takes.
  final Map<String, String> _stamps = {};
  int _clock = 0;

  /// Names this device, or this browser.
  late String deviceId;

  /// Whether what is stored was written before changes were stamped.
  bool _unstamped = false;

  /// The stamp of the last change made here, rather than on another device.
  String lastLocalStamp = '';

  /// Called after every change made here.
  void Function()? onLocalChange;

  static final _stampFormat = RegExp(r'^\d{15}-[0-9a-f]+$');

  static String _key(String store, String id) => '$store/$id';

  static String _newDeviceId() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(16).toRadixString(16)].join();
  }

  Future<void> _loadStamps() async {
    final device = await get(Stores.kv, 'device');
    if (device == null) {
      deviceId = _newDeviceId();
      _unstamped = true;
      return;
    }
    deviceId = str(device, 'id');
    for (final r in await _stampStore.find(_db)) {
      _stamps[r.key] = r.value;
      _tick(r.value);
      if (r.value.endsWith(deviceId) && r.value.compareTo(lastLocalStamp) > 0) lastLocalStamp = r.value;
    }
  }

  void _tick(String stamp) => _clock = max(_clock, int.parse(stamp.split('-').first));

  /// Stamps [keys] as changed here, now. Always later than anything seen so
  /// far, even when another device's clock runs ahead.
  Map<String, String> _stamp(Iterable<String> keys) {
    _clock = max(_clock + 1, DateTime.now().millisecondsSinceEpoch);
    lastLocalStamp = '${'$_clock'.padLeft(15, '0')}-$deviceId';
    final stamped = {for (final k in keys) k: lastLocalStamp};
    _stamps.addAll(stamped);
    return stamped;
  }

  Future<void> _write(Map<String, String> stamps, Future<void> Function(Transaction) work) async {
    await _db.transaction((t) async {
      await work(t);
      for (final e in stamps.entries) {
        await _stampStore.record(e.key).put(t, e.value);
      }
    });
    if (stamps.isNotEmpty) onLocalChange?.call();
  }

  /// Whether a record was ever stored under [id], even if it was deleted since.
  bool wasStored(String store, String id) => _stamps.containsKey(_key(store, id));

  /// Gives records from before changes were stamped a very early stamp, so
  /// they sync but give way to anything changed later.
  Future<void> stampOldRecords(Map<String, Iterable<String>> ids) async {
    if (!_unstamped) return;
    _unstamped = false;
    final stamp = '${'1'.padLeft(15, '0')}-$deviceId';
    final stamped = {
      for (final s in ids.entries)
        for (final id in s.value) _key(s.key, id): stamp,
    };
    if (stamped.isNotEmpty) lastLocalStamp = stamp;
    _stamps.addAll(stamped);
    await _write(stamped, (t) => _store(Stores.kv).record('device').put(t, {'id': deviceId}));
  }

  // -------------------------------------------------------------------------
  // Reading and changing
  // -------------------------------------------------------------------------

  Future<List<Json>> all(String store) async => [for (final r in await _store(store).find(_db)) r.value];

  Future<Json?> get(String store, String id) => _store(store).record(id).get(_db);

  Future<void> put(String store, String id, Json value) => putAll(store, {id: value});

  Future<void> putAll(String store, Map<String, Json> items) =>
      _write(_stamp(items.keys.map((id) => _key(store, id))), (t) async {
        for (final e in items.entries) {
          await _store(store).record(e.key).put(t, e.value);
        }
      });

  /// Saves what every new user starts with. It has no stamp, so on a second
  /// device it never wins over what the user made of it on the first.
  Future<void> putDefaults(String store, Map<String, Json> items) => _write(const {}, (t) async {
    for (final e in items.entries) {
      await _store(store).record(e.key).put(t, e.value);
    }
  });

  Future<void> delete(String store, String id) => deleteAll(store, [id]);

  Future<void> deleteAll(String store, Iterable<String> ids) =>
      _write(_stamp(ids.map((id) => _key(store, id))), (t) => _store(store).records(ids.toList()).delete(t));

  /// Replaces the whole content of [store], which held the records [old], in
  /// one transaction.
  Future<void> replace(String store, Map<String, Json> items, {required Iterable<String> old}) =>
      _write(_stamp({...old, ...items.keys}.map((id) => _key(store, id))), (t) async {
        await _store(store).delete(t);
        for (final e in items.entries) {
          await _store(store).record(e.key).put(t, e.value);
        }
      });

  /// Saves a single document of this device. [changed] names the settings in
  /// it that changed and follow the user to other devices.
  Future<void> putDocument(String id, Json value, {Iterable<String> changed = const []}) => _write(
    changed.isEmpty ? const {} : _stamp(changed.map((k) => _key(prefs, k))),
    (t) => _store(Stores.kv).record(id).put(t, value),
  );

  Future<void> removeDocument(String id) => _store(Stores.kv).record(id).delete(_db);

  // -------------------------------------------------------------------------
  // Syncing
  // -------------------------------------------------------------------------

  /// Every record with its stamp, as `{store: {id: [stamp, record]}}`, with
  /// null for deleted records. [preferences] are the settings to include.
  Future<Json> snapshot(Json preferences) => _db.transaction((t) async {
    final result = <String, Map<String, Object?>>{for (final s in Stores.collections) s: {}, prefs: {}};
    final stamps = {for (final r in await _stampStore.find(t)) r.key: r.value};
    for (final s in Stores.collections) {
      for (final r in await _store(s).find(t)) {
        result[s]![r.key] = [stamps[_key(s, r.key)] ?? '', r.value];
      }
    }
    for (final e in stamps.entries) {
      final slash = e.key.indexOf('/');
      final store = e.key.substring(0, slash);
      final id = e.key.substring(slash + 1);
      result[store]?.putIfAbsent(id, () => [e.value, store == prefs ? preferences[id] : null]);
    }
    return result;
  });

  /// Works out what in another device's [snapshot] is newer than what is here
  /// and takes over its stamps. The caller shows the changes right away, with
  /// nothing awaited in between, and then calls [saveChanges].
  ({Changes changes, Map<String, String> stamps}) takeNewer(Json snapshot) {
    final changes = <String, Map<String, Json?>>{};
    final stamps = <String, String>{};
    for (final store in [...Stores.collections, prefs]) {
      final records = snapshot[store];
      if (records is! Map) continue;
      for (final e in records.entries) {
        final id = e.key;
        final entry = e.value;
        if (id is! String || entry is! List || entry.length != 2) continue;
        final [stamp, value] = entry;
        if (stamp is! String || !_stampFormat.hasMatch(stamp)) continue;
        if (stamp.compareTo(_stamps[_key(store, id)] ?? '') <= 0) continue;
        _stamps[_key(store, id)] = stamps[_key(store, id)] = stamp;
        _tick(stamp);
        (changes[store] ??= {})[id] = store == prefs
            ? {'value': value}
            : (value is Map ? value.cast<String, Object?>() : null);
      }
    }
    return (changes: changes, stamps: stamps);
  }

  /// Stores what [takeNewer] found. [documents] are the settings and rates
  /// with the changes already in them.
  Future<void> saveChanges(Changes changes, Map<String, String> stamps, {Json documents = const {}}) =>
      _db.transaction((t) async {
        for (final store in Stores.collections) {
          for (final e in (changes[store] ?? const <String, Json?>{}).entries) {
            final record = _store(store).record(e.key);
            e.value == null ? await record.delete(t) : await record.put(t, e.value!);
          }
        }
        for (final e in documents.entries) {
          await _store(Stores.kv).record(e.key).put(t, e.value! as Json);
        }
        for (final e in stamps.entries) {
          await _stampStore.record(e.key).put(t, e.value);
        }
      });

  /// Makes the settings [names] here the ones for all devices.
  Future<void> claimSettings(Iterable<String> names) => _write(_stamp(names.map((k) => _key(prefs, k))), (_) async {});

  /// Lets the settings already used on other devices win over the ones here.
  Future<void> yieldSettings() async {
    final keys = [
      for (final k in _stamps.keys)
        if (k.startsWith('$prefs/')) k,
    ];
    keys.forEach(_stamps.remove);
    await _stampStore.records(keys).delete(_db);
  }

  /// Forgets everything on this device, without telling the others.
  Future<void> wipe() async {
    _stamps.clear();
    lastLocalStamp = '';
    deviceId = _newDeviceId();
    await _db.transaction((t) async {
      for (final s in Stores.collections) {
        await _store(s).delete(t);
      }
      await _stampStore.delete(t);
      await _store(Stores.kv).delete(t);
      await _store(Stores.kv).record('device').put(t, {'id': deviceId});
    });
    await compact();
  }

  /// Rewrites the stored file without what was deleted, which otherwise stays
  /// in it for a while.
  Future<void> compact() => _db.compact();

  /// Makes the app's other open browser tabs start again. They still show, and
  /// could save, what was erased here.
  void restartOtherTabs() {
    if (!inMemory) platform.restartOtherTabs();
  }

  Future<void> close() => _db.close();

  // Attachments (receipt photos).

  /// Ids become file names, and can come from a backup file or another device.
  /// Anything else could point at files outside the photos.
  static final _fileId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  static bool isFileId(String id) => _fileId.hasMatch(id);

  Future<void> writeFile(String id, Uint8List bytes) async {
    if (!isFileId(id)) throw ArgumentError.value(id, 'id');
    if (inMemory) {
      _memoryFiles[id] = bytes;
    } else {
      await platform.writeAttachment(id, bytes);
    }
  }

  /// Fetches a photo that was added on another device.
  Future<Uint8List?> Function(String id)? fetchFile;

  Future<Uint8List?> readLocalFile(String id) async {
    if (!isFileId(id)) return null;
    return inMemory ? _memoryFiles[id] : platform.readAttachment(id);
  }

  Future<Uint8List?> readFile(String id) async {
    final local = await readLocalFile(id);
    if (local != null || !isFileId(id)) return local;
    final fetched = await fetchFile?.call(id);
    if (fetched != null) await writeFile(id, fetched);
    return fetched;
  }

  /// Deletes every photo on this device but those in [ids].
  Future<void> keepFiles(Set<String> ids) async {
    if (inMemory) {
      _memoryFiles.removeWhere((id, _) => !ids.contains(id));
    } else {
      await platform.keepAttachments(ids);
    }
  }

  Future<void> deleteFile(String id) async {
    if (!isFileId(id)) return;
    if (inMemory) {
      _memoryFiles.remove(id);
    } else {
      await platform.removeAttachment(id);
    }
  }
}
