import 'dart:async';
import 'dart:typed_data';

import 'package:chattee/nearby/radio.dart';
import 'package:flutter/foundation.dart';

/// A radio that reaches other [FakeRadio]s in memory.
class FakeRadio implements Radio {
  final _links = StreamController<RawLink>();
  final _open = <FakeLink>[];

  @override
  final ValueNotifier<RadioStatus> status = ValueNotifier(RadioStatus.off);
  @override
  Stream<RawLink> get links => _links.stream;

  @override
  Future<void> start() async => status.value = RadioStatus.on;
  @override
  Future<void> stop() async {
    status.value = RadioStatus.off;
    outOfRange();
  }

  @override
  Future<void> openSettings() async {}

  /// Connects to [other]. Returns both ends.
  (FakeLink, FakeLink) meet(FakeRadio other) {
    final mine = FakeLink(outgoing: true);
    final theirs = FakeLink(outgoing: false);
    mine.other = theirs;
    theirs.other = mine;
    _open.add(mine);
    other._open.add(theirs);
    _links.add(mine);
    other._links.add(theirs);
    return (mine, theirs);
  }

  void outOfRange() {
    for (final link in _open) {
      link.cut();
    }
    _open.clear();
  }
}

class FakeLink implements RawLink {
  FakeLink({required this.outgoing});

  @override
  final bool outgoing;
  late final FakeLink other;
  final _packets = StreamController<Uint8List>();

  /// Everything this end sent, as an eavesdropper would record it.
  final sent = BytesBuilder();

  /// Loses packets silently, as a link does just before it drops.
  bool lossy = false;

  @override
  Stream<Uint8List> get packets => _packets.stream;
  @override
  Future<int> maxPacket() async => 20; // The smallest Bluetooth allows.

  @override
  Future<void> send(Uint8List packet) async {
    if (_packets.isClosed) throw StateError('Link closed');
    if (packet.length > 20) throw ArgumentError('Packet too large');
    sent.add(packet);
    if (!lossy && !other._packets.isClosed) other._packets.add(packet);
  }

  void inject(Uint8List packet) => _packets.add(packet);

  void cut() {
    for (final end in [this, other]) {
      if (!end._packets.isClosed) end._packets.close();
    }
  }

  @override
  Future<void> close() async => cut();
}
