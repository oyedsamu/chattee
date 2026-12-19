import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'noise.dart';
import 'radio.dart';

/// An encrypted, authenticated link to one person.
class SecureLink {
  SecureLink._(this._raw, this._frames, this._send, this._receive, this.peer);

  static final _prologue = utf8.encode('chattee/1');

  // The first byte of each packet says where it sits in its frame.
  static const _more = 0;
  static const _last = 1;
  static const _bye = 2;

  /// The largest message Noise allows.
  static const _maxFrame = 65535;

  final RawLink _raw;
  final StreamIterator<Uint8List> _frames;
  final NoiseCipher _send;
  final NoiseCipher _receive;
  final ({List<int> key, String name}) peer;

  Future<void> _sending = Future.value();
  bool _closed = false;

  /// Runs the handshake. Names travel encrypted, never in the clear.
  static Future<SecureLink> open(
    RawLink raw, {
    required SimpleKeyPair identity,
    required String name,
  }) async {
    final frames = StreamIterator(_readFrames(raw.packets));
    Future<Uint8List> next() async {
      if (await frames.moveNext()) return frames.current;
      throw StateError('Link closed during the handshake');
    }

    final noise = await NoiseXX.start(
      initiator: raw.outgoing,
      identity: identity,
      prologue: _prologue,
    );
    final hello = utf8.encode(name);
    final List<int> theirHello;
    if (raw.outgoing) {
      await _writeFrame(raw, await noise.writeFirst(const []));
      theirHello = await noise.readSecond(await next());
      await _writeFrame(raw, await noise.writeThird(hello));
    } else {
      await noise.readFirst(await next());
      await _writeFrame(raw, await noise.writeSecond(hello));
      theirHello = await noise.readThird(await next());
    }
    final ciphers = await noise.split();
    return SecureLink._(raw, frames, ciphers.send, ciphers.receive, (
      key: noise.theirStatic,
      name: cleanName(utf8.decode(theirHello, allowMalformed: true)),
    ));
  }

  /// Messages until the link closes. Anything tampered with ends the stream
  /// with an error. Listen once.
  Stream<Map<String, dynamic>> get messages async* {
    while (await _frames.moveNext()) {
      final plain = await _receive.decrypt(_frames.current);
      yield jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    }
  }

  /// Sends one message after any already on their way.
  Future<void> send(Map<String, dynamic> message) {
    final result = _sending.then((_) async {
      if (_closed) throw StateError('Link closed');
      final plain = utf8.encode(jsonEncode(message));
      await _writeFrame(_raw, await _send.encrypt(plain));
    });
    _sending = result.catchError((_) {});
    return result;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await closeRaw(_raw);
  }

  /// Says goodbye first, since an iPhone cannot hang up on a phone that
  /// connected to it.
  static Future<void> closeRaw(RawLink raw) async {
    try {
      await raw
          .send(Uint8List.fromList([_bye]))
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Already gone.
    }
    try {
      await raw.close();
    } catch (_) {
      // Already gone.
    }
  }

  static Future<void> _writeFrame(RawLink raw, Uint8List frame) async {
    if (frame.length > _maxFrame) throw ArgumentError('Message too long');
    final size = await raw.maxPacket() - 1;
    for (var start = 0; start < frame.length; start += size) {
      final end = (start + size).clamp(0, frame.length);
      final packet = Uint8List(end - start + 1)
        ..[0] = end == frame.length ? _last : _more
        ..setRange(1, end - start + 1, frame, start);
      await raw.send(packet);
    }
  }

  static Stream<Uint8List> _readFrames(Stream<Uint8List> packets) async* {
    final buffer = BytesBuilder();
    await for (final packet in packets) {
      if (packet.isEmpty) continue;
      if (packet[0] == _bye) return;
      buffer.add(Uint8List.sublistView(packet, 1));
      if (buffer.length > _maxFrame) {
        throw const FormatException('Message too long');
      }
      if (packet[0] == _last) yield buffer.takeBytes();
    }
  }

  /// Names come from strangers, so keep them to one short printable line.
  static String cleanName(String name) {
    final clean = name
        .replaceAll(RegExp(r'[\p{C}\s]+', unicode: true), ' ')
        .trim();
    if (clean.isEmpty) return 'Someone';
    return String.fromCharCodes(clean.runes.take(40));
  }
}
