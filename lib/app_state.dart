// Application state + on-device persistence.
// notes.json is written atomically (tmp + rename), exactly like
// 1.5.1; an unreadable file is preserved as
// notes.unreadable-<timestamp>.json instead of being overwritten.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'core.dart';
import 'platform.dart';
import 'ui_kit.dart';

class AppState extends ChangeNotifier {
  final ThoughtStore store = ThoughtStore();
  Settings settings = Settings();
  Draft draft = Draft();
  String? filesDir;
  String? crashReport;
  bool loaded = false;
  bool suppressNextLock = false;

  Timer? _draftTimer;

  /// Serialises file writes off the UI isolate. Each write is
  /// queued behind the previous one, so ordering (and therefore
  /// the atomic tmp+rename guarantee) is preserved while typing,
  /// saving and deleting never block a frame on disk I/O.
  Future<void> _writeQueue = Future<void>.value();

  Palette get palette {
    final brightness =
        ui.PlatformDispatcher.instance.platformBrightness;
    final dark = settings.theme == 2 ||
        (settings.theme == 0 && brightness == ui.Brightness.dark);
    return dark ? Palette.darkPalette : Palette.light;
  }

  Future<void> load() async {
    filesDir = await PlatformBridge.instance.filesDir();
    final dir = filesDir;
    if (dir != null) {
      _loadSettings(dir);
      _loadNotes(dir);
      _loadDraft(dir);
      _loadCrash(dir);
    }
    Feel.reduceMotion = settings.reduceMotion;
    Feel.haptics = settings.haptics;
    await PlatformBridge.instance.setSecure(settings.lockEnabled);
    loaded = true;
    notifyListeners();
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

  void _atomicWrite(String name, String content) {
    final dir = filesDir;
    if (dir == null) return;
    _writeQueue = _writeQueue.then((_) async {
      try {
        final tmp = File('$dir/$name.tmp');
        await tmp.writeAsString(content, flush: true);
        await tmp.rename('$dir/$name');
      } catch (_) {}
    });
  }

  void saveNotes() => _atomicWrite('notes.json', store.toJson(null));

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
}
