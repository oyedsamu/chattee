import 'package:flutter/material.dart';

import '../data/chat_store.dart';
import '../data/friends.dart';
import '../data/models.dart';
import '../nearby/nearby_service.dart';
import '../widgets/widgets.dart';
import 'conversations.dart';
import 'nearby_section.dart';

class ChatList extends StatelessWidget {
  const ChatList({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Scaffold(
      appBar: appBarMain(
        actions: [
          IconButton(
            tooltip: 'Sign out ${store.me?.name ?? ''}',
            icon: const Icon(Icons.logout),
            onPressed: store.signOut,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                if (NearbyScope.of(context).supported) const NearbySection(),
                for (final partner in store.chatsByRecent)
                  _ChatTile(partner: partner, store: store),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({required this.partner, required this.store});

  final ChatPartner partner;
  final ChatStore store;

  @override
  Widget build(BuildContext context) {
    final last = store.messages(partner.id).lastOrNull;
    final unread = store.unread(partner.id);
    final typing = store.isTyping(partner.id);
    final inRange = NearbyScope.of(context).inRange(partner.id);
    final preview = typing
        ? 'typing…'
        : last == null
        ? switch (partner) {
            Friend(:final tagline) => tagline,
            _ => 'Say hello',
          }
        : '${last.mine ? 'You: ' : ''}${last.text}';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: PartnerAvatar(partner, inRange: inRange),
      title: Text(
        partner.name,
        style: TextStyle(
          color: Colors.white,
          fontSize: 17,
          fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(
        preview,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: typing ? Colors.lightBlueAccent : Colors.white70,
        ),
      ),
      trailing: last == null
          ? null
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 6,
              children: [
                Text(
                  isSameDay(last.at, DateTime.now())
                      ? clockTime(context, last.at)
                      : dayLabel(context, last.at),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                if (unread > 0)
                  Badge(
                    label: Text('$unread', semanticsLabel: '$unread unread'),
                    backgroundColor: accentBlue,
                    textColor: Colors.white,
                  ),
              ],
            ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => Conversation(partner: partner)),
      ),
    );
  }
}
