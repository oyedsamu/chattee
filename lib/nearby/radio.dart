import 'package:flutter/foundation.dart';

enum RadioStatus { off, starting, on, bluetoothOff, denied, unsupported }

/// Finds nearby phones and opens links to them. `BleRadio` does this over
/// Bluetooth; tests use an in-memory one.
abstract interface class Radio {
  ValueListenable<RadioStatus> get status;

  /// Links opened by either side. Two phones may well open two.
  Stream<RawLink> get links;

  Future<void> start();
  Future<void> stop();
  Future<void> openSettings();
}

/// An unencrypted connection that carries small packets, in order.
abstract interface class RawLink {
  /// Whether this phone made the connection.
  bool get outgoing;

  /// Buffers until listened to, and closes when the connection drops.
  Stream<Uint8List> get packets;

  Future<int> maxPacket();
  Future<void> send(Uint8List packet);
  Future<void> close();
}
