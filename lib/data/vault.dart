import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';
import 'package:sembast/sembast.dart';

/// Encrypts what the app stores, with one key for everything on this device
/// (ChaCha20-Poly1305). Anything changed from outside is refused, not read.
class Vault {
  Vault(List<int> key) : _key = SecretKeyData(key);

  final SecretKeyData _key;

  // Written in Dart, which for the many small records here is faster than
  // asking the platform once for each of them.
  static final _cipher = DartChacha20.poly1305Aead();
  static const _nonceLength = 12;
  static const _macLength = 16;

  static Uint8List newKey() => Uint8List.fromList(SecretKeyData.random(length: 32).bytes);

  /// [context] says what the bytes are, and is needed to read them again. It
  /// keeps one thing from being passed off as another.
  Future<Uint8List> seal(List<int> bytes, {String context = ''}) async => (await _cipher.encrypt(
    bytes,
    secretKey: _key,
    nonce: _cipher.newNonce(),
    aad: utf8.encode(context),
  )).concatenation();

  /// Throws a [SecretBoxAuthenticationError] when [sealed] was made with
  /// another key or changed.
  Future<Uint8List> open(Uint8List sealed, {String context = ''}) async => Uint8List.fromList(
    await _cipher.decrypt(
      SecretBox.fromConcatenation(sealed, nonceLength: _nonceLength, macLength: _macLength),
      secretKey: _key,
      aad: utf8.encode(context),
    ),
  );

  /// Has the database encrypt every record. Its signature makes opening it
  /// with the wrong key fail before anything is read or written.
  late final SembastCodec codec = SembastCodec(signature: 'whalespend-1', codec: _RecordCodec(this));
}

class _RecordCodec extends AsyncContentCodecBase {
  _RecordCodec(this._vault);

  final Vault _vault;

  @override
  Future<String> encodeAsync(Object? input) async => base64Encode(await _vault.seal(utf8.encode(jsonEncode(input))));

  @override
  Future<Object?> decodeAsync(String encoded) async =>
      jsonDecode(utf8.decode(await _vault.open(base64Decode(encoded))));
}
