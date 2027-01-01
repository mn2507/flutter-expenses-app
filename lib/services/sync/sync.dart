import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/boot.dart';
import '../../data/db.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../demo_data.dart';
import '../problem_reports.dart';
import 'drive.dart';
import 'google_auth.dart';

enum SyncStatus {
  off,
  working,
  upToDate,

  /// Google Drive cannot be reached. Changes wait here and go up later.
  offline,

  /// Google wants the user to sign in again.
  signIn,

  /// Another device runs a newer version whose data this one cannot read.
  updateNeeded,
  failed,
}

class SyncState {
  const SyncState(this.status, {this.email = '', this.lastSync, this.loggingIn = false});

  final SyncStatus status;
  final String email;

  /// Null until everything in the account has arrived here once.
  final DateTime? lastSync;

  /// Google said yes, and the account is being looked up.
  final bool loggingIn;

  bool get isOn => status != SyncStatus.off;

  SyncState copyWith({SyncStatus? status, String? email, DateTime? lastSync, bool? loggingIn}) => SyncState(
    status ?? this.status,
    email: email ?? this.email,
    lastSync: lastSync ?? this.lastSync,
    loggingIn: loggingIn ?? this.loggingIn,
  );
}

class _NewerVersion implements ExpectedFailure {}

/// The user signed in with another Google account than the one this device
/// already syncs with. Mixing the two could not be undone.
class OtherAccount implements ExpectedFailure {
  OtherAccount(this.expected);

  final String expected;
}

/// Replaced with fakes in tests.
final googleAuthProvider = Provider<GoogleAuth>((ref) => GoogleAuth());
final driveProvider = Provider<DriveFolder>((ref) => DriveFolder(ref.watch(googleAuthProvider).token));

/// Keeps the user's devices the same through the app's hidden folder in their
/// own Google Drive.
///
/// Each device writes only its own file there, holding everything it knows,
/// and reads the files of the others. So two devices never write to the same
/// file, and changes made at the same time are all kept. When both changed the
/// same record, the later change wins (see [AppDb.takeNewer]).
class Sync extends Notifier<SyncState> {
  /// Set when the app is built with Google sign-in set up, see
  /// docs/google-drive-sync.md.
  static bool available = const bool.fromEnvironment('GOOGLE_SYNC') && GoogleAuth.supported;

  static const _version = 1;
  static const _receipt = 'receipt-';
  static const _device = 'device-';

  /// Files of devices that were not used for this long are cleaned up, once
  /// what they hold is also in this device's file.
  static const _keepUnused = Duration(days: 90);

  @override
  SyncState build() {
    ref.onDispose(() {
      _soon?.cancel();
      _regular?.cancel();
    });
    return const SyncState(SyncStatus.off);
  }

  AppDb get _db => ref.read(dbProvider);
  DriveFolder get _drive => ref.read(driveProvider);

  Timer? _soon;
  Timer? _regular;
  Future<void>? _running;
  bool _again = false;

  /// The content last read of each device file, by file id.
  Map<String, String> _seen = {};

  /// Whether Google access was seen to be for the account in [state].
  bool _sameAccount = false;

  /// The last change made here that has reached Google Drive.
  String _uploaded = '';

  /// Whether everything was erased here, and what Google Drive still holds of it has to go.
  bool _purge = false;

  /// Picks up where the last run of the app left off.
  Future<void> start() async {
    final saved = await _db.get(Stores.kv, 'sync');
    if (saved == null) return;
    // Copied, because what the database returns cannot be changed.
    _seen = {...(saved['seen']! as Map).cast<String, String>()};
    _uploaded = str(saved, 'uploaded');
    _sameAccount = false;
    _purge = saved['purge'] == true;
    _turnOn(str(saved, 'email'), dtOrNull(saved, 'lastSync'));
    await sync();
  }

  void _turnOn(String email, [DateTime? lastSync]) {
    state = SyncState(SyncStatus.working, email: email, lastSync: lastSync);
    _db.onLocalChange = () {
      _soon?.cancel();
      _soon = Timer(const Duration(seconds: 2), sync);
    };
    _db.fetchFile = (id) async {
      try {
        final file = (await _drive.list()).where((f) => f.name == '$_receipt$id').firstOrNull;
        return file == null ? null : await _drive.read(file.id);
      } catch (e, stack) {
        problemReports.report(e, stack, 'sync.photo');
        return null;
      }
    };
    setActive(true);
  }

  /// Looks for changes from other devices every minute while the app is in
  /// view, and sends the last changes when it goes out of view.
  void setActive(bool active) {
    _regular?.cancel();
    if (!state.isOn) return;
    if (active) {
      _regular = Timer.periodic(const Duration(minutes: 1), (_) => sync());
    } else if (_soon?.isActive ?? false) {
      _soon!.cancel();
      sync();
    }
  }

  /// What [_save] last wrote, apart from the time, and the time it wrote.
  String? _stored;
  DateTime? _storedAt;
  String get _progress => jsonEncode([_seen, _uploaded, _purge]);

  /// Most checks find nothing new. Writing to storage for each of them, every
  /// minute, would only cost power.
  bool get _worthSaving {
    final last = _storedAt;
    return _stored != _progress || last == null || DateTime.now().difference(last) > const Duration(hours: 1);
  }

  Future<void> _save() {
    _stored = _progress;
    _storedAt = state.lastSync;
    return _db.putDocument('sync', {
      'email': state.email,
      'seen': _seen,
      'uploaded': _uploaded,
      if (_purge) 'purge': true,
      'lastSync': state.lastSync == null ? null : iso(state.lastSync!),
    });
  }

  /// Asks the user to sign in with Google and turns the sync on. In the
  /// browser this leaves the page, and [finishSignIn] runs when it is back.
  Future<void> signIn() async {
    if (await ref.read(googleAuthProvider).signIn()) await finishSignIn();
  }

  /// Turns the sync on, and on a new device brings in the user's data.
  /// Sample data is cleared first, so it never mixes with real entries.
  Future<void> finishSignIn() async {
    state = state.copyWith(loggingIn: true);
    try {
      await _finishSignIn();
    } finally {
      state = state.copyWith(loggingIn: false);
    }
  }

  Future<void> _finishSignIn() async {
    if (await _db.get(Stores.kv, DemoData.marker) != null) {
      final currency = ref.read(settingsProvider).baseCurrency;
      await _eraseHere();
      await ref.read(settingsProvider.notifier).change((s) => s.copyWith(baseCurrency: currency));
    }
    await connect();
  }

  /// Turns the sync on after the user signed in.
  Future<void> connect() async {
    final email = await _drive.email();
    final before = await _db.get(Stores.kv, 'sync');
    if (before != null && str(before, 'email') != email) {
      await ref.read(googleAuthProvider).signOut();
      throw OtherAccount(str(before, 'email'));
    }
    final hasData = (await _drive.list()).any((f) => f.name.startsWith(_device));
    if (hasData) {
      await _db.yieldSettings();
    } else {
      await _db.claimSettings([...AppSettings.shared, RatesNotifier.manualRates]);
    }
    _seen = {};
    _uploaded = '';
    _sameAccount = true;
    _purge = false;
    _turnOn(email);
    await _save();
    await sync();
  }

  /// Removes the photos and the files of other devices from Google Drive, now
  /// or once it can be reached, after everything was erased here. A device
  /// that is still in use puts its own file back, without what was erased.
  Future<void> purge() async {
    if (!state.isOn) return;
    _purge = true;
    await _save();
    unawaited(sync());
  }

  /// Whether something entered here has not reached the account yet.
  bool get hasUnsaved => _db.lastLocalStamp.compareTo(_uploaded) > 0;

  /// Stops syncing and removes this device's copy of the data. What is in
  /// Google Drive and on other devices always stays. In a browser this throws
  /// [DriveUnavailable] without a connection.
  Future<void> logOut() async {
    _soon?.cancel();
    _regular?.cancel();
    // A sync under way could otherwise renew the access that ends here.
    await _running;
    try {
      await ref.read(googleAuthProvider).signOut();
    } catch (_) {
      setActive(true);
      rethrow;
    }
    _db.onLocalChange = null;
    _db.fetchFile = null;
    state = const SyncState(SyncStatus.off);
    await _db.removeDocument('sync');
    await _eraseHere();
  }

  /// Returns this device to how it was before first use.
  Future<void> _eraseHere() async {
    await _db.keepFiles(const {});
    await _db.wipe();
    final fresh = await loadBoot(_db);
    for (final e in ref.read(collectionsProvider).entries) {
      e.value.showStored(fresh.records[e.key]!);
    }
    ref.read(ratesProvider.notifier).show(fresh.rates);
    ref.read(settingsProvider.notifier).show(fresh.settings);
    _db.restartOtherTabs();
  }

  /// Brings this device and Google Drive up to date with each other.
  Future<void> sync() {
    if (!state.isOn) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    do {
      _again = false;
      state = state.copyWith(status: SyncStatus.working);
      SyncStatus result;
      try {
        await _exchange();
        result = SyncStatus.upToDate;
      } on DriveUnavailable {
        result = SyncStatus.offline;
      } on SignInExpired {
        result = SyncStatus.signIn;
      } on _NewerVersion {
        result = SyncStatus.updateNeeded;
      } catch (e, stack) {
        debugPrint('Sync failed: $e');
        problemReports.report(e, stack, 'sync.run');
        result = SyncStatus.failed;
      }
      if (result == SyncStatus.upToDate) {
        state = state.copyWith(status: result, lastSync: DateTime.now());
        if (_worthSaving) await _save();
        // On a new device, someone who has used the app before goes straight
        // to their entries.
        if (!ref.read(settingsProvider).onboarded && ref.read(accountsProvider).isNotEmpty) {
          await ref.read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: true));
        }
      } else {
        state = state.copyWith(status: result);
        return;
      }
    } while (_again);
  }

  Future<void> _exchange() async {
    // A login that was not finished here can leave access to another account.
    // Syncing would mix the two.
    if (!_sameAccount && await _drive.email() != state.email) throw SignInExpired();
    _sameAccount = true;

    final files = await _drive.list();
    final devices = [
      for (final f in files)
        if (f.name.startsWith(_device)) f,
    ];

    for (final f in devices) {
      if (_seen[f.id] == f.hash) continue;
      final bytes = await _drive.read(f.id);
      if (bytes == null) continue;
      await _take(jsonDecode(utf8.decode(const GZipDecoder().decodeBytes(bytes))) as Json);
      _seen[f.id] = f.hash;
    }
    _seen.removeWhere((id, _) => !devices.any((f) => f.id == id));

    // Photos go first, so that no other device looks for one too early.
    final stored = {for (final f in files) f.name};
    for (final id in _receiptIds()) {
      if (stored.contains('$_receipt$id')) continue;
      final bytes = await _db.readLocalFile(id);
      if (bytes != null) await _drive.create('$_receipt$id', bytes);
    }

    final own = devices.where((f) => f.name == '$_device${_db.deviceId}').firstOrNull;
    final latest = _db.lastLocalStamp;
    final purge = _purge;
    if (own != null && latest.compareTo(_uploaded) <= 0 && !purge) return;
    final content = const GZipEncoder().encodeBytes(
      utf8.encode(jsonEncode({'version': _version, 'stores': await _db.snapshot(_preferences())})),
    );
    final written = own == null
        ? await _drive.create('$_device${_db.deviceId}', content)
        : await _drive.replace(own.id, content);
    _seen[written.id] = written.hash;
    _uploaded = latest;

    final referenced = {for (final id in _receiptIds()) '$_receipt$id'};
    for (final f in files) {
      if (f.id == written.id || (!purge && written.modified.difference(f.modified) < _keepUnused)) continue;
      if (!referenced.contains(f.name)) await _drive.delete(f.id);
    }
    if (purge) _purge = false;
  }

  Json _preferences() => {
    ...ref.read(settingsProvider).toJson(),
    RatesNotifier.manualRates: ref.read(ratesProvider).manual,
  };

  Set<String> _receiptIds() => {
    for (final t in ref.read(transactionsProvider)) ...t.attachmentIds,
    for (final e in ref.read(sharedExpensesProvider)) ...e.attachmentIds,
  };

  /// Takes over what is newer in the file of another device.
  Future<void> _take(Json file) async {
    if (integer(file, 'version') > _version) throw _NewerVersion();
    final receipts = _receiptIds();
    final (:changes, :stamps) = _db.takeNewer(file['stores']! as Json);
    if (stamps.isEmpty) return;

    final lists = ref.read(collectionsProvider);
    for (final e in changes.entries) {
      lists[e.key]?.showSynced(e.value);
    }
    final documents = <String, Object?>{};
    final prefs = {for (final e in (changes[AppDb.prefs] ?? const <String, Json?>{}).entries) e.key: e.value!['value']};
    final manual = prefs.remove(RatesNotifier.manualRates);
    if (manual is Map) {
      final rates = Rates.fromJson({...ref.read(ratesProvider).toJson(), 'manual': manual});
      ref.read(ratesProvider.notifier).show(rates);
      documents['rates'] = rates.toJson();
    }
    prefs.removeWhere((k, _) => !AppSettings.shared.contains(k));
    if (prefs.isNotEmpty) {
      final settings = AppSettings.fromJson({...ref.read(settingsProvider).toJson(), ...prefs});
      ref.read(settingsProvider.notifier).show(settings);
      documents['settings'] = settings.toJson();
    }
    await _db.saveChanges(changes, stamps, documents: documents);

    for (final id in receipts.difference(_receiptIds())) {
      await _db.deleteFile(id);
    }
  }
}

final syncProvider = NotifierProvider<Sync, SyncState>(Sync.new);
