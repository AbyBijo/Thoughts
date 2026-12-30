// Application state + on-device persistence.
// notes.json is written atomically (tmp + rename), exactly like
// 1.5.1; an unreadable file is preserved as
// notes.unreadable-<timestamp>.json instead of being overwritten.
//
// Persistence is SYNCHRONOUS (2.5). Before 2.5 writes were queued
// asynchronously off the UI isolate: a delete only *scheduled*
// its write, so nothing guaranteed the deletion had reached disk
// before the process died, the activity was recreated, or a later
// snapshot was read back on load -- and load merges whatever
// snapshot is on disk, so a pre-delete snapshot brought deleted
// thoughts back as active notes (reported on device 2026-12-27:
// delete many thoughts, change text size, everything returns).
// A synchronous atomic write completes before the mutating call
// returns, in the same isolate, so no stale snapshot can ever be
// written after a delete and no settings change can resurrect
// one. The files are small (a personal notebook); the write is
// a few milliseconds and buys correctness.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FontLoader;

import 'core.dart';
import 'experimental.dart';
import 'platform.dart';
import 'ui_kit.dart';

class AppState extends ChangeNotifier {
  final ThoughtStore store = ThoughtStore();
  Settings settings = Settings();

  /// Experimental sidecar (reactions, polls, archive, themes...).
  /// Persisted to experimental.json only -- never into notes or
  /// backups, so main Thoughts stays fully compatible.
  ExpData exp = ExpData();
  Draft draft = Draft();
  String? filesDir;
  String? crashReport;
  bool loaded = false;
  bool suppressNextLock = false;

  /// True only when an imported custom font is actually loaded
  /// and usable this session. The UI offers "Custom" only then;
  /// a missing/corrupt font file falls back to Sans silently.
  bool customFontLoaded = false;

  Timer? _draftTimer;

  Palette get palette {
    final brightness =
        ui.PlatformDispatcher.instance.platformBrightness;
    final dark = settings.theme == 2 ||
        (settings.theme == 0 && brightness == ui.Brightness.dark);
    return (dark ? Palette.darkPalette : Palette.light).themed(
      wallpaperTheme: exp.wallpaperTheme,
      bubbleTheme: exp.bubbleTheme,
    );
  }

  /// The font family note text renders in right now.
  String get fontFamily => fontFamilyFor(settings.font,
      customFamily: customFontLoaded ? settings.customFontFamily : '');

  Future<void> load() async {
    filesDir = await PlatformBridge.instance.filesDir();
    final dir = filesDir;
    if (dir != null) loadFromDir(dir);
    Feel.reduceMotion = settings.reduceMotion;
    Feel.haptics = settings.haptics;
    await _loadCustomFont();
    await PlatformBridge.instance.setSecure(settings.lockEnabled);
    loaded = true;
    notifyListeners();
  }

  /// Synchronous disk load, split out so tests can point the app
  /// at a temp directory and prove delete-then-settings-change
  /// can never resurrect a thought across a reload.
  void loadFromDir(String dir) {
    filesDir = dir;
    _loadSettings(dir);
    _loadNotes(dir);
    _loadExperimental(dir);
    expireDisappearing();
    _loadDraft(dir);
    _loadCrash(dir);
  }

  void _loadSettings(String dir) {
    try {
      final f = File('$dir/settings.json');
      if (f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map) settings = Settings.fromJson(decoded);
      }
    } catch (_) {}
  }

  void _loadNotes(String dir) {
    final f = File('$dir/notes.json');
    if (!f.existsSync()) return;
    var result = -1;
    try {
      result = store.importJson(f.readAsStringSync());
    } catch (_) {
      result = -1;
    }
    if (result < 0) {
      // Keep the unreadable file; a later save must never destroy it.
      try {
        f.renameSync(
            '$dir/notes.unreadable-${DateTime.now().millisecondsSinceEpoch}.json');
      } catch (_) {}
    }
  }

  void _loadDraft(String dir) {
    try {
      final f = File('$dir/draft.json');
      if (f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map) draft = Draft.fromJson(decoded);
      }
    } catch (_) {}
  }

  void _loadCrash(String dir) {
    try {
      final f = File('$dir/crash.txt');
      if (f.existsSync()) {
        final text = f.readAsStringSync().trim();
        if (text.isNotEmpty) crashReport = text;
        f.deleteSync();
      }
    } catch (_) {}
  }

  /// Atomic tmp+rename, completed before returning. See the file
  /// header for why this is deliberately not queued async.
  void _atomicWrite(String name, String content) {
    final dir = filesDir;
    if (dir == null) return;
    try {
      final tmp = File('$dir/$name.tmp');
      tmp.writeAsStringSync(content, flush: true);
      tmp.renameSync('$dir/$name');
    } catch (_) {}
  }

  void saveNotes() => _atomicWrite('notes.json', store.toJson(null));

  void _loadExperimental(String dir) {
    try {
      final f = File('$dir/experimental.json');
      if (f.existsSync()) exp = ExpData.decode(f.readAsStringSync());
    } catch (_) {
      exp = ExpData();
    }
  }

  void saveExperimental() {
    _atomicWrite('experimental.json', exp.encode());
    notifyListeners();
  }

  /// Disappearing thoughts whose timer ran out move to Recently
  /// deleted (recoverable, never silently destroyed). Checked on
  /// launch and on resume; no notification permission involved.
  int expireDisappearing() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final expired = exp.expiredIds(now);
    if (expired.isEmpty) return 0;
    var moved = 0;
    for (final id in expired) {
      exp.disappearing.remove(id);
      final note = store.find(id);
      if (note != null) {
        store.trashNote(note);
        moved++;
      }
    }
    if (moved > 0) saveNotes();
    _atomicWrite('experimental.json', exp.encode());
    return moved;
  }

  /// Storage footprint of the app's own files, for the developer
  /// playground. Best-effort; missing files count as zero.
  Map<String, int> storageSizes() {
    final dir = filesDir;
    final out = <String, int>{};
    if (dir == null) return out;
    for (final name in const [
      'notes.json', 'settings.json', 'experimental.json', 'draft.json',
    ]) {
      try {
        final f = File('$dir/$name');
        out[name] = f.existsSync() ? f.lengthSync() : 0;
      } catch (_) {
        out[name] = 0;
      }
    }
    return out;
  }

  void saveSettings() {
    Feel.reduceMotion = settings.reduceMotion;
    Feel.haptics = settings.haptics;
    _atomicWrite('settings.json', jsonEncode(settings.toJson()));
    notifyListeners();
  }

  /// Draft autosave, debounced; restored on next launch.
  void updateDraft(Draft value) {
    draft = value;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), () {
      _atomicWrite('draft.json', jsonEncode(draft.toJson()));
    });
  }

  void clearDraft() {
    draft = Draft();
    _draftTimer?.cancel();
    _atomicWrite('draft.json', jsonEncode(draft.toJson()));
  }

  void refresh() => notifyListeners();

  void writeCrash(String report) {
    final dir = filesDir;
    if (dir == null) return;
    try {
      File('$dir/crash.txt').writeAsStringSync(report, flush: true);
    } catch (_) {}
  }

  // ------------------------------------------------------ custom font

  static const int maxFontBytes = 30 * 1024 * 1024;

  String? get _fontFilePath {
    final dir = filesDir;
    if (dir == null || settings.customFontFamily.isEmpty) return null;
    return '$dir/fonts/${settings.customFontFamily}.font';
  }

  /// Registers the imported font (if any) with the engine. Any
  /// failure -- file deleted behind our back, corrupt bytes,
  /// engine rejection, timeout -- leaves [customFontLoaded]
  /// false and the app on Sans. Never blocks or crashes boot.
  Future<void> _loadCustomFont() async {
    customFontLoaded = false;
    final path = _fontFilePath;
    if (path == null) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final bytes = file.readAsBytesSync();
      if (!isSupportedFontBytes(bytes)) return;
      final loader = FontLoader(settings.customFontFamily)
        ..addFont(Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer)));
      await loader.load().timeout(const Duration(seconds: 3));
      customFontLoaded = true;
    } catch (_) {
      customFontLoaded = false;
    }
  }

  /// Imports a user-picked TTF/OTF: validates it, copies it into
  /// app-private storage (so it survives restarts and the source
  /// file being moved/deleted), registers it under a fresh family
  /// name (re-registering the same family can serve stale glyphs
  /// from the engine cache), selects it, and persists. Returns
  /// null on success or a user-facing error message.
  Future<String?> importCustomFont(String fileName, Uint8List bytes) async {
    final dir = filesDir;
    if (dir == null) return 'Storage is not available right now';
    if (!isFontFileName(fileName)) {
      return 'Choose a .ttf or .otf font file';
    }
    if (bytes.length > maxFontBytes) {
      return 'That font file is too large (over 30 MB)';
    }
    if (!isSupportedFontBytes(bytes)) {
      return 'That file is not a valid TTF or OTF font';
    }
    final family =
        'ThoughtsCustom${DateTime.now().millisecondsSinceEpoch}';
    final fontsDir = Directory('$dir/fonts');
    try {
      fontsDir.createSync(recursive: true);
      // One imported font at a time: remove the previous copy.
      for (final entry in fontsDir.listSync()) {
        if (entry is File && entry.path.endsWith('.font')) {
          entry.deleteSync();
        }
      }
      File('${fontsDir.path}/$family.font')
          .writeAsBytesSync(bytes, flush: true);
    } catch (_) {
      return 'The font could not be saved on this device';
    }
    settings.customFontName = fontDisplayName(fileName);
    settings.customFontFamily = family;
    await _loadCustomFont();
    if (!customFontLoaded) {
      settings.customFontName = '';
      settings.customFontFamily = '';
      return 'That font could not be loaded';
    }
    settings.font = 3;
    saveSettings();
    return null;
  }

  /// Removes the imported font file and its settings. If it was
  /// the selected typeface, fall back to Sans. The engine keeps
  /// the family registered for this session (FontLoader has no
  /// unload), but nothing references it after this.
  void deleteCustomFont() {
    final path = _fontFilePath;
    if (path != null) {
      try {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
    settings.customFontName = '';
    settings.customFontFamily = '';
    customFontLoaded = false;
    if (settings.font == 3) settings.font = 1; // Sans
    saveSettings();
  }
}
