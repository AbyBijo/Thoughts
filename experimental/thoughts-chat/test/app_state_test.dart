import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thoughts_chat/app_state.dart';

// Regression tests for the deleted-notes resurrection reported
// on device 2026-12-27: create many thoughts, delete them,
// change the text size in Settings, and every deleted thought
// came back. Root cause: note/settings writes were queued
// asynchronously, so a delete only scheduled its write; a
// reload could read the pre-delete snapshot from disk and merge
// it back as active notes. Persistence is synchronous now, and
// these tests reload from the same directory immediately after
// each mutation -- on the old wiring the reload raced the
// queued write and resurrected the deleted thoughts.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('thoughts-state-test');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  AppState freshState() {
    final state = AppState();
    state.loadFromDir(dir.path);
    return state;
  }

  test('deleted thoughts stay deleted across text-size change + reload',
      () {
    final state = freshState();
    for (var i = 0; i < 7; i++) {
      state.store.add('', 'Bam $i', now: 1000 + i);
    }
    state.saveNotes();

    // Delete everything, one by one, like the owner did.
    for (final note in List.of(state.store.notes)) {
      state.store.trashNote(note, now: 5000);
      state.saveNotes();
    }
    expect(state.store.notes, isEmpty);
    expect(state.store.trash.length, 7);

    // Change text size (and other settings) and persist.
    state.settings.size = 16;
    state.saveSettings();
    state.settings.size = 20;
    state.settings.greetingSize = 34;
    state.saveSettings();

    // Reload from disk, as a fresh app start would.
    final reloaded = freshState();
    expect(reloaded.store.notes, isEmpty,
        reason: 'deleted thoughts must not resurrect as active');
    expect(reloaded.store.trash.length, 7,
        reason: 'deleted thoughts stay in Recently deleted');
    expect(reloaded.settings.size, 20);
    expect(reloaded.settings.greetingSize, 34);
  });

  test('delete-all then any settings change survives reload', () {
    final state = freshState();
    state.store.add('', 'one', now: 1);
    state.store.add('', 'two', now: 2);
    state.saveNotes();
    state.store.trashAll(now: 100);
    state.saveNotes();

    state.settings.theme = 1;
    state.settings.font = 1;
    state.settings.name = 'Johnny';
    state.saveSettings();

    final reloaded = freshState();
    expect(reloaded.store.notes, isEmpty);
    expect(reloaded.store.trash.length, 2);
    expect(reloaded.settings.name, 'Johnny');
  });

  test('notes and settings written before reload are all present', () {
    final state = freshState();
    final keep = state.store.add('Head', 'keep me', now: 10);
    keep.pinned = true;
    final gone = state.store.add('', 'delete me', now: 11);
    state.saveNotes();
    state.store.trashNote(gone, now: 12);
    state.saveNotes();
    state.settings.size = 15;
    state.saveSettings();

    final reloaded = freshState();
    expect(reloaded.store.notes.single.b, 'keep me');
    expect(reloaded.store.notes.single.pinned, isTrue);
    expect(reloaded.store.trash.single.b, 'delete me');
  });
}
