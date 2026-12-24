import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thoughts/main.dart';

void main() {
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

    // Drain the send-check timer (950 ms) and stop the cursor
    // blink, so no timer is left pending at test end.
    tester.binding.focusManager.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 1200));
    expectNoException('teardown drain');
  });
}
