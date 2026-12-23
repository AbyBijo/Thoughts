import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thoughts/main.dart';

void main() {
  testWidgets('splash, onboarding, then composer', (tester) async {
    await tester.pumpWidget(const ThoughtsApp());
    expect(find.text('Thoughts'), findsWidgets);

    // Splash delay + transition.
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('What should we call you?'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Aby');
    await tester.tap(find.text('Begin'));
    await tester.pump(const Duration(milliseconds: 700));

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
    expect(find.textContaining('First thought'), findsWidgets);
  });
}
