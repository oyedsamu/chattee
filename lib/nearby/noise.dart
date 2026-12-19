import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// The Noise_XX_25519_ChaChaPoly_SHA256 handshake (noiseprotocol.org).
///
/// Two strangers end up with a private channel and proof that the other side
/// holds the key it claims. `test/noise_test.dart` checks this code against the
/// published test vectors, so change it only with those passing.
class NoiseXX {
  NoiseXX._(this._initiator, this._static, this._ephemeral, this._h) : _ck = _h;

  static const _name = 'Noise_XX_25519_ChaChaPoly_SHA256';
  static final _x25519 = X25519();

  static Future<NoiseXX> start({
    required bool initiator,
    required SimpleKeyPair identity,
    required List<int> prologue,
    SimpleKeyPair? ephemeral, // Only tests choose this.
  }) async {
    // The name is exactly 32 bytes, so it is the first hash as it stands.
    final noise = NoiseXX._(
      initiator,
      identity,
      ephemeral ?? await _x25519.newKeyPair(),
      ascii.encode(_name),
    );
    await noise._mixHash(prologue);
    return noise;
  }

  final bool _initiator;
  final SimpleKeyPair _static;
  final SimpleKeyPair _ephemeral;

  List<int> _ck;
  List<int> _h;
  NoiseCipher? _cipher;
  SimplePublicKey? _theirEphemeral;
  SimplePublicKey? _theirStatic;

  /// The other side's identity. Proven only once the handshake is complete.
  List<int> get theirStatic => _theirStatic!.bytes;

  List<int> get handshakeHash => _h;

  // -> e
  Future<Uint8List> writeFirst(List<int> payload) async =>
      _join([await _writeEphemeral(), await _encrypt(payload)]);

  Future<List<int>> readFirst(Uint8List message) async {
    await _readEphemeral(_take(message, 0, 32));
    return _decrypt(Uint8List.sublistView(message, 32));
  }

  // <- e, ee, s, es
  Future<Uint8List> writeSecond(List<int> payload) async {
    final e = await _writeEphemeral();
    await _mixKey(_ephemeral, _theirEphemeral!);
    final s = await _encrypt((await _static.extractPublicKey()).bytes);
    await _mixKey(_static, _theirEphemeral!);
    return _join([e, s, await _encrypt(payload)]);
  }

  Future<List<int>> readSecond(Uint8List message) async {
    await _readEphemeral(_take(message, 0, 32));
    await _mixKey(_ephemeral, _theirEphemeral!);
    _theirStatic = _publicKey(await _decrypt(_take(message, 32, 80)));
    await _mixKey(_ephemeral, _theirStatic!);
    return _decrypt(Uint8List.sublistView(message, 80));
  }

  // -> s, se
  Future<Uint8List> writeThird(List<int> payload) async {
    final s = await _encrypt((await _static.extractPublicKey()).bytes);
    await _mixKey(_static, _theirEphemeral!);
    return _join([s, await _encrypt(payload)]);
  }

  Future<List<int>> readThird(Uint8List message) async {
    _theirStatic = _publicKey(await _decrypt(_take(message, 0, 48)));
    await _mixKey(_ephemeral, _theirStatic!);
    return _decrypt(Uint8List.sublistView(message, 48));
  }

  /// The two one-way channels to use after the third message.
  Future<({NoiseCipher send, NoiseCipher receive})> split() async {
    final (a, b) = await _hkdf(const []);
    final first = NoiseCipher(a);
    final second = NoiseCipher(b);
    return _initiator
        ? (send: first, receive: second)
        : (send: second, receive: first);
  }

  Future<List<int>> _writeEphemeral() async {
    final bytes = (await _ephemeral.extractPublicKey()).bytes;
    await _mixHash(bytes);
    return bytes;
  }

  Future<void> _readEphemeral(Uint8List bytes) async {
    _theirEphemeral = _publicKey(bytes);
    await _mixHash(bytes);
  }

  Future<void> _mixHash(List<int> data) async {
    _h = (await Sha256().hash([..._h, ...data])).bytes;
  }

  Future<void> _mixKey(SimpleKeyPair mine, SimplePublicKey theirs) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: theirs,
    );
    final bytes = await shared.extractBytes();
    // A malicious key can force an all-zero secret that anyone could guess.
    if (bytes.every((b) => b == 0)) throw const FormatException('Weak key');
    final (ck, key) = await _hkdf(bytes);
    _ck = ck;
    _cipher = NoiseCipher(key);
  }

  Future<(List<int>, List<int>)> _hkdf(List<int> input) async {
    final hmac = Hmac.sha256();
    Future<List<int>> mac(List<int> key, List<int> data) async =>
        (await hmac.calculateMac(data, secretKey: SecretKey(key))).bytes;
    final temp = await mac(_ck, input);
    final first = await mac(temp, const [1]);
    final second = await mac(temp, [...first, 2]);
    return (first, second);
  }

  Future<List<int>> _encrypt(List<int> plain) async {
    final out = await _cipher?.encrypt(plain, aad: _h) ?? plain;
    await _mixHash(out);
    return out;
  }

  Future<List<int>> _decrypt(Uint8List data) async {
    final out = await _cipher?.decrypt(data, aad: _h) ?? data;
    await _mixHash(data);
    return out;
  }

  static SimplePublicKey _publicKey(List<int> bytes) =>
      SimplePublicKey(List.unmodifiable(bytes), type: KeyPairType.x25519);

  static Uint8List _take(Uint8List message, int start, int end) {
    if (message.length < end) throw const FormatException('Message too short');
    return Uint8List.sublistView(message, start, end);
  }

  static Uint8List _join(List<List<int>> parts) {
    final out = BytesBuilder(copy: false);
    parts.forEach(out.add);
    return out.takeBytes();
  }
}

/// One direction of an encrypted channel. Each message uses the next nonce, so
/// a replayed, dropped or reordered message fails to decrypt.
class NoiseCipher {
  NoiseCipher(List<int> key) : _key = SecretKey(key);

  static const _macLength = 16;
  static final _aead = Chacha20.poly1305Aead();

  final SecretKey _key;
  int _count = 0;

  Uint8List _nextNonce() {
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint32(4, _count++, Endian.little);
    if (_count > 0xffffffff) throw StateError('Channel used up');
    return nonce;
  }

  Future<Uint8List> encrypt(List<int> plain, {List<int> aad = const []}) async {
    final box = await _aead.encrypt(
      plain,
      secretKey: _key,
      nonce: _nextNonce(),
      aad: aad,
    );
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  Future<List<int>> decrypt(Uint8List data, {List<int> aad = const []}) {
    final end = data.length - _macLength;
    if (end < 0) throw const FormatException('Message too short');
    return _aead.decrypt(
      SecretBox(
        Uint8List.sublistView(data, 0, end),
        nonce: _nextNonce(),
        mac: Mac(Uint8List.sublistView(data, end)),
      ),
      secretKey: _key,
      aad: aad,
    );
  }
}

/// Sixty digits that match on both phones only if nobody sits in between.
Future<String> safetyCode(List<int> mine, List<int> theirs) async {
  Future<String> digits(List<int> key) async {
    final hash = (await Sha256().hash([
      ...utf8.encode('chattee safety code'),
      ...key,
    ])).bytes;
    return [
      for (var i = 0; i < 30; i += 5)
        (hash
                .sublist(i, i + 5)
                .fold(0, (sum, byte) => (sum * 256 + byte) % 100000))
            .toString()
            .padLeft(5, '0'),
    ].join(' ');
  }

  final halves = [await digits(mine), await digits(theirs)]..sort();
  return halves.join(' ');
}
