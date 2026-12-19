import 'dart:math';

import 'package:flutter/material.dart';

import 'models.dart';

/// A bot to chat with. Friends run on the device, so they always reply.
class Friend implements ChatPartner {
  const Friend({
    required this.id,
    required this.name,
    required this.tagline,
    required this.avatar,
    required this.color,
    required this.greeting,
    required this.reply,
  });

  @override
  final String id;
  @override
  final String name;
  final String tagline;
  @override
  final String avatar;
  @override
  final Color color;
  final String greeting;
  final String Function(String text, Random random) reply;
}

final List<Friend> friends = [
  Friend(
    id: 'magic8',
    name: 'Magic 8 Ball',
    tagline: 'Ask me a yes or no question',
    avatar: '🎱',
    color: const Color(0xff5b3fa8),
    greeting: 'I see all. Ask me a yes or no question.',
    reply: magic8Reply,
  ),
  Friend(
    id: 'rocky',
    name: 'Rocky',
    tagline: 'Rock, paper, scissors champion',
    avatar: '✊',
    color: const Color(0xffb4532a),
    greeting: 'Fancy a game? Send rock, paper or scissors.',
    reply: rockyReply,
  ),
  Friend(
    id: 'hannah',
    name: 'Hannah',
    tagline: 'Reads everything backwards',
    avatar: '🪞',
    color: const Color(0xff1f7a5c),
    greeting:
        'Send me a word or a phrase and I will check if it is a palindrome.',
    reply: hannahReply,
  ),
];

const magic8Answers = [
  'It is certain.',
  'Without a doubt.',
  'Yes, definitely.',
  'Most likely.',
  'Signs point to yes.',
  'Ask again later.',
  'Better not tell you now.',
  'Cannot predict now.',
  "Don't count on it.",
  'My sources say no.',
  'Very doubtful.',
];

String magic8Reply(String text, Random random) {
  if (!text.trim().endsWith('?')) {
    return 'The ball only answers questions. Try ending with a "?"';
  }
  return magic8Answers[random.nextInt(magic8Answers.length)];
}

const _hands = ['rock', 'paper', 'scissors'];
const _handEmoji = ['🪨', '📄', '✂️'];

String rockyReply(String text, Random random) {
  final words = text.toLowerCase().split(RegExp('[^a-z]+'));
  final theirs = _hands.indexWhere(words.contains);
  if (theirs < 0) return 'Less talk, more hands. Rock, paper or scissors?';

  final mine = random.nextInt(_hands.length);
  final hand = '${_handEmoji[mine]} ${_hands[mine]}';
  // Each hand beats the one before it, wrapping around.
  return switch ((theirs - mine) % 3) {
    0 => '$hand. A draw! Go again.',
    1 => '$hand. You win this one!',
    _ => '$hand. I win! Rematch?',
  };
}

String hannahReply(String text, Random random) {
  final letters = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '')
      .runes
      .toList();
  if (letters.length < 2) return 'I need at least two letters to work with.';

  final forwards = String.fromCharCodes(letters);
  final backwards = String.fromCharCodes(letters.reversed);
  return forwards == backwards
      ? 'Yes! "${text.trim()}" is a palindrome. Lovely.'
      : 'Not a palindrome. Backwards it reads "$backwards".';
}
