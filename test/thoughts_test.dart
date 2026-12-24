import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:thoughts/core.dart';
import 'package:thoughts/crypto.dart';

String hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('store', () {
    test('add, trash, undo restores exact thought', () {
      final store = ThoughtStore();
      final n = store.add('Heading', 'Body text', now: 1000);
      expect(store.notes.length, 1);
      expect(store.trashNote(n, now: 2000), isTrue);
      expect(store.notes, isEmpty);
      expect(store.trash.single.d, 2000);
      expect(store.undoTrash(n), isTrue);
      expect(store.notes.single.id, n.id);
      expect(store.notes.single.d, 0);
      expect(store.trash, isEmpty);
    });

    test('trash all and undo all', () {
      final store = ThoughtStore();
      store.add('', 'one', now: 1);
      store.add('', 'two', now: 2);
      final moved = store.trashAll(now: 5000);
      expect(moved.length, 2);
      expect(store.notes, isEmpty);
      expect(store.trash.length, 2);
      store.undoTrashAll(moved);
      expect(store.notes.length, 2);
      expect(store.trash, isEmpty);
    });

    test('restore returns thought, empty trash clears', () {
      final store = ThoughtStore();
      final a = store.add('', 'a', now: 1);
      final b = store.add('', 'b', now: 2);
      store.trashNote(a, now: 10);
      store.trashNote(b, now: 20);
      expect(store.trash.first.id, b.id); // newest deletion first
      expect(store.restore(a.id)?.id, a.id);
      expect(store.notes.single.id, a.id);
      expect(store.emptyTrash(), 1);
      expect(store.trash, isEmpty);
    });

    test('pinned sorts first, then chronological', () {
      final store = ThoughtStore();
      store.add('', 'old', now: 1);
      final pinned = store.add('', 'pinned newer', now: 3);
      store.add('', 'middle', now: 2);
      pinned.pinned = true;
      store.sortNotes();
      expect(store.notes.map((n) => n.b).toList(),
          ['pinned newer', 'old', 'middle']);
    });
  });

  group('backup format', () {
    test('v2 round trip including trash, favorite, pinned', () {
      final store = ThoughtStore();
      final a = store.add('Head', 'Body #idea', now: 100);
      a.favorite = true;
      a.pinned = true;
      a.e = 150;
      final b = store.add('', 'deleted one', now: 200);
      store.trashNote(b, now: 300);
      final json = store.toJson('Aby');
      final decoded = jsonDecode(json) as Map;
      expect(decoded['app'], 'thoughts');
      expect(decoded['version'], 2);

      final restored = ThoughtStore();
      expect(restored.importJson(json), 2);
      expect(restored.notes.single.h, 'Head');
      expect(restored.notes.single.favorite, isTrue);
      expect(restored.notes.single.pinned, isTrue);
      expect(restored.notes.single.e, 150);
      expect(restored.trash.single.b, 'deleted one');
      expect(restored.trash.single.d, 300);
      // Re-import merges by ID: nothing duplicated.
      expect(restored.importJson(json), 0);
      expect(restored.notes.length, 1);
    });

    test('v1 backup (no trash array) still imports', () {
      const v1 = '{"app":"thoughts","version":1,"exported":1,'
          '"notes":[{"id":"abc","t":1000,"h":"Old","b":"From 1.2"}]}';
      final store = ThoughtStore();
      expect(store.importJson(v1), 1);
      expect(store.notes.single.h, 'Old');
      expect(store.trash, isEmpty);
    });

    test('thought in trash is not resurrected by import', () {
      final store = ThoughtStore();
      final n = store.add('', 'gone', now: 1);
      final backupWhileActive = store.toJson('x');
      store.trashNote(n, now: 2);
      expect(store.importJson(backupWhileActive), 0);
      expect(store.notes, isEmpty);
      expect(store.trash.length, 1);
    });

    test('invalid backups rejected', () {
      final store = ThoughtStore();
      expect(store.importJson('not json'), -1);
      expect(store.importJson('{"app":"other","notes":[]}'), -1);
      expect(store.importJson('{"app":"thoughts"}'), -1);
    });

    test('text export contains active only', () {
      final store = ThoughtStore();
      store.add('Keep', 'active body', now: 1700000000000);
      final gone = store.add('', 'deleted body', now: 1700000001000);
      store.trashNote(gone);
      final text = store.toText('Aby');
      expect(text, contains('Thoughts by Aby'));
      expect(text, contains('active body'));
      expect(text, isNot(contains('deleted body')));
    });
  });

  group('tags and words', () {
    test('extracts tags, ignores headings and lone hashes', () {
      expect(extractTags('A #Idea and #work_log, again #idea'),
          ['idea', 'work_log']);
      expect(extractTags('# Heading\nbody #'), isEmpty);
      expect(extractTags('email a#b.com'), isEmpty);
    });

    test('word count', () {
      expect(countWords(''), 0);
      expect(countWords('  one  two\nthree '), 3);
    });

    test('allTags across notes sorted', () {
      final store = ThoughtStore();
      store.add('', '#beta #alpha', now: 1);
      store.add('', '#alpha again', now: 2);
      expect(store.allTags, ['alpha', 'beta']);
    });
  });

  group('draft', () {
    test('serialize round trip with editing id', () {
      final draft = Draft(heading: 'H', body: 'B', editingId: 'xyz');
      final restored =
          Draft.fromJson(jsonDecode(jsonEncode(draft.toJson())) as Map);
      expect(restored.heading, 'H');
      expect(restored.body, 'B');
      expect(restored.editingId, 'xyz');
      expect(Draft().isEmpty, isTrue);
    });
  });

  group('formatting', () {
    test('greeting by hour', () {
      expect(Fmt.greeting('Aby', hour: 3), 'Still up, Aby');
      expect(Fmt.greeting('Aby', hour: 9), 'Good morning, Aby');
      expect(Fmt.greeting('', hour: 15), 'Good afternoon');
      expect(Fmt.greeting('Aby', hour: 20), 'Good evening, Aby');
    });

    test('clock 12-hour', () {
      final t = DateTime(2026, 12, 23, 21, 41).millisecondsSinceEpoch;
      expect(Fmt.clock(t), '9:41 PM');
      final midnight = DateTime(2026, 12, 23).millisecondsSinceEpoch;
      expect(Fmt.clock(midnight), '12:00 AM');
    });

    test('estimate lines for collapse rule', () {
      expect(estimateLines('short'), 1);
      expect(estimateLines(List.filled(13, 'line').join('\n')), 13);
    });
  });

  group('resurface', () {
    test('on this day preferred', () {
      final store = ThoughtStore();
      final now = DateTime(2026, 12, 23, 12).millisecondsSinceEpoch;
      store.add('', 'last year today',
          now: DateTime(2025, 12, 23, 9).millisecondsSinceEpoch);
      store.add('', 'older', now: DateTime(2024, 1, 1).millisecondsSinceEpoch);
      store.add('', 'today', now: now);
      final r = store.resurface(nowMillis: now);
      expect(r?.b, 'last year today');
      expect(store.isOnThisDay(r!, nowMillis: now), isTrue);
    });

    test('no resurface with little history', () {
      final store = ThoughtStore();
      store.add('', 'only', now: 1);
      expect(store.resurface(), isNull);
    });
  });

  group('crypto', () {
    test('SHA-256 FIPS vector', () {
      expect(hex(sha256(utf8.encode('abc'))),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });

    test('PBKDF2-HMAC-SHA256 RFC vector', () {
      expect(hex(pbkdf2Sha256('password', utf8.encode('salt'), 1, 32)),
          '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
    });

    test('AES-256 FIPS-197 vector', () {
      final key = List<int>.generate(32, (i) => i);
      final pt = <int>[
        0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
        0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
      ];
      expect(hex(Aes256(key).encryptBlock(pt)),
          '8ea2b7ca516745bfeafc49904b496089');
    });

    test('AES-256-GCM NIST vector', () {
      final result = aesGcmEncrypt(
          List<int>.filled(32, 0), List<int>.filled(12, 0),
          List<int>.filled(16, 0));
      expect(hex(result.ciphertext), 'cea7403d4d606b6e074ec5d3baf39d18');
      expect(hex(result.tag), 'd0d1c8a799996bf0265b98b5d48ab919');
    });

    test('encrypted backup round trip', () {
      const plain = '{"app":"thoughts","version":2,"notes":[]}';
      final encrypted = encryptBackup(plain, 'correct horse');
      expect(isEncryptedBackup(encrypted), isTrue);
      expect(encrypted, isNot(contains('thoughts","version')));
      expect(decryptBackup(encrypted, 'correct horse'), plain);
    });

    test('wrong passphrase and tampering rejected', () {
      final encrypted = encryptBackup('secret backup', 'right');
      expect(decryptBackup(encrypted, 'wrong'), isNull);
      final decoded = jsonDecode(encrypted) as Map<String, dynamic>;
      final ct = base64Decode(decoded['ciphertext'] as String);
      ct[0] ^= 0xff;
      decoded['ciphertext'] = base64Encode(ct);
      expect(decryptBackup(jsonEncode(decoded), 'right'), isNull);
    });

    test('PIN hash verifies, wrong PIN fails, no plain PIN stored', () {
      final record = hashPin('4821');
      expect(record.hashB64, isNot(contains('4821')));
      expect(verifyPin('4821', record.saltB64, record.hashB64), isTrue);
      expect(verifyPin('4822', record.saltB64, record.hashB64), isFalse);
    });
  });

  group('settings', () {
    test('round trip, defaults sane', () {
      final s = Settings(name: 'Aby', theme: 2, lockEnabled: true);
      final restored =
          Settings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map);
      expect(restored.name, 'Aby');
      expect(restored.theme, 2);
      expect(restored.lockEnabled, isTrue);
      expect(Settings().markdown, isTrue);
      expect(Settings().lockEnabled, isFalse);
      expect(Settings().size, 15);
    });

    test('text size default 15, old 17 migrates once only', () {
      // Settings saved before the migration flag existed, carrying
      // the old 17 default, move to 15 on load.
      final migrated = Settings.fromJson(<String, Object?>{'size': 17});
      expect(migrated.size, 15);
      expect(migrated.sizeMigrated15, isTrue);
      // Missing size falls back to the new default.
      expect(Settings.fromJson(<String, Object?>{}).size, 15);
      // A deliberate later choice of 17 (flag already persisted)
      // is never overridden.
      final deliberate = Settings.fromJson(
          <String, Object?>{'size': 17, 'sizeMigrated15': true});
      expect(deliberate.size, 17);
      // Other stored sizes are untouched either way.
      expect(Settings.fromJson(<String, Object?>{'size': 20}).size, 20);
      // Round trip preserves size and flag.
      final restored = Settings.fromJson(
          jsonDecode(jsonEncode(migrated.toJson())) as Map);
      expect(restored.size, 15);
      expect(restored.sizeMigrated15, isTrue);
    });
  });
}
