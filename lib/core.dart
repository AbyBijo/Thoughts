// Pure domain logic for Thoughts: notes, trash, backup formats,
// tags, formatting. No Flutter imports, so every rule here is
// unit-tested directly. Storage format is byte-compatible with
// Thoughts 1.5.1 (app:"thoughts", version 2, id/t/e/d/h/b/favorite)
// plus one optional extra field, "pinned", which older builds ignore.
import 'dart:convert';
import 'dart:math';

class Note {
  Note({
    required this.id,
    required this.t,
    this.e = 0,
    this.d = 0,
    this.h = '',
    this.b = '',
    this.favorite = false,
    this.pinned = false,
  });

  String id;
  int t; // created, epoch millis
  int e; // edited, 0 = never
  int d; // moved to Recently deleted, 0 = active
  String h; // heading
  String b; // body
  bool favorite;
  bool pinned;

  Note copy() => Note(
        id: id, t: t, e: e, d: d, h: h, b: b,
        favorite: favorite, pinned: pinned,
      );

  Map<String, Object?> toJson({required bool deleted}) {
    final o = <String, Object?>{'id': id, 't': t, 'h': h, 'b': b};
    if (favorite) o['favorite'] = true;
    if (pinned) o['pinned'] = true;
    if (e > 0) o['e'] = e;
    if (deleted) o['d'] = d;
    return o;
  }

  String get plainText => h.isEmpty ? b : '$h\n\n$b';
  int get wordCount => countWords(b);

  // Tag extraction runs a regex over the whole body; filtering and
  // the chip row ask for it on every rebuild, so cache it against
  // the exact heading+body it was computed from.
  String? _tagsSource;
  List<String> _tagsCache = const <String>[];

  List<String> get tags {
    final source = '$h $b';
    if (_tagsSource != source) {
      _tagsSource = source;
      _tagsCache = extractTags(source);
    }
    return _tagsCache;
  }
  bool get hasLink => RegExp(r'https?://').hasMatch(b);
}

int countWords(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).length;
}

final RegExp _tagRe = RegExp(r'(?:^|\s)#([A-Za-z][A-Za-z0-9_]{1,29})');

List<String> extractTags(String text) {
  final seen = <String>{};
  final out = <String>[];
  for (final m in _tagRe.allMatches(text)) {
    final tag = m.group(1)!.toLowerCase();
    if (seen.add(tag)) out.add(tag);
  }
  return out;
}

String newId() {
  final r = Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

class ThoughtStore {
  final List<Note> notes = <Note>[];
  final List<Note> trash = <Note>[]; // newest deletion first

  void sortNotes() {
    notes.sort((x, y) {
      if (x.pinned != y.pinned) return x.pinned ? -1 : 1;
      return x.t.compareTo(y.t);
    });
  }

  void sortTrash() {
    trash.sort((x, y) {
      if (x.d != y.d) return y.d.compareTo(x.d);
      return y.t.compareTo(x.t);
    });
  }

  Note add(String heading, String body, {int? now}) {
    final n = Note(
      id: newId(),
      t: now ?? DateTime.now().millisecondsSinceEpoch,
      h: heading,
      b: body,
    );
    notes.add(n);
    sortNotes();
    return n;
  }

  Note? find(String id) {
    for (final n in notes) {
      if (n.id == id) return n;
    }
    return null;
  }

  bool trashNote(Note n, {int? now}) {
    if (!notes.remove(n)) return false;
    n.d = now ?? DateTime.now().millisecondsSinceEpoch;
    trash.add(n);
    sortTrash();
    return true;
  }

  /// Undo of a delete: put the exact thought back as active.
  bool undoTrash(Note n) {
    if (!trash.remove(n)) return false;
    n.d = 0;
    notes.add(n);
    sortNotes();
    return true;
  }

  List<Note> trashAll({int? now}) {
    final moved = List<Note>.from(notes);
    final stamp = now ?? DateTime.now().millisecondsSinceEpoch;
    for (final n in moved) {
      n.d = stamp;
      trash.add(n);
    }
    notes.clear();
    sortTrash();
    return moved;
  }

  void undoTrashAll(List<Note> moved) {
    for (final n in moved) {
      if (trash.remove(n)) {
        n.d = 0;
        notes.add(n);
      }
    }
    sortNotes();
  }

  Note? restore(String id) {
    for (var i = 0; i < trash.length; i++) {
      if (trash[i].id == id) {
        final n = trash.removeAt(i);
        n.d = 0;
        notes.add(n);
        sortNotes();
        return n;
      }
    }
    return null;
  }

  int emptyTrash() {
    final k = trash.length;
    trash.clear();
    return k;
  }

  List<String> get allTags {
    final seen = <String>{};
    for (final n in notes) {
      seen.addAll(n.tags);
    }
    final out = seen.toList()..sort();
    return out;
  }

  // ------------------------------------------------------------ backups

  String toJson(String? name) {
    final root = <String, Object?>{
      'app': 'thoughts',
      'version': 2,
      'exported': DateTime.now().millisecondsSinceEpoch,
      if (name != null) 'name': name,
      'notes': notes.map((n) => n.toJson(deleted: false)).toList(),
      'trash': trash.map((n) => n.toJson(deleted: true)).toList(),
    };
    return name == null
        ? jsonEncode(root)
        : const JsonEncoder.withIndent('  ').convert(root);
  }

  int _merge(List<dynamic>? array, List<Note> into, Set<String> ids,
      {required bool deleted}) {
    if (array == null) return 0;
    var added = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final item in array) {
      if (item is! Map) continue;
      var id = (item['id'] as String?) ?? '';
      if (id.isEmpty) id = newId();
      if (ids.contains(id)) continue;
      final h = (item['h'] as String?) ?? '';
      final b = (item['b'] as String?) ?? '';
      if (h.isEmpty && b.isEmpty) continue;
      final n = Note(
        id: id,
        t: (item['t'] as num?)?.toInt() ?? now,
        e: (item['e'] as num?)?.toInt() ?? 0,
        h: h,
        b: b,
        favorite: item['favorite'] == true,
        pinned: item['pinned'] == true,
      );
      if (deleted) {
        n.d = (item['d'] as num?)?.toInt() ?? 0;
        if (n.d <= 0) n.d = now;
      }
      into.add(n);
      ids.add(id);
      added++;
    }
    return added;
  }

  /// Merges a backup (v1 or v2) by ID. Returns count added, -1 invalid.
  /// A thought already in Recently deleted is never resurrected.
  int importJson(String text) {
    try {
      final root = jsonDecode(text);
      if (root is! Map || root['app'] != 'thoughts') return -1;
      final notesArray = root['notes'] as List<dynamic>?;
      final trashArray = root['trash'] as List<dynamic>?;
      if (notesArray == null && trashArray == null) return -1;
      final ids = <String>{
        for (final n in notes) n.id,
        for (final n in trash) n.id,
      };
      var added = 0;
      added += _merge(notesArray, notes, ids, deleted: false);
      added += _merge(trashArray, trash, ids, deleted: true);
      sortNotes();
      sortTrash();
      return added;
    } catch (_) {
      return -1;
    }
  }

  String toText(String? name) {
    final sb = StringBuffer('Thoughts');
    if (name != null && name.isNotEmpty) sb.write(' by $name');
    sb.write('\nExported ${Fmt.longDay(DateTime.now().millisecondsSinceEpoch)}\n');
    var last = '';
    final chronological = List<Note>.from(notes)
      ..sort((x, y) => x.t.compareTo(y.t));
    for (final n in chronological) {
      final day = Fmt.longDay(n.t);
      if (day != last) {
        sb.write('\n\n$day\n');
        last = day;
      }
      sb.write('\n${Fmt.clock(n.t)}\n');
      if (n.h.isNotEmpty) sb.write('${n.h}\n');
      sb.write('${n.b}\n');
    }
    return sb.toString();
  }

  /// The resurface candidate: same month/day in an earlier year if
  /// one exists ("On this day"), else the oldest thought that is not
  /// from today ("Revisit"). Null when nothing qualifies.
  Note? resurface({int? nowMillis, String? excludeId}) {
    final now = DateTime.fromMillisecondsSinceEpoch(
        nowMillis ?? DateTime.now().millisecondsSinceEpoch);
    Note? onThisDay;
    for (final n in notes) {
      if (n.id == excludeId) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(n.t);
      if (d.month == now.month &&
          d.day == now.day &&
          d.year < now.year) {
        if (onThisDay == null || n.t > onThisDay.t) onThisDay = n;
      }
    }
    if (onThisDay != null) return onThisDay;
    Note? oldest;
    for (final n in notes) {
      if (n.id == excludeId) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(n.t);
      final isToday =
          d.year == now.year && d.month == now.month && d.day == now.day;
      if (isToday) continue;
      if (oldest == null || n.t < oldest.t) oldest = n;
    }
    // Only resurface when there is enough history to revisit.
    if (oldest != null && notes.length >= 3) return oldest;
    return null;
  }

  bool isOnThisDay(Note n, {int? nowMillis}) {
    final now = DateTime.fromMillisecondsSinceEpoch(
        nowMillis ?? DateTime.now().millisecondsSinceEpoch);
    final d = DateTime.fromMillisecondsSinceEpoch(n.t);
    return d.month == now.month && d.day == now.day && d.year < now.year;
  }
}


// -------------------------------------------------------------- greeting

/// One time-based greeting period. Hours are local, [startHour]
/// inclusive, [endHour] exclusive; a period whose end is not after
/// its start wraps past midnight (22 -> 5 covers late night).
/// [text] may contain `{name}`, replaced with the owner's name.
class GreetingPeriod {
  GreetingPeriod({
    required this.label,
    required this.startHour,
    required this.endHour,
    required this.text,
  });

  String label;
  int startHour; // 0..23
  int endHour; // 0..24 (24 = midnight at end of day)
  String text;

  bool containsHour(int hour) {
    final h = hour % 24;
    if (startHour == endHour) return true; // whole day
    if (startHour < endHour) return h >= startHour && h < endHour;
    return h >= startHour || h < endHour; // wraps midnight
  }

  GreetingPeriod copy() => GreetingPeriod(
      label: label, startHour: startHour, endHour: endHour, text: text);

  Map<String, Object?> toJson() => <String, Object?>{
        'label': label,
        'start': startHour,
        'end': endHour,
        'text': text,
      };

  static GreetingPeriod? fromJson(Object? j) {
    if (j is! Map) return null;
    final start = (j['start'] as num?)?.toInt();
    final end = (j['end'] as num?)?.toInt();
    final text = (j['text'] as String?)?.trim() ?? '';
    if (start == null || end == null || text.isEmpty) return null;
    return GreetingPeriod(
      label: ((j['label'] as String?)?.trim().isNotEmpty ?? false)
          ? (j['label'] as String).trim()
          : 'Period',
      startHour: start.clamp(0, 23),
      endHour: end.clamp(0, 24),
      text: text.length > 80 ? text.substring(0, 80) : text,
    );
  }
}

/// The standard periods. These reproduce the pre-2.5 greeting
/// exactly: Still up before 5, morning to 12, afternoon to 17,
/// evening after that, always with the owner's name.
List<GreetingPeriod> defaultGreetingPeriods() => <GreetingPeriod>[
      GreetingPeriod(
          label: 'Night', startHour: 0, endHour: 5, text: 'Still up, {name}'),
      GreetingPeriod(
          label: 'Morning',
          startHour: 5,
          endHour: 12,
          text: 'Good morning, {name}'),
      GreetingPeriod(
          label: 'Afternoon',
          startHour: 12,
          endHour: 17,
          text: 'Good afternoon, {name}'),
      GreetingPeriod(
          label: 'Evening',
          startHour: 17,
          endHour: 24,
          text: 'Good evening, {name}'),
    ];

String renderGreetingText(String text, String name) {
  final trimmed = name.trim();
  var out = text.replaceAll('{name}', trimmed);
  if (trimmed.isEmpty) {
    // "Good morning, " -> "Good morning"; ", welcome" -> "welcome".
    out = out
        .replaceAll(RegExp(r',\s*,+'), ',')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    out = out.replaceAll(RegExp(r'^,+\s*'), '');
    out = out.replaceAll(RegExp(r'[,\s]+$'), '');
  }
  return out.trim();
}

/// Deterministic resolution: the FIRST period (in list order)
/// containing [hour] wins, so overlaps are predictable -- put the
/// more specific period first. If no period covers the hour (a
/// gap), the standard period for that hour is used, so the header
/// is never blank.
String resolveGreeting(List<GreetingPeriod> periods, String name,
    {int? hour}) {
  final h = hour ?? DateTime.now().hour;
  for (final period in periods) {
    if (period.containsHour(h)) {
      final rendered = renderGreetingText(period.text, name);
      if (rendered.isNotEmpty) return rendered;
    }
  }
  for (final period in defaultGreetingPeriods()) {
    if (period.containsHour(h)) {
      return renderGreetingText(period.text, name);
    }
  }
  return renderGreetingText('Hello, {name}', name);
}

/// "5 AM", "12 PM", "12 AM" (for an end hour of 24).
String hourLabel(int hour) {
  final h = hour % 24;
  final hour12 = h % 12 == 0 ? 12 : h % 12;
  return '$hour12 ${h < 12 ? 'AM' : 'PM'}';
}

// --------------------------------------------------------- custom fonts

/// Magic-byte check for a user-imported typeface. Accepts TrueType
/// (0x00010000 / 'true') and OpenType/CFF ('OTTO'). Rejects
/// TrueType Collections ('ttcf') -- FontLoader registers a single
/// face, and silently picking face 0 of a collection would
/// surprise the owner -- and anything else, whatever its name.
bool isSupportedFontBytes(List<int> bytes) {
  if (bytes.length < 4) return false;
  final tag = String.fromCharCodes(bytes.sublist(0, 4));
  if (tag == 'OTTO' || tag == 'true') return true;
  return bytes[0] == 0 && bytes[1] == 1 && bytes[2] == 0 && bytes[3] == 0;
}

bool isFontFileName(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.ttf') || lower.endsWith('.otf');
}

/// Display name for an imported font: file name without extension.
String fontDisplayName(String fileName) {
  var name = fileName.split('/').last.split('\\').last.trim();
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  name = name.replaceAll(RegExp(r'[_-]+'), ' ').trim();
  if (name.isEmpty) name = 'Custom font';
  return name.length > 40 ? name.substring(0, 40) : name;
}

// -------------------------------------------------------------- settings

class Settings {
  Settings({
    this.onboarded = false,
    this.name = '',
    this.theme = 0, // 0 system, 1 light, 2 dark
    this.font = 0, // 0 serif, 1 sans, 2 mono, 3 custom import
    this.size = 15,
    this.sizeMigrated15 = true,
    this.markdown = true,
    this.showTime = true,
    this.confirmDelete = true,
    this.haptics = true,
    this.reduceMotion = false,
    this.lastBackup = 0,
    this.lockEnabled = false,
    this.biometricEnabled = false,
    this.pinSalt = '',
    this.pinHash = '',
    List<GreetingPeriod>? greetingPeriods,
    this.greetingSize = 30,
    this.greetingAlign = 0,
    this.greetingShowDate = true,
    this.greetingShowName = true,
    this.greetingFont = 0,
    this.greetingWeight = 1,
    this.customFontName = '',
    this.customFontFamily = '',
  }) : greetingPeriods = greetingPeriods ?? defaultGreetingPeriods();

  bool onboarded;
  String name;
  int theme;
  int font;
  int size;

  /// One-time migration marker: the old default text size was 17,
  /// the new default is 15. A stored 17 from before this flag
  /// existed is moved to 15 exactly once on load; after that the
  /// flag is persisted, so a size the owner later chooses
  /// deliberately (including 17 again) is never overridden.
  bool sizeMigrated15;
  bool markdown;
  bool showTime;
  bool confirmDelete;
  bool haptics;
  bool reduceMotion;
  int lastBackup;
  bool lockEnabled;
  bool biometricEnabled;
  String pinSalt;
  String pinHash;

  /// Time-based greetings (2.5). Settings written before 2.5 have
  /// no such key and load the standard periods, so existing users
  /// see exactly the greeting they had.
  List<GreetingPeriod> greetingPeriods;

  /// Header greeting size in px (2.5). 30 is the pre-2.5 size.
  int greetingSize;

  /// Greeting presentation (2.6), edited on its own page.
  /// greetingAlign: 0 left, 1 centre, 2 right (0 = pre-2.6 look).
  /// greetingFont: 0 serif, 1 sans, 2 mono, 3 custom import
  /// (0 = pre-2.6 serif). greetingWeight: 0 regular, 1 semibold
  /// (pre-2.6), 2 bold. greetingShowName=false renders every
  /// period with an empty name, so {name} disappears cleanly
  /// without editing each period's words.
  int greetingAlign;
  bool greetingShowDate;
  bool greetingShowName;
  int greetingFont;
  int greetingWeight;

  /// Imported typeface (2.5): display name shown in Settings and
  /// the FontLoader family it was registered under. Empty = none.
  /// The font file itself lives in app-private storage; deleting
  /// it (or it going missing) falls back to Sans, never crashes.
  String customFontName;
  String customFontFamily;

  bool get hasCustomFont => customFontName.isNotEmpty;

  bool get hasPin => pinSalt.isNotEmpty && pinHash.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'onboarded': onboarded,
        'name': name,
        'theme': theme,
        'font': font,
        'size': size,
        'sizeMigrated15': sizeMigrated15,
        'markdown': markdown,
        'showTime': showTime,
        'confirmDelete': confirmDelete,
        'haptics': haptics,
        'reduceMotion': reduceMotion,
        'lastBackup': lastBackup,
        'lockEnabled': lockEnabled,
        'biometricEnabled': biometricEnabled,
        'pinSalt': pinSalt,
        'pinHash': pinHash,
        'greetingPeriods':
            greetingPeriods.map((g) => g.toJson()).toList(),
        'greetingSize': greetingSize,
        'greetingAlign': greetingAlign,
        'greetingShowDate': greetingShowDate,
        'greetingShowName': greetingShowName,
        'greetingFont': greetingFont,
        'greetingWeight': greetingWeight,
        'customFontName': customFontName,
        'customFontFamily': customFontFamily,
      };

  static Settings fromJson(Map<dynamic, dynamic> j) {
    var size = (j['size'] as num?)?.toInt() ?? 15;
    // Greeting periods: absent (pre-2.5 settings) or unusable
    // entries fall back to the standard periods.
    List<GreetingPeriod>? periods;
    final rawPeriods = j['greetingPeriods'];
    if (rawPeriods is List) {
      final parsed = <GreetingPeriod>[
        for (final entry in rawPeriods.take(12))
          if (GreetingPeriod.fromJson(entry) case final GreetingPeriod g) g,
      ];
      if (parsed.isNotEmpty) periods = parsed;
    }
    final greetingSize =
        ((j['greetingSize'] as num?)?.toInt() ?? 30).clamp(20, 40);
    var font = (j['font'] as num?)?.toInt() ?? 0;
    if (font < 0 || font > 3) font = 0;
    // One-time migration: settings saved before the flag existed
    // carry the old 17 default; move it to the new 15 default.
    // The flag is then persisted on the next save, so this never
    // runs twice and never overrides a deliberate later choice.
    if (j['sizeMigrated15'] != true && size == 17) size = 15;
    return Settings(
        onboarded: j['onboarded'] == true,
        name: (j['name'] as String?) ?? '',
        theme: (j['theme'] as num?)?.toInt() ?? 0,
        font: font,
        size: size,
        sizeMigrated15: true,
        markdown: j['markdown'] != false,
        showTime: j['showTime'] != false,
        confirmDelete: j['confirmDelete'] != false,
        haptics: j['haptics'] != false,
        reduceMotion: j['reduceMotion'] == true,
        lastBackup: (j['lastBackup'] as num?)?.toInt() ?? 0,
        lockEnabled: j['lockEnabled'] == true,
        biometricEnabled: j['biometricEnabled'] == true,
        pinSalt: (j['pinSalt'] as String?) ?? '',
        pinHash: (j['pinHash'] as String?) ?? '',
        greetingPeriods: periods,
        greetingSize: greetingSize,
        greetingAlign:
            ((j['greetingAlign'] as num?)?.toInt() ?? 0).clamp(0, 2),
        greetingShowDate: j['greetingShowDate'] != false,
        greetingShowName: j['greetingShowName'] != false,
        greetingFont:
            ((j['greetingFont'] as num?)?.toInt() ?? 0).clamp(0, 3),
        greetingWeight:
            ((j['greetingWeight'] as num?)?.toInt() ?? 1).clamp(0, 2),
        customFontName: (j['customFontName'] as String?) ?? '',
        customFontFamily: (j['customFontFamily'] as String?) ?? '',
      );
  }
}

class Draft {
  Draft({this.heading = '', this.body = '', this.editingId});
  String heading;
  String body;
  String? editingId;

  bool get isEmpty => heading.trim().isEmpty && body.trim().isEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'heading': heading,
        'body': body,
        'editingId': editingId,
      };

  static Draft fromJson(Map<dynamic, dynamic> j) => Draft(
        heading: (j['heading'] as String?) ?? '',
        body: (j['body'] as String?) ?? '',
        editingId: j['editingId'] as String?,
      );
}

// ------------------------------------------------------------ formatting

class Fmt {
  static const _months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _monthsLong = <String>[
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const _days = <String>[
    'Monday', 'Tuesday', 'Wednesday', 'Thursday',
    'Friday', 'Saturday', 'Sunday',
  ];

  static bool sameDay(int a, int b) {
    final x = DateTime.fromMillisecondsSinceEpoch(a);
    final y = DateTime.fromMillisecondsSinceEpoch(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  static String day(int t, {int? nowMillis}) {
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    if (sameDay(t, now)) return 'Today';
    final yesterday =
        DateTime.fromMillisecondsSinceEpoch(now).subtract(
            const Duration(days: 1));
    if (sameDay(t, yesterday.millisecondsSinceEpoch)) return 'Yesterday';
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    final n = DateTime.fromMillisecondsSinceEpoch(now);
    return d.year == n.year
        ? '${d.day} ${_months[d.month - 1]}'
        : '${d.day} ${_months[d.month - 1]} ${d.year}';
  }

  static String clock(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    final suffix = d.hour < 12 ? 'AM' : 'PM';
    return '$hour12:$minute $suffix';
  }

  static String created(Note n, {required bool withTime}) =>
      withTime ? '${day(n.t)}  ·  ${clock(n.t)}' : day(n.t);

  static String edited(Note n, {required bool withTime}) {
    if (sameDay(n.e, n.t)) return withTime ? 'Edited ${clock(n.e)}' : 'Edited';
    return withTime
        ? 'Edited ${day(n.e)}  ·  ${clock(n.e)}'
        : 'Edited ${day(n.e)}';
  }

  static String deleted(Note n) => 'Deleted ${day(n.d)}  ·  ${clock(n.d)}';

  static String longDay(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return '${_days[d.weekday - 1]}, ${d.day} ${_monthsLong[d.month - 1]} ${d.year}';
  }

  static String headerDate({int? nowMillis}) {
    final d = DateTime.fromMillisecondsSinceEpoch(
        nowMillis ?? DateTime.now().millisecondsSinceEpoch);
    return '${_days[d.weekday - 1]}, ${d.day} ${_monthsLong[d.month - 1]}';
  }

  static String greeting(String name, {int? hour}) =>
      resolveGreeting(defaultGreetingPeriods(), name, hour: hour);

  static String backupStamp(int t) {
    if (t <= 0) return 'No JSON backup saved yet';
    return 'Last backup: ${day(t)}  ·  ${clock(t)}';
  }

  static String fileStamp({int? nowMillis}) {
    final d = DateTime.fromMillisecondsSinceEpoch(
        nowMillis ?? DateTime.now().millisecondsSinceEpoch);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}${two(d.month)}${two(d.day)}';
  }
}

/// Estimated rendered line count, for the 12-line collapse rule.
int estimateLines(String body, {int charsPerLine = 42}) {
  var lines = 0;
  for (final raw in body.split('\n')) {
    final len = raw.trim().length;
    lines += len == 0 ? 1 : (len / charsPerLine).ceil();
  }
  return lines;
}
