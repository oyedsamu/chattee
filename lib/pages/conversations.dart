import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/chat_store.dart';
import '../data/friends.dart';
import '../data/models.dart';
import '../nearby/nearby_service.dart';
import '../widgets/widgets.dart';
import 'safety_code.dart';

class Conversation extends StatefulWidget {
  const Conversation({super.key, required this.partner});

  final ChatPartner partner;

  @override
  State<Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<Conversation> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  late final ChatStore _store = StoreScope.read(context);
  late final NearbyService _nearby = NearbyScope.read(context);

  String get _id => widget.partner.id;

  /// The latest details, as a contact's name or verification can change.
  ChatPartner get _partner => _store.contact(_id) ?? widget.partner;

  @override
  void initState() {
    super.initState();
    // Marking as read notifies listeners, which is not allowed mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _store.openChat(_id);
    });
  }

  @override
  void dispose() {
    _store.closeChat(_id);
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    if (_partner case final Contact contact) {
      _nearby.send(contact, _input.text);
    } else {
      _store.send(_id, _input.text);
    }
    _input.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final inRange = NearbyScope.of(context).inRange(_id);
    final messages = store.messages(_id);
    final partner = _partner;
    final subtitle = switch (partner) {
      _ when store.isTyping(_id) => 'typing…',
      Friend(:final tagline) => tagline,
      _ when inRange => 'In range',
      _ => 'Out of range. Messages will wait.',
    };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          spacing: 12,
          children: [
            PartnerAvatar(partner, radius: 18, inRange: inRange),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          partner.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                      if (partner case Contact(verified: true))
                        const Icon(
                          Icons.verified_user,
                          size: 16,
                          semanticLabel: 'Verified',
                        ),
                    ],
                  ),
                  Text(
                    subtitle,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (partner is Contact)
            _contactMenu(partner, canClear: messages.isNotEmpty)
          else
            IconButton(
              tooltip: 'Clear chat',
              icon: const Icon(Icons.delete_outline),
              onPressed: messages.isEmpty ? null : _confirmClear,
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Expanded(
                  child: messages.isEmpty
                      ? _emptyChat(partner)
                      : ListView.builder(
                          // Reversed, so the newest message stays in view.
                          reverse: true,
                          padding: const EdgeInsets.all(16),
                          itemCount: messages.length,
                          itemBuilder: (context, i) {
                            final index = messages.length - 1 - i;
                            final message = messages[index];
                            final newDay =
                                index == 0 ||
                                !isSameDay(messages[index - 1].at, message.at);
                            return Column(
                              children: [
                                if (newDay) _DayDivider(message.at),
                                _Bubble(message),
                              ],
                            );
                          },
                        ),
                ),
                _composer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyChat(ChatPartner partner) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          partner is Contact
              ? 'Messages go straight from your phone to theirs, encrypted. '
                    'To be sure this is really ${partner.name}, compare safety '
                    'codes in person.'
              : 'Say hello to ${partner.name}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
      ),
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
      child: Row(
        spacing: 4,
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              focusNode: _focus,
              style: textWhite,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              inputFormatters: [
                LengthLimitingTextInputFormatter(NearbyService.maxText),
              ],
              // Replaces the default, which would close the keyboard.
              onEditingComplete: _send,
              decoration: InputDecoration(
                hintText: 'Message',
                filled: true,
                fillColor: surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Send',
            icon: const Icon(Icons.send, color: Colors.lightBlueAccent),
            onPressed: _send,
          ),
        ],
      ),
    );
  }

  Widget _contactMenu(Contact contact, {required bool canClear}) {
    return PopupMenuButton<VoidCallback>(
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SafetyCodePage(contactId: _id),
            ),
          ),
          child: const Text('Safety code'),
        ),
        PopupMenuItem(
          enabled: canClear,
          value: _confirmClear,
          child: const Text('Clear chat'),
        ),
        PopupMenuItem(
          value: () => _confirmLeave(
            'Remove ${contact.name}?',
            'Your messages are deleted from this phone. To chat again, you '
                'will need to ask.',
            'Remove',
            () => _store.removeContact(_id),
          ),
          child: const Text('Remove contact'),
        ),
        PopupMenuItem(
          value: () => _confirmLeave(
            'Block ${contact.name}?',
            'You will not see their messages or requests. You can unblock '
                'them under Nearby.',
            'Block',
            () => _nearby.block(contact),
          ),
          child: const Text('Block'),
        ),
      ],
    );
  }

  Future<void> _confirmLeave(
    String title,
    String body,
    String action,
    VoidCallback onConfirm,
  ) async {
    if (!await _confirm(title, body, action) || !mounted) return;
    Navigator.pop(context);
    onConfirm();
  }

  Future<void> _confirmClear() async {
    final confirmed = await _confirm(
      'Clear this chat?',
      'Every message with ${_partner.name} will be deleted from this phone.',
      'Clear chat',
    );
    if (confirmed) _store.clearChat(_id);
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

class _DayDivider extends StatelessWidget {
  const _DayDivider(this.day);

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        dayLabel(context, day),
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.message);

  final Message message;

  @override
  Widget build(BuildContext context) {
    final mine = message.mine;
    const round = Radius.circular(18);
    const tail = Radius.circular(4);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 7),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 720) * 0.78,
        ),
        decoration: BoxDecoration(
          color: mine ? brandBlue : surface,
          borderRadius: BorderRadius.only(
            topLeft: round,
            topRight: round,
            bottomLeft: mine ? round : tail,
            bottomRight: mine ? tail : round,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 2,
          children: [
            Text(message.text, style: textWhite),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text(
                  clockTime(context, message.at),
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
                // Only messages that travel between phones have an id.
                if (mine && message.id != null)
                  Icon(
                    message.delivered ? Icons.done : Icons.schedule,
                    size: 13,
                    color: Colors.white70,
                    semanticLabel: message.delivered
                        ? 'Delivered'
                        : 'Waiting to send',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
