import 'package:flutter/material.dart';

import '../data/chat_store.dart';
import '../data/models.dart';
import '../nearby/nearby_service.dart';
import '../widgets/widgets.dart';

/// Lets two people confirm that nobody sits between their phones.
class SafetyCodePage extends StatefulWidget {
  const SafetyCodePage({super.key, required this.contactId});

  final String contactId;

  @override
  State<SafetyCodePage> createState() => _SafetyCodePageState();
}

class _SafetyCodePageState extends State<SafetyCodePage> {
  Future<String>? _code;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final contact = StoreScope.read(context).contact(widget.contactId);
    if (contact != null) {
      _code ??= NearbyScope.of(context).safetyCodeFor(contact);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final Contact? contact = store.contact(widget.contactId);
    if (contact == null) return const Scaffold();

    return Scaffold(
      appBar: AppBar(title: const Text('Safety code')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                spacing: 24,
                children: [
                  Text(
                    'Hold your phones side by side and open this page on both. '
                    'If the numbers match, you are talking to '
                    "${contact.name}'s phone and nobody can listen in.",
                    style: textWhite,
                  ),
                  FutureBuilder(
                    future: _code,
                    builder: (context, snapshot) => Text(
                      _inRows(snapshot.data ?? ''),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        height: 1.6,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('The numbers match'),
                    value: contact.verified,
                    onChanged: (value) =>
                        store.putContact(contact.copyWith(verified: value)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Three groups of digits to a row.
  static String _inRows(String code) {
    final groups = code.split(' ');
    return [
      for (var i = 0; i < groups.length; i += 3)
        groups.skip(i).take(3).join('  '),
    ].join('\n');
  }
}
