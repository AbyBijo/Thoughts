// Experimental layer for Thoughts Chat. Everything here lives in
// a SIDECAR file (experimental.json) keyed by note id, never in
// notes.json or the backup format -- so a backup exported here
// imports into main Thoughts cleanly, and vice versa. Pure Dart,
// unit-tested in test/experimental_test.dart.
import 'dart:convert';

import 'core.dart';

class Poll {
  Poll({
    required this.question,
    required this.options,
    Map<int, int>? votes,
    this.myVote = -1,
  }) : votes = votes ?? <int, int>{};

  String question;
  List<String> options;
  Map<int, int> votes; // option index -> count (includes my vote)
  int myVote; // -1 = not voted

  int get total => votes.values.fold(0, (a, b) => a + b);

  void vote(int index) {
    if (index < 0 || index >= options.length) return;
    if (myVote == index) {
      votes[index] = (votes[index] ?? 1) - 1;
      if (votes[index]! <= 0) votes.remove(index);
      myVote = -1;
      return;
    }
    if (myVote >= 0) {
      votes[myVote] = (votes[myVote] ?? 1) - 1;
      if (votes[myVote]! <= 0) votes.remove(myVote);
    }
    votes[index] = (votes[index] ?? 0) + 1;
    myVote = index;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'q': question,
        'o': options,
        'v': votes.map((k, v) => MapEntry('$k', v)),
        'm': myVote,
      };

  static Poll? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final q = raw['q'];
    final o = raw['o'];
    if (q is! String || o is! List) return null;
    final votes = <int, int>{};
    final v = raw['v'];
    if (v is Map) {
      v.forEach((k, val) {
        final ki = int.tryParse('$k');
        if (ki != null && val is num) votes[ki] = val.toInt();
      });
    }
    return Poll(
      question: q,
      options: o.map((e) => '$e').toList(),
      votes: votes,
      myVote: raw['m'] is num ? (raw['m'] as num).toInt() : -1,
    );
  }
}

/// All experimental state. Defaults are sensible and on; every
/// feature can be switched off in Settings > Experimental.
class ExpData {
  ExpData();

  final Map<String, String> reactions = <String, String>{};
  final Map<String, String> quotes = <String, String>{};
  final Set<String> archived = <String>{};
  final Map<String, int> disappearing = <String, int>{}; // id -> expiry ms
  final Set<String> viewOnce = <String>{};
  final Map<String, int> scheduled = <String, int>{}; // id -> due ms
  final Map<String, Poll> polls = <String, Poll>{};

  String about = 'Hey there! I am using Thoughts Chat.';
  int wallpaperStyle = 0; // 0 doodle, 1 dots, 2 rings, 3 grid, 4 none
  int wallpaperTheme = 0; // see Palette.themed
  int bubbleTheme = 0;
  int ticksMode = 0; // 0 blue, 1 grey, 2 hidden
  bool reactionsOn = true;
  bool typingOn = true;
  bool devUnlocked = false;

  bool isHidden(String id, int nowMs) =>
      archived.contains(id) ||
      (scheduled[id] != null && scheduled[id]! > nowMs);

  List<String> expiredIds(int nowMs) => disappearing.entries
      .where((e) => e.value <= nowMs)
      .map((e) => e.key)
      .toList();

  Map<String, Object?> toJson() => <String, Object?>{
        'v': 1,
        'reactions': reactions,
        'quotes': quotes,
        'archived': archived.toList(),
        'disappearing': disappearing,
        'viewOnce': viewOnce.toList(),
        'scheduled': scheduled,
        'polls': polls.map((k, v) => MapEntry(k, v.toJson())),
        'about': about,
        'wallpaperStyle': wallpaperStyle,
        'wallpaperTheme': wallpaperTheme,
        'bubbleTheme': bubbleTheme,
        'ticksMode': ticksMode,
        'reactionsOn': reactionsOn,
        'typingOn': typingOn,
        'devUnlocked': devUnlocked,
      };

  String encode() => jsonEncode(toJson());

  static ExpData decode(String text) {
    final d = ExpData();
    try {
      final raw = jsonDecode(text);
      if (raw is! Map) return d;
      void strMap(String key, Map<String, String> into) {
        final v = raw[key];
        if (v is Map) {
          v.forEach((k, val) => into['$k'] = '$val');
        }
      }

      void intMap(String key, Map<String, int> into) {
        final v = raw[key];
        if (v is Map) {
          v.forEach((k, val) {
            if (val is num) into['$k'] = val.toInt();
          });
        }
      }

      void strSet(String key, Set<String> into) {
        final v = raw[key];
        if (v is List) into.addAll(v.map((e) => '$e'));
      }

      strMap('reactions', d.reactions);
      strMap('quotes', d.quotes);
      intMap('disappearing', d.disappearing);
      intMap('scheduled', d.scheduled);
      strSet('archived', d.archived);
      strSet('viewOnce', d.viewOnce);
      final polls = raw['polls'];
      if (polls is Map) {
        polls.forEach((k, v) {
          final poll = Poll.fromJson(v);
          if (poll != null) d.polls['$k'] = poll;
        });
      }
      if (raw['about'] is String) d.about = raw['about'] as String;
      int intOf(String key, int fallback) =>
          raw[key] is num ? (raw[key] as num).toInt() : fallback;
      d.wallpaperStyle = intOf('wallpaperStyle', 0).clamp(0, 4);
      d.wallpaperTheme = intOf('wallpaperTheme', 0).clamp(0, 4);
      d.bubbleTheme = intOf('bubbleTheme', 0).clamp(0, 4);
      d.ticksMode = intOf('ticksMode', 0).clamp(0, 2);
      d.reactionsOn = raw['reactionsOn'] != false;
      d.typingOn = raw['typingOn'] != false;
      d.devUnlocked = raw['devUnlocked'] == true;
    } catch (_) {
      // A corrupt sidecar must never take the notebook down with
      // it: experimental extras simply reset.
      return ExpData();
    }
    return d;
  }

  void reset() {
    reactions.clear();
    quotes.clear();
    archived.clear();
    disappearing.clear();
    viewOnce.clear();
    scheduled.clear();
    polls.clear();
  }
}

// ------------------------------------------------ WhatsApp chat IO

class ChatImportEntry {
  ChatImportEntry(this.t, this.sender, this.body);
  final int t;
  final String sender;
  final String body;
}

class ChatImportResult {
  ChatImportResult(this.entries, this.skipped);
  final List<ChatImportEntry> entries;
  final int skipped; // system/media lines
}

final RegExp _waDash = RegExp(
    r'^(\d{1,2})/(\d{1,2})/(\d{2,4}),\s*(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([AaPp][Mm])?\s*-\s*(.*)$');
final RegExp _waBracket = RegExp(
    r'^\[(\d{1,2})/(\d{1,2})/(\d{2,4}),\s*(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([AaPp][Mm])?\]\s*(.*)$');

const List<String> _waSystemHints = <String>[
  'end-to-end encrypted',
  'created group',
  'created the group',
  'added you',
  'left the group',
  'changed the subject',
  'changed this group',
  'security code changed',
  'messages and calls are',
  'you were added',
  'joined using',
  'deleted this message',
  'this message was deleted',
];

/// Parses a WhatsApp chat export (.txt). Handles the Android
/// "dd/mm/yyyy, hh:mm - Name: message" form and the iOS
/// "[dd/mm/yyyy, hh:mm:ss] Name: message" form, 12/24-hour,
/// multi-line messages, and skips system/media lines. Date order:
/// unambiguous values decide; ambiguous dates read as dd/mm
/// (the owner's locale), documented in the import preview.
ChatImportResult parseWhatsAppChat(String text) {
  final entries = <ChatImportEntry>[];
  var skipped = 0;
  ChatImportEntry? current;

  void flush() {
    if (current != null && current!.body.trim().isNotEmpty) {
      entries.add(ChatImportEntry(
          current!.t, current!.sender, current!.body.trimRight()));
    }
    current = null;
  }

  for (final rawLine in text.split('\n')) {
    final line = rawLine.replaceAll('\r', '');
    final m = _waDash.firstMatch(line) ?? _waBracket.firstMatch(line);
    if (m == null) {
      // Continuation of a multi-line message.
      if (current != null) {
        current = ChatImportEntry(
            current!.t, current!.sender, '${current!.body}\n$line');
      }
      continue;
    }
    flush();
    var a = int.parse(m.group(1)!);
    var b = int.parse(m.group(2)!);
    var year = int.parse(m.group(3)!);
    if (year < 100) year += 2000;
    var hour = int.parse(m.group(4)!);
    final minute = int.parse(m.group(5)!);
    final second = m.group(6) == null ? 0 : int.parse(m.group(6)!);
    final ampm = m.group(7)?.toLowerCase();
    if (ampm == 'pm' && hour < 12) hour += 12;
    if (ampm == 'am' && hour == 12) hour = 0;
    // a/b are day/month unless only mm/dd is possible.
    int day, month;
    if (a > 12 && b <= 12) {
      day = a;
      month = b;
    } else if (b > 12 && a <= 12) {
      month = a;
      day = b;
    } else {
      day = a;
      month = b;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) {
      skipped++;
      continue;
    }
    final rest = m.group(8)!.trim();
    final colon = rest.indexOf(': ');
    final lower = rest.toLowerCase();
    if (colon <= 0 ||
        _waSystemHints.any((h) => lower.contains(h))) {
      skipped++;
      continue;
    }
    final sender = rest.substring(0, colon).trim();
    var body = rest.substring(colon + 2);
    if (body.trim() == '<Media omitted>' ||
        body.trim() == 'image omitted' ||
        body.trim() == 'video omitted' ||
        body.trim() == 'audio omitted' ||
        body.trim() == 'sticker omitted' ||
        body.trim() == 'GIF omitted' ||
        body.trim() == 'document omitted') {
      skipped++;
      continue;
    }
    // WhatsApp marks edited messages; keep the words, drop marker.
    body = body.replaceAll(RegExp(r'\s*<This message was edited>$'), '');
    final t = DateTime(year, month, day, hour, minute, second)
        .millisecondsSinceEpoch;
    current = ChatImportEntry(t, sender, body);
  }
  flush();
  entries.sort((x, y) => x.t.compareTo(y.t));
  return ChatImportResult(entries, skipped);
}

/// Exports notes in WhatsApp chat-export text format, so the file
/// reads like a chat and re-imports through [parseWhatsAppChat].
String exportWhatsAppChat(List<Note> notes, String name) {
  final sorted = List<Note>.from(notes)
    ..sort((x, y) => x.t.compareTo(y.t));
  final who = name.trim().isEmpty ? 'Me' : name.trim();
  final buf = StringBuffer();
  String two(int v) => v.toString().padLeft(2, '0');
  for (final n in sorted) {
    final d = DateTime.fromMillisecondsSinceEpoch(n.t);
    final stamp =
        '${two(d.day)}/${two(d.month)}/${d.year}, ${two(d.hour)}:${two(d.minute)}';
    final body = n.h.isEmpty ? n.b : '${n.h}\n${n.b}';
    buf.writeln('$stamp - $who: $body');
  }
  return buf.toString();
}

// --------------------------------------------------- text extras

final RegExp _checklistRe = RegExp(r'^(\s*)- \[([ xX])\]\s?(.*)$',
    multiLine: true);

bool hasChecklist(String text) => _checklistRe.hasMatch(text);
bool hasSpoiler(String text) => text.contains('||');
bool hasCodeBlock(String text) => text.contains('```');

/// Toggles the [index]-th checklist line in [text] (0-based, in
/// document order). Returns the new text; out-of-range is a no-op.
String toggleChecklist(String text, int index) {
  var seen = -1;
  return text.replaceAllMapped(_checklistRe, (m) {
    seen++;
    if (seen != index) return m.group(0)!;
    final done = m.group(2)!.toLowerCase() == 'x';
    return '${m.group(1)}- [${done ? ' ' : 'x'}] ${m.group(3)}';
  });
}

/// True when the whole thought is one emoji (plus optional
/// variation selector / skin tone), for the big-emoji render.
bool isSingleEmoji(String text) {
  final t = text.trim();
  if (t.isEmpty || t.length > 8) return false;
  final runes = t.runes
      .where((r) => r != 0xFE0F && !(r >= 0x1F3FB && r <= 0x1F3FF))
      .toList();
  if (runes.length != 1) return false;
  final r = runes.single;
  return (r >= 0x1F300 && r <= 0x1FAFF) ||
      (r >= 0x2600 && r <= 0x27BF) ||
      r == 0x2764 ||
      r == 0x2B50;
}

const List<String> kReactionChoices = <String>[
  '❤️', '😂', '😮', '😢', '🙏', '🔥',
];

const List<String> kEmojiRow = <String>[
  '😀', '😂', '❤️', '🙏', '🔥', '😮', '😢', '👍', '🎉', '🤔',
  '😴', '☕', '📚', '✝️', '🌙', '⭐',
];

/// Reading time in seconds at ~200 wpm, minimum 1.
int readingSeconds(String text) {
  final words = countWords(text);
  final s = (words / 200 * 60).ceil();
  return s < 1 ? 1 : s;
}

int countLinks(List<Note> notes) {
  final re = RegExp(r'https?://[^\s)]+');
  var n = 0;
  for (final note in notes) {
    n += re.allMatches(note.b).length;
  }
  return n;
}
