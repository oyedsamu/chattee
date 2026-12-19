import 'package:chattee/data/chat_store.dart';
import 'package:chattee/main.dart';
import 'package:chattee/nearby/nearby_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_radio.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  test('a saved conversation and a pending reply survive a restart', () async {
    final before = ChatStore(prefs)
      ..signUp('Ada', 'ada@example.com', 'secret1')
      ..send('hannah', 'level');
    before.dispose();

    final after = ChatStore(prefs, replyDelay: Duration.zero);
    expect(after.me!.name, 'Ada');
    expect(after.messages('hannah').last.text, 'level');
    expect(after.isTyping('hannah'), isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(after.messages('hannah').last.text, startsWith('Yes!'));
    expect(after.unread('hannah'), 2);
  });

  test('accounts are separate and signing out stops replies', () async {
    final store = ChatStore(prefs, replyDelay: Duration.zero)
      ..signUp('Ada', 'ada@example.com', 'secret1')
      ..send('hannah', 'level')
      ..signOut()
      ..signUp('Bola', 'bola@example.com', 'secret2');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(store.messages('hannah'), hasLength(1));
    expect(store.signUp('Ada', 'ADA@example.com', 'x'), isNotNull);
  });

  test('a reset password replaces the old one', () {
    final store = ChatStore(prefs)
      ..signUp('Ada', 'ada@example.com', 'secret1')
      ..signOut();
    expect(store.resetPassword('ada@example.com', 'Eve', 'hacked'), isNotNull);
    expect(store.resetPassword('ada@example.com', 'ada', 'secret2'), isNull);
    expect(store.signIn('ada@example.com', 'secret1'), isNotNull);
    expect(store.signIn('Ada@Example.com ', 'secret2'), isNull);
  });

  testWidgets('register, chat, clear, sign out and sign in', (tester) async {
    final store = ChatStore(prefs);
    await tester.pumpWidget(
      MyApp(store: store, nearby: NearbyService(store, null)),
    );
    expect(find.text('Nearby'), findsNothing);

    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(find.text('Enter a valid email address'), findsOneWidget);

    await tester.tap(find.text('Register Now'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Ada');
    await tester.enterText(field('Email Address'), 'ada@example.com');
    await tester.enterText(field('Password'), 'secret1');
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNWidgets(3));

    await tester.tap(find.text('Hannah'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'racecar');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(find.text('typing…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('typing…'), findsNothing);
    expect(find.textContaining('is a palindrome. Lovely'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear chat'));
    await tester.pumpAndSettle();
    expect(find.text('Say hello to Hannah'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.logout));
    await tester.pumpAndSettle();
    await tester.enterText(field('Email Address'), 'ada@example.com');
    await tester.enterText(field('Password'), 'wrong');
    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(find.textContaining('do not match'), findsOneWidget);
    await tester.enterText(field('Password'), 'secret1');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Rocky'), findsOneWidget);
  });

  testWidgets('meet someone nearby and chat', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final bola = ChatStore(prefs)..signUp('Bola', 'bola@example.com', 'secret');
    final bolaRadio = FakeRadio();
    final bolaNearby = NearbyService(bola, bolaRadio)..setEnabled(true);

    final ada = ChatStore(prefs)..signUp('Ada', 'ada@example.com', 'secret1');
    final radio = FakeRadio();
    await tester.pumpWidget(
      MyApp(store: ada, nearby: NearbyService(ada, radio)),
    );

    // Encryption runs in real time, outside the test's own clock.
    Future<void> appears(Finder finder) async {
      for (var i = 0; i < 400 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(finder, findsOneWidget);
    }

    await tester.tap(find.byType(Switch));
    await appears(find.textContaining('Looking for people'));

    await tester.runAsync(() async => radio.meet(bolaRadio));
    await appears(find.text('Ask to chat'));
    await tester.tap(find.text('Ask to chat'));
    await appears(find.text('Waiting for an answer'));
    for (var i = 0; i < 400 && bola.contacts.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.runAsync(() async => bolaNearby.accept(bola.contacts.single));
    await appears(find.text('Say hello'));

    await tester.tap(find.text('Bola'));
    await tester.pumpAndSettle();
    expect(find.text('In range'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Hi Bola');
    await tester.tap(find.byTooltip('Send'));
    await appears(find.byIcon(Icons.done));
    await tester.runAsync(
      () async => bolaNearby.send(bola.contacts.single, 'Hi Ada'),
    );
    await appears(find.text('Hi Ada'));

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Safety code'));
    await tester.pumpAndSettle();
    await appears(find.textContaining(RegExp(r'^\d{5}  \d{5}')));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.verified_user), findsOneWidget);

    radio.outOfRange();
    await appears(find.textContaining('Out of range'));
    await tester.enterText(find.byType(TextField), 'Still there?');
    await tester.tap(find.byTooltip('Send'));
    await appears(find.byIcon(Icons.schedule));
  });
}
