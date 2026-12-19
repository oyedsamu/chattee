import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';

import '../data/chat_store.dart';
import '../data/models.dart';
import 'noise.dart';
import 'radio.dart';
import 'secure_link.dart';

/// Requests and messages between people within Bluetooth range.
///
/// What travels over a link, always encrypted:
/// `request`, `accept`, `decline`, `msg` (id, text) and `ack` (id).
/// Everything can safely arrive twice. Whatever the other side may have missed
/// is sent again each time a link opens.
class NearbyService extends ChangeNotifier {
  NearbyService(this._store, this._radio) {
    _store.addListener(_sync);
    _radio?.status.addListener(notifyListeners);
    _linkSubscription = _radio?.links.listen(_onLink);
    _sync();
  }

  static const maxText = 2000;

  final ChatStore _store;
  final Radio? _radio;
  StreamSubscription<RawLink>? _linkSubscription;

  /// Open links by person, in the order they opened.
  final Map<String, List<SecureLink>> _links = {};

  /// Who [_links] belong to, or null while switched off.
  String? _activeEmail;
  Future<SimpleKeyPair>? _identity;

  /// False where there is no Bluetooth to use, such as in a browser.
  bool get supported => _radio != null;
  bool get enabled => _store.nearbyEnabled;
  RadioStatus get status => _radio?.status.value ?? RadioStatus.unsupported;
  bool inRange(String id) => _links.containsKey(id);

  /// People in range who are not contacts yet.
  List<Contact> get strangers => [
    for (final MapEntry(key: id, value: links) in _links.entries)
      if (_store.contact(id) == null)
        Contact(id: id, name: links.last.peer.name),
  ];

  /// Whether another contact already goes by this name, as an impostor would.
  bool isNameTaken(Contact person) => _store.contacts.any(
    (c) =>
        c.id != person.id &&
        c.status == ContactStatus.accepted &&
        c.name.toLowerCase() == person.name.toLowerCase(),
  );

  void setEnabled(bool value) => _store.nearbyEnabled = value;
  Future<void> openSettings() async => _radio?.openSettings();

  // What people can do.

  /// Asks a stranger to chat.
  void request(Contact person) {
    _store.putContact(person.copyWith(status: ContactStatus.requested));
    _send(person.id, {'t': 'request'});
  }

  void accept(Contact person) {
    _store.putContact(person.copyWith(status: ContactStatus.accepted));
    _greet(person.id);
  }

  void decline(Contact person) {
    _store.removeContact(person.id);
    _send(person.id, {'t': 'decline'});
  }

  void block(Contact person) =>
      _store.putContact(person.copyWith(status: ContactStatus.blocked));

  void send(Contact person, String text) {
    text = text.trim();
    if (text.isEmpty) return;
    if (text.length > maxText) text = text.substring(0, maxText);
    final random = Random.secure();
    final message = Message(
      id: base64Url.encode(List.generate(12, (_) => random.nextInt(256))),
      text: text,
      mine: true,
      at: DateTime.now(),
      delivered: false,
    );
    _store.addMessage(person.id, message);
    _sendMessage(person.id, message);
  }

  Future<String> safetyCodeFor(Contact person) async => safetyCode(
    (await (await _loadIdentity()).extractPublicKey()).bytes,
    base64Url.decode(person.id),
  );

  // Links.

  /// Follows the signed in account and its on/off switch.
  void _sync() {
    final email = enabled ? _store.me?.email : null;
    if (email == _activeEmail) return;

    final old = [for (final links in _links.values) ...links];
    _links.clear();
    for (final link in old) {
      link.close();
    }
    _activeEmail = email;
    if (email == null) {
      _identity = null;
      _radio?.stop();
    } else {
      _identity = _loadIdentity();
      _radio?.start();
    }
    notifyListeners();
  }

  Future<SimpleKeyPair> _loadIdentity() =>
      X25519().newKeyPairFromSeed(_store.identitySeed());

  Future<void> _onLink(RawLink raw) async {
    final email = _activeEmail;
    if (email == null) return SecureLink.closeRaw(raw);

    final SecureLink link;
    final String id;
    try {
      final identity = await _identity!;
      link = await SecureLink.open(
        raw,
        identity: identity,
        name: _store.me!.name,
      ).timeout(const Duration(seconds: 15));
      id = base64Url.encode(link.peer.key);
      final own = base64Url.encode((await identity.extractPublicKey()).bytes);
      if (id == own || _activeEmail != email) throw StateError('Not wanted');
    } catch (error) {
      debugPrint('Nearby: handshake failed: $error');
      return SecureLink.closeRaw(raw);
    }

    _links.putIfAbsent(id, () => []).add(link);
    final known = _store.contact(id);
    if (known != null && known.name != link.peer.name) {
      _store.putContact(known.copyWith(name: link.peer.name));
    }
    notifyListeners();
    _greet(id, link);

    try {
      await for (final message in link.messages) {
        if (_activeEmail != email) break;
        _receive(id, link, message);
      }
    } catch (error) {
      debugPrint('Nearby: link failed: $error');
    }
    _drop(id, link);
  }

  void _drop(String id, SecureLink link) {
    link.close();
    final links = _links[id];
    if (links == null || !links.remove(link)) return;
    if (links.isEmpty) _links.remove(id);
    notifyListeners();
  }

  /// Tells the other side where things stand, then sends what is waiting.
  void _greet(String id, [SecureLink? link]) {
    switch (_store.contact(id)?.status) {
      case ContactStatus.requested:
        _send(id, {'t': 'request'}, link);
      case ContactStatus.accepted:
        _send(id, {'t': 'accept'}, link);
        for (final message in _store.messages(id)) {
          if (!message.delivered) _sendMessage(id, message, link);
        }
      default:
    }
  }

  void _receive(String id, SecureLink link, Map<String, dynamic> message) {
    final contact = _store.contact(id);
    final status = contact?.status;
    if (status == ContactStatus.blocked) return;

    switch (message) {
      case {'t': 'request'}:
        if (status == ContactStatus.accepted) {
          _greet(id, link);
        } else if (status == ContactStatus.requested) {
          accept(contact!); // Both asked, so both agree.
        } else {
          _store.putContact(
            Contact(
              id: id,
              name: link.peer.name,
              status: ContactStatus.incoming,
            ),
          );
        }
      case {'t': 'accept'} when status == ContactStatus.requested:
        accept(contact!);
      case {'t': 'decline'} when status == ContactStatus.requested:
        _store.putContact(contact!.copyWith(status: ContactStatus.declined));
      case {'t': 'msg', 'id': final String key, 'text': final String text}
          when status == ContactStatus.accepted && text.isNotEmpty:
        final seen = _store.messages(id).any((m) => !m.mine && m.id == key);
        if (!seen) {
          _store.receiveMessage(
            id,
            Message(
              id: key,
              text: text.length > maxText ? text.substring(0, maxText) : text,
              mine: false,
              at: DateTime.now(),
            ),
          );
        }
        _send(id, {'t': 'ack', 'id': key}, link);
      case {'t': 'ack', 'id': final String key}:
        _store.markDelivered(id, key);
    }
  }

  void _sendMessage(String id, Message message, [SecureLink? link]) =>
      _send(id, {'t': 'msg', 'id': message.id, 'text': message.text}, link);

  /// Sends now if possible. If not, [_greet] covers it when a link next opens.
  void _send(String id, Map<String, dynamic> message, [SecureLink? link]) {
    final target = link ?? _links[id]?.last;
    target?.send(message).catchError((Object error) {
      debugPrint('Nearby: could not send: $error');
      _drop(id, target);
    });
  }

  @override
  void dispose() {
    _store.removeListener(_sync);
    _radio?.status.removeListener(notifyListeners);
    _linkSubscription?.cancel();
    _radio?.stop();
    super.dispose();
  }
}

class NearbyScope extends InheritedNotifier<NearbyService> {
  const NearbyScope({
    super.key,
    required NearbyService service,
    required super.child,
  }) : super(notifier: service);

  static NearbyService of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NearbyScope>()!.notifier!;

  /// Reads the service without listening.
  static NearbyService read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<NearbyScope>()!.notifier!;
}
