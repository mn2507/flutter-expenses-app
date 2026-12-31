import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/services/backup.dart';
import 'package:expense_tracker/services/demo_data.dart';
import 'package:expense_tracker/services/sync/drive.dart';
import 'package:expense_tracker/services/sync/google_auth.dart';
import 'package:expense_tracker/services/sync/sync.dart';
import 'package:expense_tracker/state/actions.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Stands in for Google: one account with its hidden app folder.
class FakeGoogle {
  final files = <String, ({String name, Uint8List bytes, DateTime modified})>{};
  String email = 'john@example.com';
  bool online = true;

  /// Loses the connection once the account is known.
  bool dropAfterAbout = false;
  bool signedIn = true;
  int writes = 0;
  DateTime now = DateTime.utc(2026, 12, 28);

  Map<String, Object?> _describe(String id) => {
    'id': id,
    'name': files[id]!.name,
    'md5Checksum': md5.convert(files[id]!.bytes).toString(),
    'modifiedTime': files[id]!.modified.toIso8601String(),
  };

  http.Response _json(Object? body) => http.Response(jsonEncode(body), 200);

  Future<http.Response> handle(http.Request r) async {
    if (!online) throw http.ClientException('offline');
    final path = r.url.path;
    if (path == '/drive/v3/about') {
      if (dropAfterAbout) online = false;
      return _json({
        'user': {'emailAddress': email},
      });
    }
    if (path == '/drive/v3/files') {
      expect(r.url.queryParameters['spaces'], 'appDataFolder');
      return _json({'files': files.keys.map(_describe).toList()});
    }
    final id = path.split('/').last;
    switch (r.method) {
      case 'POST':
        final body = latin1.decode(r.bodyBytes);
        final parts = body.split('--expense-tracker-part');
        final head = jsonDecode(parts[1].split('\r\n\r\n')[1]) as Map;
        expect(head['parents'], ['appDataFolder']);
        final start = body.indexOf('\r\n\r\n', body.indexOf('octet-stream')) + 4;
        final content = r.bodyBytes.sublist(start, body.lastIndexOf('\r\n--expense-tracker-part--'));
        final newId = 'file${++writes}';
        files[newId] = (name: head['name'] as String, bytes: content, modified: now);
        return _json(_describe(newId));
      case 'PATCH':
        writes++;
        files[id] = (name: files[id]!.name, bytes: r.bodyBytes, modified: now);
        return _json(_describe(id));
      case 'DELETE':
        files.remove(id);
        return http.Response('', 204);
      default:
        final file = files[id];
        return file == null ? http.Response('', 404) : http.Response.bytes(file.bytes, 200);
    }
  }
}

class FakeAuth implements GoogleAuth {
  FakeAuth(this.google);
  final FakeGoogle google;

  @override
  Future<bool> signIn() async => google.signedIn = true;

  @override
  Future<void> signOut() async {}

  @override
  Future<String> token({bool renew = false}) async => google.signedIn ? 'token' : throw SignInExpired();
}

/// A phone or browser with the app on it.
Future<ProviderContainer> device(FakeGoogle google, {AppDb? db}) async {
  final store = db ?? await AppDb.memory();
  final auth = FakeAuth(google);
  final app = ProviderContainer(
    overrides: [
      dbProvider.overrideWithValue(store),
      bootProvider.overrideWithValue(await loadBoot(store)),
      googleAuthProvider.overrideWithValue(auth),
      driveProvider.overrideWithValue(DriveFolder(auth.token, client: MockClient(google.handle))),
    ],
  );
  addTearDown(app.dispose);
  return app;
}

Txn expense(String id, int amount, {String note = '', List<String> photos = const []}) => Txn(
  id: id,
  type: TxType.expense,
  amount: amount,
  currency: 'MYR',
  accountId: 'main_MYR',
  accountAmount: amount,
  categoryId: 'cat_food',
  date: DateTime(2026, 12, 28, 12),
  note: note,
  attachmentIds: photos,
  createdAt: DateTime(2026, 12, 28, 12),
);

extension on ProviderContainer {
  Sync get sync => read(syncProvider.notifier);
  Map<String, Txn> get txns => {for (final t in read(transactionsProvider)) t.id: t};
  Future<void> add(Txn t) => read(transactionsProvider.notifier).upsert(t);

  Future<void> startHere(String currency) async {
    await read(settingsProvider.notifier).change((s) => s.copyWith(baseCurrency: currency));
    await read(actionsProvider).createFirstAccount();
    await read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: true));
  }

  /// What is on screen and what is stored must be the same.
  Future<void> expectStored() async {
    final db = read(dbProvider);
    for (final e in read(collectionsProvider).entries) {
      final shown = {for (final r in e.value.stored) str(r, 'id'): r};
      final kept = {for (final r in await db.all(e.key)) str(r, 'id'): r};
      expect(shown, kept, reason: e.key);
    }
  }
}

void main() {
  late FakeGoogle google;
  setUp(() => google = FakeGoogle());

  test('a new browser gets everything from the phone after signing in', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone
        .read(categoriesProvider.notifier)
        .upsert(phone.read(categoryMapProvider)['cat_food']!.copyWith(name: 'Makan'));
    await phone.add(expense('a', 1250));
    await phone.sync.signIn();

    final web = await device(google);
    expect(web.read(settingsProvider).onboarded, isFalse);
    await web.sync.signIn();

    expect(web.read(syncProvider).status, SyncStatus.upToDate);
    expect(web.read(syncProvider).email, 'john@example.com');
    expect(web.txns['a']!.amount, 1250);
    expect(web.read(categoryMapProvider)['cat_food']!.name, 'Makan');
    expect(web.read(peopleProvider).where((p) => p.isMe), hasLength(1));
    final settings = web.read(settingsProvider);
    expect((settings.onboarded, settings.baseCurrency, settings.defaultAccountId), (true, 'MYR', 'main_MYR'));
    await web.expectStored();
  });

  test('changes made on two devices at the same time are both kept', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.add(expense('a', 100));
    await phone.add(expense('b', 200));
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();

    await phone.add(expense('phone', 1));
    await phone.add(expense('a', 111));
    await web.add(expense('web', 2));
    await web.read(transactionsProvider.notifier).remove('b');
    for (final d in [phone, web, phone]) {
      await d.sync.sync();
    }

    for (final d in [phone, web]) {
      expect(d.txns.keys.toSet(), {'a', 'phone', 'web'});
      expect(d.txns['a']!.amount, 111);
      await d.expectStored();
    }
  });

  test('when both changed the same entry, the later change wins everywhere', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.add(expense('a', 1));
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();

    await web.add(expense('a', 2));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.add(expense('a', 3));
    for (final d in [web, phone, web]) {
      await d.sync.sync();
    }
    expect((phone.txns['a']!.amount, web.txns['a']!.amount), (3, 3));
  });

  test('a change made while another device\'s changes come in is not lost', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    for (var i = 0; i < 50; i++) {
      await phone.add(expense('t$i', i));
    }
    await phone.sync.sync();

    final syncing = web.sync.sync();
    for (var i = 0; i < 50; i++) {
      await web.add(expense('t$i', 1000 + i));
      await Future<void>.delayed(Duration.zero);
    }
    await syncing;
    await web.sync.sync();
    await phone.sync.sync();
    for (final d in [phone, web]) {
      expect([for (var i = 0; i < 50; i++) d.txns['t$i']!.amount], [for (var i = 0; i < 50; i++) 1000 + i]);
      await d.expectStored();
    }
  });

  test('offline changes wait, survive a restart and go up later', () async {
    final db = await AppDb.memory();
    final phone = await device(google, db: db);
    await phone.startHere('MYR');
    await phone.sync.signIn();
    google.online = false;
    await phone.add(expense('a', 5));
    await phone.sync.sync();
    expect(phone.read(syncProvider).status, SyncStatus.offline);

    google.online = true;
    final restarted = await device(google, db: db);
    expect(restarted.read(dbProvider).deviceId, phone.read(dbProvider).deviceId);
    await restarted.sync.start();
    expect(restarted.read(syncProvider).status, SyncStatus.upToDate);
    final web = await device(google);
    await web.sync.signIn();
    expect(web.txns['a']!.amount, 5);
  });

  test('nothing is written when nothing changed', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    await phone.sync.sync();
    final before = google.writes;
    for (final d in [phone, web, phone, web]) {
      await d.sync.sync();
    }
    expect(google.writes, before);
  });

  test('a repeating bill recorded on both devices is there once', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone
        .read(recurringProvider.notifier)
        .upsert(
          Recurring(
            id: 'rent',
            template: expense('', 95000),
            frequency: Frequency.monthly,
            startDate: DateTime(2026, 11, 1),
            nextDate: DateTime(2026, 11, 1),
            autoPost: true,
          ),
        );
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();

    final now = DateTime(2026, 12, 5);
    expect(await phone.read(actionsProvider).processRecurring(now: now), 2);
    expect(await web.read(actionsProvider).processRecurring(now: now), 2);
    for (final d in [phone, web, phone]) {
      await d.sync.sync();
    }
    expect((phone.txns.length, web.txns.length), (2, 2));
  });

  test('receipt photos follow, and are fetched when looked at', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    final photo = Uint8List.fromList([for (var i = 0; i < 300; i++) i % 256]);
    await phone.read(dbProvider).writeFile('p1', photo);
    await phone.add(expense('a', 5, photos: ['p1']));
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    expect(await web.read(dbProvider).readLocalFile('p1'), isNull);
    expect(await web.read(dbProvider).readFile('p1'), photo);
    expect(await web.read(dbProvider).readLocalFile('p1'), photo);

    await web.read(actionsProvider).deleteTxn(web.txns['a']!);
    await web.sync.sync();
    await phone.sync.sync();
    expect(await phone.read(dbProvider).readLocalFile('p1'), isNull);
  });

  test('sample data never reaches Google Drive', () async {
    final web = await device(google);
    await web.read(demoDataProvider).load();
    await web.read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: true, baseCurrency: 'MYR'));
    await web.sync.signIn();
    expect(web.txns, isEmpty);
    // Asked for a currency like anyone new, starting from the one used before.
    expect((web.read(settingsProvider).onboarded, web.read(settingsProvider).baseCurrency), (false, 'MYR'));
    final phone = await device(google);
    await phone.sync.signIn();
    expect((phone.txns.length, phone.read(friendsProvider).length), (0, 0));
  });

  test('clearing a shared computer leaves the data in Drive', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.add(expense('a', 5));
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    await web.sync.logOut();
    expect((web.txns.length, web.read(settingsProvider).onboarded), (0, false));
    expect(web.read(syncProvider).isOn, isFalse);
    await web.expectStored();
    await phone.sync.sync();
    expect(phone.txns, hasLength(1));
    await web.sync.signIn();
    expect(web.txns, hasLength(1));
  });

  test('erasing everything reaches the other devices', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.add(expense('a', 5));
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    await web.read(backupProvider).eraseAll();
    await web.sync.sync();
    await phone.sync.sync();
    expect((phone.txns.length, phone.read(accountsProvider).length), (0, 0));
    expect(phone.read(categoriesProvider), isNotEmpty);
  });

  test('nothing syncs while access is to another account than the one logged in here', () async {
    final google = FakeGoogle();
    final db = await AppDb.memory();
    final before = await device(google, db: db);
    await before.read(syncProvider.notifier).connect();
    final writes = google.writes;

    // Someone chose another account at Google, and the app did not see it.
    google.email = 'someone@example.com';
    final after = await device(google, db: db);
    await after.read(actionsProvider).createFirstAccount();
    await after.read(syncProvider.notifier).start();
    expect(after.read(syncProvider).status, SyncStatus.signIn);
    expect(google.writes, writes);

    google.email = 'john@example.com';
    await after.read(syncProvider.notifier).sync();
    expect(after.read(syncProvider).status, SyncStatus.upToDate);
    expect(google.writes, greaterThan(writes));
  });

  test('erasing everything also empties Google Drive, once it can be reached', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.read(dbProvider).writeFile('p1', Uint8List.fromList([1, 2, 3]));
    await phone.add(expense('a', 5, photos: ['p1']));
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    expect(google.files, hasLength(3));

    google.online = false;
    await web.read(backupProvider).eraseAll();
    await web.sync.sync();
    google.online = true;
    // After a restart of the app too.
    final db = web.read(dbProvider);
    web.dispose();
    final again = await device(google, db: db);
    await again.sync.start();
    expect(google.files.values.map((f) => f.name), ['device-${db.deviceId}']);

    // A change made elsewhere in the meantime is not lost.
    await phone.add(expense('b', 6));
    await phone.sync.sync();
    await again.sync.sync();
    expect((phone.txns.keys.single, again.txns.keys.single), ('b', 'b'));
    expect(google.files.values.where((f) => f.name.startsWith('receipt-')), isEmpty);
  });

  test('asks to sign in again when Google ends the access, and refuses another account', () async {
    final phone = await device(google);
    await phone.startHere('MYR');
    await phone.sync.signIn();
    google.signedIn = false;
    await phone.sync.sync();
    expect(phone.read(syncProvider).status, SyncStatus.signIn);

    google.email = 'someone@example.com';
    await expectLater(phone.sync.signIn(), throwsA(isA<OtherAccount>()));
    google.email = 'john@example.com';
    await phone.sync.signIn();
    expect(phone.read(syncProvider).status, SyncStatus.upToDate);
  });

  test('files of long unused devices are cleaned up without losing anything', () async {
    final old = await device(google);
    await old.startHere('MYR');
    await old.add(expense('a', 5));
    await old.sync.signIn();
    google.now = google.now.add(const Duration(days: 100));
    final phone = await device(google);
    await phone.sync.signIn();
    expect(google.files, hasLength(1));
    await phone.add(expense('b', 6));
    await old.add(expense('c', 7));
    for (final d in [phone, old, phone]) {
      await d.sync.sync();
    }
    expect(phone.txns.keys.toSet(), {'a', 'b', 'c'});
    expect(old.txns.keys.toSet(), {'a', 'b', 'c'});
  });

  test('data from before the sync existed is kept and syncs', () async {
    final db = await AppDb.memory();
    // As an earlier version left it: no stamps, and a made-up id for the owner.
    await db.saveChanges({
      Stores.people: {
        'u-1': {'id': 'u-1', 'name': 'John', 'isMe': true, 'color': 1},
        'f-1': {'id': 'f-1', 'name': 'Maya', 'color': 2},
      },
      Stores.groups: {
        'g': {
          'id': 'g',
          'name': 'Flat',
          'memberIds': ['u-1', 'f-1'],
        },
      },
      Stores.transactions: {'a': expense('a', 9).toJson()},
    }, const {});
    final phone = await device(google, db: db);
    expect(phone.read(meProvider).id, ownerId);
    expect(phone.read(groupsProvider).single.memberIds, [ownerId, 'f-1']);
    await phone.sync.signIn();
    final web = await device(google);
    await web.sync.signIn();
    expect(web.txns['a']!.amount, 9);
    expect((web.read(meProvider).id, web.read(meProvider).name), (ownerId, 'John'));
    expect(web.read(friendsProvider).single.name, 'Maya');
  });

  test('a check that finds nothing new writes nothing to storage', () async {
    final google = FakeGoogle();
    final db = await AppDb.memory();
    final phone = await device(google, db: db);
    await phone.read(syncProvider.notifier).connect();
    final stored = await db.get(Stores.kv, 'sync');
    final uploads = google.writes;

    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.read(syncProvider.notifier).sync();
    expect(phone.read(syncProvider).status, SyncStatus.upToDate);
    expect(await db.get(Stores.kv, 'sync'), stored);
    expect(google.writes, uploads);

    await phone.read(transactionsProvider.notifier).upsert(expense('new', 500));
    await phone.read(syncProvider.notifier).sync();
    expect(await db.get(Stores.kv, 'sync'), isNot(stored));
  });
}
