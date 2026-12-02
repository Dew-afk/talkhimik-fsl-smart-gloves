import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/application/providers.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/domain/models/gesture_result.dart';
import 'package:talkhimik_app/ui/screens/home_screen.dart';
import 'package:talkhimik_app/ui/widgets/draft_bubble.dart';

import '../helpers/fake_tts_service.dart';
import '../helpers/in_memory_settings_service.dart';
import '../helpers/test_overrides.dart';

void main() {
  late ProviderContainer container;
  late FakeTtsService tts;

  Future<void> pumpHome(WidgetTester tester, {bool reduceMotion = false}) async {
    tts = FakeTtsService();
    container = ProviderContainer(
      overrides: testOverrides(
          settings: InMemorySettingsService()..spellWordsFlag = true, tts: tts),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: reduceMotion
            ? Builder(
                builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: const HomeScreen()))
            : const HomeScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> sign(WidgetTester tester, int wordId) async {
    final now = DateTime.now();
    container.read(recognitionEventBusProvider).add(GestureResultPacket(
        wordId: wordId,
        confidence: 92,
        gloveTimestampMs: now.millisecondsSinceEpoch,
        receivedAt: now,
        source: 'phone-tflite'));
    await tester.pump();
  }

  testWidgets('letters appear inside one draft bubble that then sends',
      (tester) async {
    await pumpHome(tester);
    await sign(tester, 8); // H
    await sign(tester, 1); // A
    await tester.pump(const Duration(milliseconds: 300)); // letters pop in

    final bubble = find.byKey(DraftBubble.bubbleKey);
    expect(bubble, findsOneWidget);
    for (final letter in ['H', 'A']) {
      expect(find.descendant(of: bubble, matching: find.text(letter)),
          findsOneWidget);
    }
    expect(find.byKey(const Key('draft-countdown')), findsOneWidget);

    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    // Settled = the countdown ran out and the word was sent.
    expect(bubble, findsNothing);
    expect(find.text('HA'), findsOneWidget);
    expect(tts.spoken, ['HA']);
  });

  testWidgets('Send now and delete work from the bubble', (tester) async {
    await pumpHome(tester);
    await sign(tester, 8); // H
    await sign(tester, 1); // A
    await tester.tap(find.byKey(const Key('draft-delete')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('draft-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(DraftBubble.bubbleKey), findsNothing);
    expect(tts.spoken, ['H']);
  });

  testWidgets('reduce motion: a static "sending soon" label, no countdown bar',
      (tester) async {
    await pumpHome(tester, reduceMotion: true);
    await sign(tester, 8);
    await tester.pump(); // the letter arrives through an async stream
    expect(find.byKey(DraftBubble.bubbleKey), findsOneWidget);
    expect(find.text(AppStrings.draftSending), findsOneWidget);
    expect(find.byKey(const Key('draft-countdown')), findsNothing);
    await tester.pump(const Duration(milliseconds: 2600)); // let it send
  });
}
