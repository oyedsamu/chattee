import 'dart:math';

import 'package:chattee/data/friends.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final random = Random(1);

  test('Magic 8 Ball answers questions and nothing else', () {
    expect(magic8Answers, contains(magic8Reply('Will it rain? ', random)));
    expect(magic8Reply('Hello', random), contains('only answers questions'));
  });

  test('Rocky judges every combination correctly', () {
    const beats = {'rock': 'scissors', 'paper': 'rock', 'scissors': 'paper'};
    for (final mine in beats.keys) {
      final seen = <String>{};
      for (var i = 0; i < 100; i++) {
        final reply = rockyReply('$mine!', random);
        final his = beats.keys.firstWhere(reply.contains);
        seen.add(his);
        final expected = his == mine
            ? 'draw'
            : beats[mine] == his
            ? 'You win'
            : 'I win';
        expect(reply, contains(expected), reason: '$mine against $his');
      }
      expect(seen, hasLength(3));
    }
    expect(rockyReply('rocket', random), contains('Rock, paper or scissors?'));
  });

  test('Hannah ignores case, spaces and punctuation', () {
    expect(
      hannahReply('A man, a plan, a canal: Panama!', random),
      startsWith('Yes!'),
    );
    expect(hannahReply('Chattee', random), contains('"eettahc"'));
    expect(hannahReply('?', random), contains('at least two letters'));
  });
}
