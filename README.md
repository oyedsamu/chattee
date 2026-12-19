# Chattee

A chat app built with Flutter. Started in October 2020, finished in December 2026.

There is no server. Chat with people around you over Bluetooth, or with three
built-in friends who always reply.

## Chat with people nearby

Switch on **Nearby** on two phones with Chattee open. Ask someone to chat, and
once they accept you can talk without any internet connection.

- Range is roughly 10 to 30 metres indoors.
- Messages sent out of range wait, then arrive when you meet again.
- Keep the app open on both phones. Phones limit Bluetooth in the background.
- It works between Android and iOS. The web version has only the built-in
  friends.

Messages are encrypted between the two phones with the
[Noise](https://noiseprotocol.org) XX handshake. The code is tested against the
published vectors but has not had a security audit. To be sure nobody sits in
between, compare the safety code in the chat menu, in person.

While Nearby is on, anyone in range running Chattee can see your name.

## Built-in friends

Each one grew out of another small project from 2020:

| Friend | What they do |
| --- | --- |
| 🎱 Magic 8 Ball | Answers yes or no questions |
| ✊ Rocky | Plays rock, paper, scissors |
| 🪞 Hannah | Checks whether a phrase is a palindrome |

## Run it

```sh
flutter pub get
flutter run
```

It runs on Android, iOS and the web. Run the tests with `flutter test`.

## How it fits together

- `lib/pages/`: the screens
- `lib/widgets/widgets.dart`: the theme and shared widgets
- `lib/data/friends.dart`: the friends. Add one to the list and it appears in the app.
- `lib/data/chat_store.dart`: accounts, messages and storage
- `lib/nearby/nearby_service.dart`: requests, delivery and contacts
- `lib/nearby/secure_link.dart`, `noise.dart`: encryption
- `lib/nearby/ble_radio.dart`: Bluetooth itself, kept thin because only real
  phones can test it

## Good to know

Accounts only keep profiles apart on one device. Passwords are hashed, but
messages and your Nearby key are stored unencrypted in the app's private
storage, so sign in is not protection against someone holding your unlocked
phone. Reinstalling the app gives you a new identity, and people will see you as
someone new.
