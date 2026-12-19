import 'dart:convert';
import 'dart:typed_data';

import 'package:chattee/nearby/noise.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List unhex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

String hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

// Published vectors for Noise_XX_25519_ChaChaPoly_SHA256, from
// github.com/haskell-cryptography/cacophony (vectors/cacophony.txt).
const prologue = '4a6f686e2047616c74';
const initStatic =
    'e61ef9919cde45dd5f82166404bd08e38bceb5dfdfded0a34c8df7ed542214d1';
const initEphemeral =
    '893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a';
const respStatic =
    '4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893';
const respEphemeral =
    'bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b';
const handshakeHash =
    'c8e5f64e846193be2a834104c2a009868d6c9f3bd3c186299888b488b2f1f58e';
const vectors = [
  (
    '4c756477696720766f6e204d69736573',
    'ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c7944'
        '4c756477696720766f6e204d69736573',
  ),
  (
    '4d757272617920526f746862617264',
    '95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f144808843'
        '81cbad1f276e038c48378ffce2b65285e08d6b68aaa3629a5a8639392490e5b9'
        'bd5269c2f1e4f488ed8831161f19b7815528f8982ffe09be9b5c412f8a0db50f'
        '8814c7194e83f23dbd8d162c9326ad',
  ),
  (
    '462e20412e20486179656b',
    'c7195ffacac1307ff99046f219750fc47693e23c3cb08b89c2af808b444850a8'
        '0ae475b9df0f169ae80a89be0865b57f58c9fea0d4ec82a286427402f113e4b6'
        'ae769a1d95941d49b25030',
  ),
  (
    '4361726c204d656e676572',
    '96763ed773f8e47bb3712f0e29b3060ffc956ffc146cee53d5e1df',
  ),
  (
    '4a65616e2d426170746973746520536179',
    '3e40f15f6f3a46ae446b253bf8b1d9ffb6ed9b174d272328ff91a7e2e5c79c07f5',
  ),
  (
    '457567656e2042f6686d20766f6e2042617765726b',
    'eb3f3515110702e047a6c9da4478b6ead94873c11c0f2d710ddb3f09fce024b3'
        'a58502ae3f',
  ),
];

void main() {
  Future<SimpleKeyPair> pair(String seed) =>
      X25519().newKeyPairFromSeed(unhex(seed));

  test('matches the published Noise XX vectors', () async {
    final alice = await NoiseXX.start(
      initiator: true,
      identity: await pair(initStatic),
      ephemeral: await pair(initEphemeral),
      prologue: unhex(prologue),
    );
    final bob = await NoiseXX.start(
      initiator: false,
      identity: await pair(respStatic),
      ephemeral: await pair(respEphemeral),
      prologue: unhex(prologue),
    );

    final steps = [
      (alice.writeFirst, bob.readFirst),
      (bob.writeSecond, alice.readSecond),
      (alice.writeThird, bob.readThird),
    ];
    for (final (i, (write, read)) in steps.indexed) {
      final (payload, expected) = vectors[i];
      final wire = await write(unhex(payload));
      expect(hex(wire), expected, reason: 'handshake message ${i + 1}');
      expect(hex(await read(wire)), payload);
    }
    expect(hex(alice.handshakeHash), handshakeHash);
    expect(hex(bob.handshakeHash), handshakeHash);
    expect(
      bob.theirStatic,
      (await (await pair(initStatic)).extractPublicKey()).bytes,
    );

    // After the handshake the vectors alternate, starting with the responder.
    final a = await alice.split();
    final b = await bob.split();
    for (var i = 3; i < vectors.length; i++) {
      final (from, to) = i.isOdd ? (b.send, a.receive) : (a.send, b.receive);
      final (payload, expected) = vectors[i];
      final wire = await from.encrypt(unhex(payload));
      expect(hex(wire), expected, reason: 'message ${i + 1}');
      expect(hex(await to.decrypt(wire)), payload);
    }
  });

  test('rejects tampering, replays and weak keys', () async {
    final key = List.filled(32, 7);
    final sender = NoiseCipher(key);
    final first = await sender.encrypt(utf8.encode('hi'));
    final tampered = Uint8List.fromList(first)..[0] ^= 1;
    await expectLater(NoiseCipher(key).decrypt(tampered), throwsA(anything));

    final receiver = NoiseCipher(key);
    await receiver.decrypt(first);
    await expectLater(receiver.decrypt(first), throwsA(anything));

    final victim = await NoiseXX.start(
      initiator: false,
      identity: await pair(respStatic),
      prologue: const [],
    );
    await victim.readFirst(Uint8List(32)); // An all-zero public key.
    await expectLater(victim.writeSecond(const []), throwsA(anything));
  });

  test('safety codes match on both sides and differ between people', () async {
    final a = List.filled(32, 1), b = List.filled(32, 2);
    final code = await safetyCode(a, b);
    expect(code, matches(RegExp(r'^(\d{5} ){11}\d{5}$')));
    expect(await safetyCode(b, a), code);
    expect(await safetyCode(a, List.filled(32, 3)), isNot(code));
  });
}
