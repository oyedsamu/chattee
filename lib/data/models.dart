import 'package:flutter/material.dart';

/// Anyone who can have a row in the chat list.
abstract interface class ChatPartner {
  String get id;
  String get name;
  String get avatar;
  Color get color;
}

enum ContactStatus {
  /// In range, with nothing said yet. Never saved.
  stranger,

  /// We asked them.
  requested,

  /// They asked us.
  incoming,
  accepted,

  /// They turned us down.
  declined,
  blocked,
}

/// A real person, met over Bluetooth. Their [id] is their public key, so
/// someone else using the same name is always a different contact.
class Contact implements ChatPartner {
  Contact({
    required this.id,
    required this.name,
    this.status = ContactStatus.stranger,
    this.verified = false,
    DateTime? since,
  }) : since = since ?? DateTime.now();

  @override
  final String id;
  @override
  final String name;
  final ContactStatus status;

  /// Whether the safety code was compared in person.
  final bool verified;
  final DateTime since;

  static const _colors = [
    Color(0xff8a3b66),
    Color(0xff2f6f8f),
    Color(0xff6b5b1e),
    Color(0xff4d6b2f),
    Color(0xff6a4a8c),
  ];

  @override
  String get avatar => String.fromCharCode(name.runes.first).toUpperCase();
  @override
  Color get color =>
      _colors[id.codeUnits.fold(0, (a, b) => a + b) % _colors.length];

  Contact copyWith({String? name, ContactStatus? status, bool? verified}) =>
      Contact(
        id: id,
        name: name ?? this.name,
        status: status ?? this.status,
        verified: verified ?? this.verified,
        since: since,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'status': status.name,
    'verified': verified,
    'since': since.millisecondsSinceEpoch,
  };

  factory Contact.fromJson(Map<String, dynamic> json) => Contact(
    id: json['id'] as String,
    name: json['name'] as String,
    status: ContactStatus.values.byName(json['status'] as String),
    verified: json['verified'] as bool,
    since: DateTime.fromMillisecondsSinceEpoch(json['since'] as int),
  );
}

class Message {
  const Message({
    this.id,
    required this.text,
    required this.mine,
    required this.at,
    this.delivered = true,
  });

  /// Set only for messages that travel between phones.
  final String? id;
  final String text;
  final bool mine;
  final DateTime at;
  final bool delivered;

  Message asDelivered() => Message(id: id, text: text, mine: mine, at: at);

  Map<String, dynamic> toJson() => {
    'id': ?id,
    'text': text,
    'mine': mine,
    'at': at.millisecondsSinceEpoch,
    if (!delivered) 'waiting': true,
  };

  factory Message.fromJson(Map<String, dynamic> json) => Message(
    id: json['id'] as String?,
    text: json['text'] as String,
    mine: json['mine'] as bool,
    at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
    delivered: json['waiting'] != true,
  );
}

class Account {
  const Account({
    required this.name,
    required this.email,
    required this.salt,
    required this.hash,
  });

  final String name;
  final String email;
  final String salt;
  final String hash;

  Map<String, dynamic> toJson() => {
    'name': name,
    'email': email,
    'salt': salt,
    'hash': hash,
  };

  factory Account.fromJson(Map<String, dynamic> json) => Account(
    name: json['name'] as String,
    email: json['email'] as String,
    salt: json['salt'] as String,
    hash: json['hash'] as String,
  );
}
