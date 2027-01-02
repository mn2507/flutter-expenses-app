import 'dart:convert';
import 'dart:js_interop';

import 'package:http/http.dart' as http;
import 'package:sembast/utils/sembast_import_export.dart';
import 'package:sembast_web/sembast_web.dart';

/// In `web/lock.js`, which also shows the lock screen when the page opens.
@JS('appLock')
external _Lock? get _lock;

extension type _Lock(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> available();
  external JSPromise<JSBoolean> turnOn();
  external JSPromise<_Keys?> take();
  external JSPromise<JSBoolean> check(String session);

  /// Empty without a lock, "new" until the data is encrypted, then "on".
  external String state();
  external void encrypted();
  external void remove();
  external void restart();
  external void restartOtherTabs();
}

extension type _Keys(JSObject _) implements JSObject {
  external String get session;
  external JSPromise<JSString> seal(String text);
  external JSPromise<JSString> open(String sealed);
}

/// Unlocking the web app with a passkey, which asks for the fingerprint, face
/// or screen lock. What is stored in the browser is encrypted with a key that
/// only the passkey gives, so this happens before the database can be opened.
abstract final class AppLock {
  static _Keys? _keys;

  static Future<bool> available() async => (await _lock?.available().toDart)?.toDart ?? false;

  static bool get unlockedAtStart => _keys != null;

  static String? get turnOnNote =>
      'Your device makes a passkey named “Whalespend lock”, and your entries in this browser are encrypted with it. '
      'If you delete that passkey, they can only come back from Google Drive sync or a backup.';

  /// Makes the passkey. The lock starts with [apply].
  static Future<bool> turnOn() async {
    try {
      return (await _lock!.turnOn().toDart).toDart;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> unlock({String reason = ''}) async {
    if (_keys == null) return true;
    try {
      return (await _lock!.check(_keys!.session).toDart).toDart;
    } catch (_) {
      return false;
    }
  }

  /// A browser can't.
  static const blocksScreenshots = false;

  static Future<void> setPrivate(bool on) async {}

  static Future<void> hideInRecents(bool on) async {}

  /// Starts the app again with the lock on or off, once that is saved.
  static Future<void> apply() async {
    if (_keys != null) await WebStorage._decrypt();
    _lock!.restart();
  }
}

/// The databases in this browser, encrypted while the app lock is on.
abstract final class WebStorage {
  static const main = 'expense_tracker';
  static const files = 'expense_tracker_files';

  static String _encryptedName(String name) => '${name}_locked';

  static SembastCodec? _codec;

  /// Waits until the user unlocked, and brings the storage in line with the
  /// setting. Turning the lock on or off may have been cut short.
  static Future<Database> openMain() async {
    final keys = AppLock._keys = await _lock?.take().toDart;
    if (keys != null) {
      _codec = SembastCodec(signature: 'whalespend-1', codec: _Sealed(keys));
      if (_lock!.state() == 'new') {
        await _copyAll(encrypt: true);
        _lock!.encrypted();
      }
      // Another tab may have turned the lock off while this one waited.
      if (_lock!.state() == '') _forget();
      if (_codec != null) await _delete(encrypted: false);
    }

    final db = await open(main);
    final settings = StoreRef<String, Map<String, Object?>>('kv').record('settings');
    final wanted = (await settings.get(db))?['lockEnabled'] == true;
    if (wanted == (_codec != null)) return db;
    if (_codec == null) {
      await settings.update(db, {'lockEnabled': false});
      return db;
    }
    await _decrypt();
    return open(main);
  }

  static Future<Database> open(String name) => _codec == null
      ? databaseFactoryWeb.openDatabase(name)
      : databaseFactoryWeb.openDatabase(_encryptedName(name), codec: _codec);

  /// What the server wants to see before it gives access to Google Drive.
  static String? get session => AppLock._keys?.session;

  static void restartOtherTabs() => _lock?.restartOtherTabs();

  static void _forget() {
    AppLock._keys = null;
    _codec = null;
  }

  static Future<void> _decrypt() async {
    await _copyAll(encrypt: false);
    try {
      await http.post(Uri.base.resolve('/auth/token?lock=off'), headers: {'X-Lock': session!});
    } catch (_) {
      // Without a connection the user has to sign in to Google again later.
    }
    _lock!.remove();
    await _delete(encrypted: true);
    _forget();
  }

  static Future<void> _copyAll({required bool encrypt}) async {
    for (final name in [main, files]) {
      final (from, to) = encrypt ? (name, _encryptedName(name)) : (_encryptedName(name), name);
      final source = await databaseFactoryWeb.openDatabase(from, codec: encrypt ? null : _codec);
      // Replaces what an earlier attempt left there.
      final copy = await importDatabase(
        await exportDatabase(source),
        databaseFactoryWeb,
        to,
        codec: encrypt ? _codec : null,
      );
      await copy.close();
    }
  }

  static Future<void> _delete({required bool encrypted}) async {
    for (final name in [main, files]) {
      await databaseFactoryWeb.deleteDatabase(encrypted ? _encryptedName(name) : name);
    }
  }
}

class _Sealed extends AsyncContentCodecBase {
  _Sealed(this._keys);

  final _Keys _keys;

  @override
  Future<Object?> decodeAsync(String encoded) async => jsonDecode((await _keys.open(encoded).toDart).toDart);

  @override
  Future<String> encodeAsync(Object? input) async => (await _keys.seal(jsonEncode(input)).toDart).toDart;
}
