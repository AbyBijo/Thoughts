import 'package:flutter_test/flutter_test.dart';
import 'package:thoughts_chat/core.dart';
import 'package:thoughts_chat/experimental.dart';

void main() {
  group('WhatsApp chat parser', () {
    test('Android dash format, multi-line, system lines skipped', () {
      const text = '''
30/12/2026, 16:50 - Messages and calls are end-to-end encrypted. Tap to learn more.
30/12/2026, 16:51 - Aby: First thought
second line of it
30/12/2026, 16:52 - John: Reply here
30/12/2026, 16:53 - Aby: <Media omitted>
30/12/2026, 17:01 - Aby created group "Ideas"
''';
      final r = parseWhatsAppChat(text);
      expect(r.entries.length, 2);
      expect(r.skipped, 3);
      expect(r.entries[0].sender, 'Aby');
      expect(r.entries[0].body, 'First thought\nsecond line of it');
      final d =
          DateTime.fromMillisecondsSinceEpoch(r.entries[0].t);
      expect(d.day, 30);
      expect(d.month, 12);
      expect(d.hour, 16);
      expect(d.minute, 51);
    });

    test('iOS bracket format with seconds and 12-hour clock', () {
      const text =
          '[12/30/26, 4:51:05 PM] Aby: Bracket hello\n'
          '[12/30/26, 11:59:00 PM] Aby: Late one\n';
      final r = parseWhatsAppChat(text);
      expect(r.entries.length, 2);
      final d =
          DateTime.fromMillisecondsSinceEpoch(r.entries[0].t);
      expect(d.month, 12);
      expect(d.day, 30);
      expect(d.year, 2026);
      expect(d.hour, 16);
      expect(d.second, 5);
    });

    test('ambiguous dates read as day/month', () {
      final r = parseWhatsAppChat('05/06/2026, 09:00 - Aby: hi\n');
      final d =
          DateTime.fromMillisecondsSinceEpoch(r.entries.single.t);
      expect(d.day, 5);
      expect(d.month, 6);
    });

    test('export round-trips through the parser', () {
      final notes = [
        Note(id: 'a', t: DateTime(2026, 12, 30, 16, 51).millisecondsSinceEpoch, h: 'Head', b: 'Body one'),
        Note(id: 'b', t: DateTime(2026, 12, 30, 17, 2).millisecondsSinceEpoch, b: 'Line 1\nLine 2'),
      ];
      final text = exportWhatsAppChat(notes, 'Aby');
      final r = parseWhatsAppChat(text);
      expect(r.entries.length, 2);
      expect(r.entries[0].body, 'Head\nBody one');
      expect(r.entries[1].body, 'Line 1\nLine 2');
      expect(r.entries[0].sender, 'Aby');
    });
  });

  group('experimental sidecar', () {
    test('encode/decode round-trip', () {
      final d = ExpData()
        ..reactions['n1'] = '🔥'
        ..quotes['n2'] = 'n1'
        ..archived.add('n3')
        ..disappearing['n4'] = 123456
        ..viewOnce.add('n5')
        ..scheduled['n6'] = 999999
        ..wallpaperStyle = 2
        ..ticksMode = 1;
      d.polls['n7'] = Poll(question: 'Q?', options: ['A', 'B'])
        ..vote(1);
      final back = ExpData.decode(d.encode());
      expect(back.reactions['n1'], '🔥');
      expect(back.quotes['n2'], 'n1');
      expect(back.archived, contains('n3'));
      expect(back.disappearing['n4'], 123456);
      expect(back.viewOnce, contains('n5'));
      expect(back.scheduled['n6'], 999999);
      expect(back.wallpaperStyle, 2);
      expect(back.ticksMode, 1);
      expect(back.polls['n7']!.myVote, 1);
      expect(back.polls['n7']!.total, 1);
    });

    test('corrupt sidecar resets instead of throwing', () {
      final d = ExpData.decode('not json {');
      expect(d.reactions, isEmpty);
      expect(d.reactionsOn, isTrue);
    });

    test('hidden and expired logic', () {
      final d = ExpData()
        ..archived.add('a')
        ..scheduled['s'] = 2000
        ..disappearing['x'] = 500
        ..disappearing['y'] = 5000;
      expect(d.isHidden('a', 1000), isTrue);
      expect(d.isHidden('s', 1000), isTrue);
      expect(d.isHidden('s', 3000), isFalse);
      expect(d.expiredIds(1000), ['x']);
    });
  });

  group('poll voting', () {
    test('vote, change, unvote', () {
      final poll = Poll(question: 'Q', options: ['A', 'B', 'C']);
      poll.vote(0);
      expect(poll.total, 1);
      poll.vote(2);
      expect(poll.total, 1);
      expect(poll.votes[2], 1);
      expect(poll.votes.containsKey(0), isFalse);
      poll.vote(2);
      expect(poll.total, 0);
      expect(poll.myVote, -1);
    });
  });

  group('text extras', () {
    test('checklist toggle by index', () {
      const text = 'Plan\n- [ ] one\n- [x] two\n- [ ] three';
      expect(toggleChecklist(text, 0), contains('- [x] one'));
      expect(toggleChecklist(text, 1), contains('- [ ] two'));
      expect(toggleChecklist(text, 9), text);
      expect(hasChecklist(text), isTrue);
    });

    test('single emoji detection', () {
      expect(isSingleEmoji('🔥'), isTrue);
      expect(isSingleEmoji('❤️'), isTrue);
      expect(isSingleEmoji('🔥🔥'), isFalse);
      expect(isSingleEmoji('fire'), isFalse);
      expect(isSingleEmoji(''), isFalse);
    });

    test('spoiler/code detection and reading time', () {
      expect(hasSpoiler('a ||secret|| b'), isTrue);
      expect(hasCodeBlock('```\ncode\n```'), isTrue);
      expect(readingSeconds('one two three'), 1);
      expect(readingSeconds(List.filled(400, 'word').join(' ')), 120);
    });
  });
}
