import 'dart:async';
import 'dart:math';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';

import 'radio.dart';

/// [Radio] over Bluetooth Low Energy, for Android and iOS.
///
/// Each phone both advertises and scans. Whoever scans first connects, then
/// writes to the one characteristic and is notified through it.
class BleRadio implements Radio {
  static final _serviceId = UUID.fromString(
    '7c1e0001-5b0a-4f7e-9d55-c4a77ee02020',
  );
  static final _channelId = UUID.fromString(
    '7c1e0002-5b0a-4f7e-9d55-c4a77ee02020',
  );
  static const _connectTimeout = Duration(seconds: 12);
  static const _retryAfter = Duration(seconds: 8);

  static bool get _android => defaultTargetPlatform == TargetPlatform.android;

  late final _central = CentralManager();
  late final _peripheral = PeripheralManager();
  final _status = ValueNotifier(RadioStatus.off);
  final _links = StreamController<RawLink>();
  final List<StreamSubscription<void>> _subscriptions = [];

  final Map<Peripheral, _BleLink> _outgoing = {};
  final Map<Central, _BleLink> _incoming = {};
  final Map<Peripheral, DateTime> _retryAt = {};

  Future<void> _queue = Future.value();
  GATTCharacteristic? _channel;
  bool _wanted = false;
  bool _connecting = false;

  @override
  ValueListenable<RadioStatus> get status => _status;
  @override
  Stream<RawLink> get links => _links.stream;
  @override
  Future<void> openSettings() => _central.showAppSettings();

  @override
  Future<void> start() {
    _wanted = true;
    return _enqueue(() async {
      if (!_wanted) return;
      if (_status.value == RadioStatus.off) {
        _status.value = RadioStatus.starting;
      }
      if (_subscriptions.isEmpty) _listen();
      if (_android) {
        // Only Android needs asking. iOS asks by itself on first use.
        final allowed =
            await _central.authorize() && await _peripheral.authorize();
        if (!allowed) {
          _status.value = RadioStatus.denied;
          return;
        }
      }
      await _update();
    });
  }

  @override
  Future<void> stop() {
    _wanted = false;
    return _enqueue(() async {
      if (_wanted || _status.value == RadioStatus.off) return;
      for (final subscription in _subscriptions) {
        await subscription.cancel();
      }
      _subscriptions.clear();
      if (_status.value == RadioStatus.on) await _goQuiet();
      for (final link in [..._outgoing.values, ..._incoming.values]) {
        await link.close();
      }
      _outgoing.clear();
      _incoming.clear();
      _retryAt.clear();
      _status.value = RadioStatus.off;
    });
  }

  /// Runs one change at a time, so fast switching cannot interleave.
  Future<void> _enqueue(Future<void> Function() job) =>
      _queue = _queue.then((_) => job()).catchError((Object error) {
        debugPrint('Bluetooth: $error');
      });

  void _listen() {
    _subscriptions.addAll([
      _central.stateChanged.listen((_) => _enqueue(_update)),
      _peripheral.stateChanged.listen((_) => _enqueue(_update)),
      _central.discovered.listen((e) => _connect(e.peripheral)),
      _central.connectionStateChanged.listen((e) {
        if (e.state == ConnectionState.disconnected) _lost(e.peripheral);
      }),
      _central.characteristicNotified.listen((e) {
        if (e.characteristic.uuid == _channelId) {
          _outgoing[e.peripheral]?.add(e.value);
        }
      }),
      _peripheral.characteristicNotifyStateChanged.listen((e) {
        _incoming.remove(e.central)?.ended();
        if (e.state) _welcome(e.central, e.characteristic);
      }),
      _peripheral.characteristicWriteRequested.listen((e) async {
        _incoming[e.central]?.add(e.request.value);
        try {
          await _peripheral.respondWriteRequest(e.request);
        } catch (error) {
          debugPrint('Bluetooth: could not confirm a write: $error');
        }
      }),
      // iOS does not report this. There, unsubscribing covers it.
      if (_android)
        _peripheral.connectionStateChanged.listen((e) {
          if (e.state == ConnectionState.disconnected) {
            _incoming.remove(e.central)?.ended();
          }
        }),
    ]);
  }

  /// Brings advertising and scanning in line with the state of Bluetooth.
  Future<void> _update() async {
    if (!_wanted) return;
    final states = {_central.state, _peripheral.state};
    final next = switch (states) {
      _ when states.contains(BluetoothLowEnergyState.unsupported) =>
        RadioStatus.unsupported,
      _ when states.contains(BluetoothLowEnergyState.unauthorized) =>
        RadioStatus.denied,
      _ when states.contains(BluetoothLowEnergyState.poweredOff) =>
        RadioStatus.bluetoothOff,
      _ when states.contains(BluetoothLowEnergyState.unknown) =>
        RadioStatus.starting,
      _ => RadioStatus.on,
    };
    if (next == _status.value) return;

    if (next != RadioStatus.on) {
      for (final link in [..._outgoing.values, ..._incoming.values]) {
        link.ended();
      }
      _outgoing.clear();
      _incoming.clear();
      _status.value = next;
      return;
    }

    // The old service is gone if Bluetooth was switched off and on.
    await _peripheral.removeAllServices();
    final channel = GATTCharacteristic.mutable(
      uuid: _channelId,
      properties: [
        GATTCharacteristicProperty.write,
        GATTCharacteristicProperty.notify,
      ],
      permissions: [GATTCharacteristicPermission.write],
      descriptors: [],
    );
    await _peripheral.addService(
      GATTService(
        uuid: _serviceId,
        isPrimary: true,
        includedServices: [],
        characteristics: [channel],
      ),
    );
    _channel = channel;
    // Never set a name here: on Android that renames the whole phone.
    await _peripheral.startAdvertising(
      Advertisement(serviceUUIDs: [_serviceId]),
    );
    await _central.startDiscovery(serviceUUIDs: [_serviceId]);
    _status.value = RadioStatus.on;
  }

  Future<void> _goQuiet() async {
    for (final stop in [
      _central.stopDiscovery,
      _peripheral.stopAdvertising,
      _peripheral.removeAllServices,
    ]) {
      try {
        await stop();
      } catch (error) {
        debugPrint('Bluetooth: $error');
      }
    }
  }

  void _welcome(Central central, GATTCharacteristic characteristic) {
    if (characteristic.uuid != _channelId) return;
    final link = _BleLink(
      outgoing: false,
      onSend: (packet) =>
          _peripheral.notifyCharacteristic(central, _channel!, value: packet),
      onMaxPacket: () => _peripheral.getMaximumNotifyLength(central),
      onClose: () async {
        _incoming.remove(central);
        // iOS cannot hang up. The goodbye packet asks the other side to.
        if (_android) await _peripheral.disconnect(central);
      },
    );
    _incoming[central] = link;
    _links.add(link);
  }

  /// Phones advertise constantly, so anyone skipped here comes round again.
  Future<void> _connect(Peripheral peripheral) async {
    if (!_wanted || _connecting || _outgoing.containsKey(peripheral)) return;
    if (_retryAt[peripheral]?.isAfter(DateTime.now()) ?? false) return;

    _connecting = true;
    try {
      await _central.connect(peripheral).timeout(_connectTimeout);
      await _open(peripheral).timeout(_connectTimeout);
    } catch (error) {
      debugPrint('Bluetooth: could not connect: $error');
      _lost(peripheral);
      await _hangUp(peripheral);
    } finally {
      _connecting = false;
    }
  }

  Future<void> _open(Peripheral peripheral) async {
    if (_android) await _central.requestMTU(peripheral, mtu: 517);
    final services = await _central.discoverGATT(peripheral);
    final channel = services
        .firstWhere((s) => s.uuid == _serviceId)
        .characteristics
        .firstWhere((c) => c.uuid == _channelId);

    final link = _BleLink(
      outgoing: true,
      onSend: (packet) => _central.writeCharacteristic(
        peripheral,
        channel,
        value: packet,
        type: GATTCharacteristicWriteType.withResponse,
      ),
      // The limit for writes without a response is what fits in one packet.
      // Staying within it avoids slow, badly supported long writes.
      onMaxPacket: () => _central.getMaximumWriteLength(
        peripheral,
        type: GATTCharacteristicWriteType.withoutResponse,
      ),
      onClose: () async {
        _lost(peripheral);
        await _hangUp(peripheral);
      },
    );
    _outgoing[peripheral] = link;
    await _central.setCharacteristicNotifyState(
      peripheral,
      channel,
      state: true,
    );
    _links.add(link);
  }

  void _lost(Peripheral peripheral) {
    _retryAt[peripheral] = DateTime.now().add(_retryAfter);
    _outgoing.remove(peripheral)?.ended();
  }

  Future<void> _hangUp(Peripheral peripheral) async {
    try {
      await _central.disconnect(peripheral);
    } catch (_) {
      // Already disconnected.
    }
  }
}

class _BleLink implements RawLink {
  _BleLink({
    required this.outgoing,
    required this.onSend,
    required this.onMaxPacket,
    required this.onClose,
  });

  @override
  final bool outgoing;
  final Future<void> Function(Uint8List packet) onSend;
  final Future<int> Function() onMaxPacket;
  final Future<void> Function() onClose;
  final _packets = StreamController<Uint8List>();

  @override
  Stream<Uint8List> get packets => _packets.stream;

  void add(Uint8List packet) {
    if (!_packets.isClosed) _packets.add(packet);
  }

  /// Marks the connection as gone.
  void ended() {
    if (!_packets.isClosed) _packets.close();
  }

  @override
  Future<int> maxPacket() async => min(await onMaxPacket(), 512);

  @override
  Future<void> send(Uint8List packet) {
    if (_packets.isClosed) throw StateError('Link closed');
    return onSend(packet);
  }

  @override
  Future<void> close() async {
    if (_packets.isClosed) return;
    ended();
    await onClose();
  }
}
