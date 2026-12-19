import 'dart:convert';
import 'dart:typed_data';

import 'package:chattee/data/chat_store.dart';
import 'package:chattee/data/models.dart';
import 'package:chattee/nearby/nearby_service.dart';
import 'package:chattee/nearby/secure_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_radio.dart';

class Phone {
  Phone(SharedPreferences prefs, String name) : store = ChatStore(prefs) {
    store.signUp(name, '${name.toLowerCase()}@example.com', 'secret1');
    nearby = NearbyService(store, radio)..setEnabled(true);
  }

  final ChatStore store;
  final radio = FakeRadio();
  late final NearbyService nearby;

  Contact get stranger => nearby.strangers.single;
  Contact get contact => store.contacts.single;
  List<String> get received => [
    for (final m in store.messages(contact.id))
      if (!m.mine) m.text,
  ];
  bool get allDelivered => store.messages(contact.id).every((m) => m.delivered);
}

Future<void> until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// Long enough for anything already on its way to arrive.
Future<void> settle() => Future.delayed(const Duration(milliseconds: 150));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Phone ada, bola;

  // Phones in one test share storage, so each account must keep to itself.
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ada = Phone(prefs, 'Ada');
    bola = Phone(prefs, 'Bola');
  });

  Future<void> befriend() async {
    ada.radio.meet(bola.radio);
    await until(
      () => ada.nearby.strangers.isNotEmpty && bola.nearby.strangers.isNotEmpty,
    );
    ada.nearby.request(ada.stranger);
    await until(() => bola.store.contacts.isNotEmpty);
    bola.nearby.accept(bola.contact);
    await until(() => ada.contact.status == ContactStatus.accepted);
  }

  test('two people meet, agree to chat and talk both ways', () async {
    final (line, _) = ada.radio.meet(bola.radio);
    await until(() => ada.nearby.strangers.isNotEmpty);
    expect(ada.stranger.name, 'Bola');

    ada.nearby.request(ada.stranger);
    await until(() => bola.store.contacts.isNotEmpty);
    expect(bola.contact.name, 'Ada');
    expect(bola.contact.status, ContactStatus.incoming);
    bola.nearby.accept(bola.contact);
    await until(() => ada.contact.status == ContactStatus.accepted);

    final long = 'Ẹ káàárọ̀ 👋 ' * 100;
    ada.nearby.send(ada.contact, long);
    bola.nearby.send(bola.contact, 'Good morning');
    await until(() => ada.allDelivered && bola.allDelivered);
    expect(bola.received, [long.trim()]);
    expect(ada.received, ['Good morning']);
    expect(bola.store.unread(bola.contact.id), 1);

    // Nothing readable crossed the air, names included.
    final air = latin1.decode(line.sent.toBytes());
    for (final secret in ['Ada', 'request', 'msg']) {
      expect(air, isNot(contains(secret)));
    }
    expect(
      await ada.nearby.safetyCodeFor(ada.contact),
      await bola.nearby.safetyCodeFor(bola.contact),
    );
  });

  test('messages wait out of range and arrive once, in order', () async {
    await befriend();
    ada.radio.outOfRange();
    await until(() => !ada.nearby.inRange(ada.contact.id));

    for (final text in ['one', 'two', 'three']) {
      ada.nearby.send(ada.contact, text);
    }
    expect(ada.allDelivered, isFalse);

    // Both phones connect at once, so everything is sent over both links.
    ada.radio.meet(bola.radio);
    bola.radio.meet(ada.radio);
    await until(() => ada.allDelivered);
    await settle();
    expect(bola.received, ['one', 'two', 'three']);
  });

  test('a message lost as the link drops is sent again', () async {
    await befriend();
    ada.radio.outOfRange();
    await until(() => !ada.nearby.inRange(ada.contact.id));
    final (line, _) = ada.radio.meet(bola.radio);
    await until(() => ada.nearby.inRange(ada.contact.id));
    await settle();

    line.lossy = true;
    ada.nearby.send(ada.contact, 'lost');
    await settle();
    expect(bola.received, isEmpty);
    line.cut();

    ada.radio.meet(bola.radio);
    await until(() => ada.allDelivered);
    expect(bola.received, ['lost']);
  });

  test('strangers cannot send messages', () async {
    ada.radio.meet(bola.radio);
    await until(() => ada.nearby.strangers.isNotEmpty);
    // Ada pretends Bola already agreed.
    ada.nearby.accept(ada.stranger);
    ada.nearby.send(ada.contact, 'spam');
    await settle();
    expect(bola.store.contacts, isEmpty);
    expect(bola.store.messages(bola.stranger.id), isEmpty);
    expect(ada.allDelivered, isFalse);
  });

  test('declining and blocking', () async {
    ada.radio.meet(bola.radio);
    await until(() => ada.nearby.strangers.isNotEmpty);
    ada.nearby.request(ada.stranger);
    await until(() => bola.store.contacts.isNotEmpty);
    bola.nearby.decline(bola.contact);
    await until(() => ada.contact.status == ContactStatus.declined);
    expect(bola.store.contacts, isEmpty);

    ada.nearby.request(ada.contact);
    await until(() => bola.store.contacts.isNotEmpty);
    bola.nearby.block(bola.contact);
    ada.nearby.request(ada.contact);
    await settle();
    expect(bola.contact.status, ContactStatus.blocked);
    expect(ada.contact.status, ContactStatus.requested);
  });

  test('a lookalike is a different person', () async {
    await befriend();
    final prefs = await SharedPreferences.getInstance();
    final fake = Phone(prefs, 'Eve');
    fake.store.signOut();
    fake.store.signUp('Ada', 'fake@example.com', 'secret1');
    fake.nearby.setEnabled(true);

    fake.radio.meet(bola.radio);
    await until(() => bola.nearby.strangers.isNotEmpty);
    expect(bola.stranger.name, 'Ada');
    expect(bola.stranger.id, isNot(bola.contact.id));
    expect(bola.nearby.isNameTaken(bola.stranger), isTrue);
  });

  test('tampering closes the link', () async {
    await befriend();
    ada.radio.outOfRange();
    await until(() => !bola.nearby.inRange(bola.contact.id));
    final (_, end) = ada.radio.meet(bola.radio);
    await until(() => bola.nearby.inRange(bola.contact.id));
    await settle();
    end.inject(Uint8List.fromList([1, ...List.filled(18, 9)]));
    await until(() => !bola.nearby.inRange(bola.contact.id));
    expect(bola.received, isEmpty);
  });

  test('switching off disconnects, and contacts survive a restart', () async {
    await befriend();
    ada.nearby.send(ada.contact, 'hello');
    await until(() => ada.allDelivered);
    final id = ada.contact.id;
    ada.nearby.setEnabled(false);
    expect(ada.nearby.inRange(id), isFalse);
    await until(() => !bola.nearby.inRange(bola.contact.id));

    ada.nearby.send(ada.contact, 'later');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('session', 'ada@example.com');
    final restarted = ChatStore(prefs);
    expect(restarted.contact(id)!.status, ContactStatus.accepted);
    expect(
      [for (final m in restarted.messages(id)) m.delivered],
      [true, false],
    );

    // Same key after the restart, so Bola still knows who this is.
    final radio = FakeRadio();
    NearbyService(restarted, radio).setEnabled(true);
    radio.meet(bola.radio);
    await until(() => bola.received.length == 2);
    expect(bola.received, ['hello', 'later']);
    expect(bola.nearby.strangers, isEmpty);
  });

  test('names from strangers are tidied up', () {
    expect(SecureLink.cleanName(' A\n\u202eda\u0000 '), 'A da');
    expect(SecureLink.cleanName('\u200b'), 'Someone');
    expect(SecureLink.cleanName('😀' * 50).runes, hasLength(40));
  });
}
