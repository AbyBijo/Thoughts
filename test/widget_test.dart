import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thoughts/main.dart';

void main() {
  // A short timeout so any future hang fails in ~90 seconds with
  // a name, instead of burning CI's 10-minute default (run #20).
  testWidgets('splash, onboarding, then composer', (tester) async {
    // The app boots over the thoughts/platform channel (files dir,
    // shared text, shortcut, FLAG_SECURE). Without a mock handler
    // those futures depend on platform-message delivery inside the
    // fake-async test zone and the splash never deterministically
    // advances -- that is what hung this test in CI. Answer every
    // boot call immediately, exactly like the real activity does.
    const channel = MethodChannel('thoughts/platform');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        switch (call.method) {
          case 'getFilesDir':
          case 'getSharedText':
            return null;
          default:
            return false;
        }
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    // A phone-like surface, so layout matches the real device.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    void expectNoException(String phase) {
      expect(tester.takeException(), isNull,
          reason: 'uncaught exception during $phase');
    }

    await tester.pumpWidget(const ThoughtsApp());
    expect(find.text('Thoughts'), findsWidgets);
    expectNoException('splash');

    // Splash delay (950 ms) + switcher transition (500 ms), in
    // bounded pumps -- never pumpAndSettle: the focused text
    // field's cursor blink is a periodic timer by design.
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 600));
    expectNoException('splash to onboarding');
    expect(find.text('What should we call you?'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Aby');
    await tester.tap(find.text('Begin'));
    await tester.pump(const Duration(milliseconds: 700));
    expectNoException('onboarding to home');

    expect(find.text('Write a thought…'), findsOneWidget);
    expect(find.text('Search thoughts'), findsOneWidget);
    expect(find.text('Nothing here yet'), findsOneWidget);

    // Write and save a thought; it appears in the list.
    await tester.enterText(
        find.widgetWithText(TextField, 'Write a thought…'),
        'First thought #idea');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump(const Duration(milliseconds: 700));
    expectNoException('saving a thought');
    expect(find.textContaining('First thought'), findsWidgets);

    // Pin it: the thought must move into the fixed pinned section
    // above/outside the scrolling notes list, not just sort first.
    expect(find.byKey(const ValueKey<String>('pinned-section')),
        findsNothing);
    // Scope to the scrolling list so the long-press can never
    // land on the composer, a chip, or any other same-text widget.
    await tester.longPress(find.descendant(
      of: find.byKey(const PageStorageKey<String>('notes-list')),
      matching: find.textContaining('First thought'),
    ));
    await tester.pump(const Duration(milliseconds: 700));
    expectNoException('long-press sheet');
    expect(find.text('Pin to top'), findsOneWidget,
        reason: 'action sheet must be open before tapping Pin');
    await tester.tap(find.text('Pin to top'));
    await tester.pump(const Duration(milliseconds: 700));
    expectNoException('pinning');
    expect(find.byKey(const ValueKey<String>('pinned-section')),
        findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('pinned-section')),
        matching: find.text('Pinned'),
      ),
      findsOneWidget,
    );
    // The pinned card lives inside the pinned section, and the
    // scrolling list is a separate ListView below it.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('pinned-section')),
        matching: find.textContaining('First thought'),
      ),
      findsWidgets,
    );
    final pinnedTop = tester
        .getTopLeft(find.byKey(const ValueKey<String>('pinned-section')))
        .dy;
    final listTop = tester
        .getTopLeft(find.byKey(const PageStorageKey<String>('notes-list')))
        .dy;
    expect(pinnedTop, lessThan(listTop));
    // And the card is no longer inside the scrolling list at all:
    // pinned means fixed above it, not merely sorted first.
    expect(
      find.descendant(
        of: find.byKey(const PageStorageKey<String>('notes-list')),
        matching: find.textContaining('First thought'),
      ),
      findsNothing,
    );

    // Drain the send-check timer (950 ms), the pin toast timer
    // (4200 ms) and stop the cursor blink, so no timer is left
    // pending at test end.
    tester.binding.focusManager.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 5000));
    expectNoException('teardown drain');
  }, timeout: const Timeout(Duration(seconds: 90)));
}
