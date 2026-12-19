import 'package:flutter/material.dart';

import '../data/chat_store.dart';
import '../data/models.dart';
import '../nearby/nearby_service.dart';
import '../nearby/radio.dart';
import '../widgets/widgets.dart';

/// The top of the chat list: the Nearby switch, and everyone who is in range
/// or waiting for an answer but is not a contact yet.
class NearbySection extends StatelessWidget {
  const NearbySection({super.key});

  @override
  Widget build(BuildContext context) {
    final nearby = NearbyScope.of(context);
    final store = StoreScope.of(context);
    // People who ask to chat come first.
    final people = [
      for (final c in store.contacts)
        if (c.status == ContactStatus.incoming) c,
      ...nearby.strangers,
      for (final c in store.contacts)
        if (c.status
            case ContactStatus.requested ||
                ContactStatus.declined ||
                ContactStatus.blocked)
          c,
    ];

    final explanation = !nearby.enabled
        ? 'Chat with people around you, without the internet. '
              'While this is on, anyone near you with Chattee can see your name.'
        : switch (nearby.status) {
            RadioStatus.on when people.isEmpty =>
              'Looking for people with Chattee open…',
            RadioStatus.on => 'On. People near you can see your name.',
            RadioStatus.off || RadioStatus.starting => 'Starting…',
            RadioStatus.bluetoothOff => 'Turn on Bluetooth to find people.',
            RadioStatus.denied => 'Chattee is not allowed to use Bluetooth.',
            RadioStatus.unsupported =>
              'This device cannot chat over Bluetooth.',
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: const Text('Nearby'),
          subtitle: Text(
            explanation,
            style: const TextStyle(color: Colors.white70),
          ),
          value: nearby.enabled,
          onChanged: nearby.setEnabled,
        ),
        if (nearby.enabled && nearby.status == RadioStatus.denied)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton(
                onPressed: nearby.openSettings,
                child: const Text('Open settings'),
              ),
            ),
          ),
        if (nearby.enabled)
          for (final person in people) _PersonTile(person, nearby, store),
        const Divider(height: 24),
      ],
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile(this.person, this.nearby, this.store);

  final Contact person;
  final NearbyService nearby;
  final ChatStore store;

  @override
  Widget build(BuildContext context) {
    final status = person.status;
    final (text, actions) = switch (status) {
      ContactStatus.incoming => (
        'Wants to chat',
        [
          ('Decline', () => nearby.decline(person)),
          ('Accept', () => nearby.accept(person)),
        ],
      ),
      ContactStatus.requested => (
        'Waiting for an answer',
        [('Cancel', () => store.removeContact(person.id))],
      ),
      ContactStatus.declined => (
        'Declined your request',
        [('Dismiss', () => store.removeContact(person.id))],
      ),
      ContactStatus.blocked => (
        'Blocked',
        [('Unblock', () => store.removeContact(person.id))],
      ),
      _ => ('In range', [('Ask to chat', () => nearby.request(person))]),
    };
    final lookalike = nearby.isNameTaken(person);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        spacing: 16,
        children: [
          PartnerAvatar(person, inRange: nearby.inRange(person.id)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 17),
                ),
                Text(
                  lookalike
                      ? '$text. Not the ${person.name} in your chats.'
                      : text,
                  style: TextStyle(
                    color: lookalike ? Colors.amber : Colors.white70,
                  ),
                ),
                if (status == ContactStatus.incoming)
                  Wrap(children: [for (final a in actions) _button(a)]),
              ],
            ),
          ),
          if (status != ContactStatus.incoming)
            for (final a in actions) _button(a),
        ],
      ),
    );
  }

  Widget _button((String, VoidCallback) action) =>
      TextButton(onPressed: action.$2, child: Text(action.$1));
}
