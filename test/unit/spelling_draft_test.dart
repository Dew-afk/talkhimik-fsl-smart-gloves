import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/application/providers.dart';
import 'package:talkhimik_app/application/transcript_controller.dart';
import 'package:talkhimik_app/domain/models/gesture_result.dart';
import 'package:talkhimik_app/domain/models/transcript_entry.dart';

import '../helpers/fake_tts_service.dart';
import '../helpers/in_memory_log_store.dart';
import '../helpers/in_memory_settings_service.dart';
import '../helpers/test_overrides.dart';

// Vocabulary ids (fsl_vocabulary.dart).
const a = 1, h = 8, l = 12, ng = 16, o = 17, oo = 107;

void main() {
  late InMemorySettingsService settings;
  late InMemoryLogStore logStore;
  late FakeTtsService tts;
  late ProviderContainer container;

  // Widget tests: the commit Timer runs on the test's fake clock.
  Future<TranscriptController> start(WidgetTester tester,
      {bool spell = true, int delayMs = 2500}) async {
    settings = InMemorySettingsService()
      ..spellWordsFlag = spell
      ..spellDelay = delayMs;
    logStore = InMemoryLogStore();
    tts = FakeTtsService();
    container = ProviderContainer(
        overrides: testOverrides(settings: settings, logStore: logStore, tts: tts));
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const SizedBox()));
    container.read(transcriptControllerProvider);
    await tester.pump(); // settings load
    await tester.pump();
    return container.read(transcriptControllerProvider.notifier);
  }

  TranscriptState state() => container.read(transcriptControllerProvider);

  Future<void> sign(WidgetTester tester, int wordId, {int confidence = 92}) async {
    final now = DateTime.now();
    container.read(recognitionEventBusProvider).add(GestureResultPacket(
          wordId: wordId,
          confidence: confidence,
          gloveTimestampMs: now.millisecondsSinceEpoch,
          receivedAt: now,
          source: 'phone-tflite',
        ));
    await tester.pump();
  }

  Future<void> wait(WidgetTester tester, int ms) =>
      tester.pump(Duration(milliseconds: ms));

  tearDown(() => container.dispose());

  testWidgets('letters build one draft word, silently, each logged',
      (tester) async {
    await start(tester);
    for (final id in [h, a, l, o]) {
      await sign(tester, id);
    }
    expect(state().draft!.word, 'HALO');
    expect(state().entries, isEmpty);
    expect(tts.spoken, isEmpty);
    // One row per recognized letter, exactly as without spelling mode.
    expect(logStore.events.map((e) => e.wordId), [h, a, l, o]);
    expect(logStore.events.every((e) => e.source == 'phone-tflite'), isTrue);
    await wait(tester, 2500); // let it send: no timer left pending
  });

  testWidgets('after the pause the word sends: one bubble, spoken once, '
      'plus a word log row', (tester) async {
    await start(tester);
    for (final id in [h, a, l, o]) {
      await sign(tester, id);
    }
    await wait(tester, 2500);

    expect(state().draft, isNull);
    expect(state().entries, hasLength(1));
    final word = state().entries.single;
    expect(word.textFor('fil'), 'HALO');
    expect(word.kind, TranscriptKind.signed);
    expect(word.source, TranscriptController.spelledWordSource);
    expect(tts.spoken, ['HALO']);
    final row = logStore.events.last;
    expect(row.source, TranscriptController.spelledWordSource);
    expect(row.wordId, 0);
    expect(row.filipinoText, 'HALO');
    expect(logStore.events, hasLength(5));
  });

  testWidgets('every letter restarts the pause', (tester) async {
    await start(tester);
    await sign(tester, h);
    await wait(tester, 2000);
    await sign(tester, a);
    await wait(tester, 2000);
    expect(state().draft!.word, 'HA'); // 4 s since H, 2 s since A
    await wait(tester, 600);
    expect(state().entries.single.textFor('fil'), 'HA');
  });

  testWidgets('the delay follows the setting', (tester) async {
    await start(tester, delayMs: 4000);
    await sign(tester, h);
    await wait(tester, 3000);
    expect(state().draft, isNotNull);
    await wait(tester, 1000);
    expect(state().draft, isNull);
  });

  testWidgets('a word sign sends the draft first, then appears at once',
      (tester) async {
    await start(tester);
    await sign(tester, h);
    await sign(tester, a);
    await sign(tester, oo);
    expect(state().draft, isNull);
    expect(state().entries.map((e) => e.textFor('fil')), ['HA', 'Oo']);
    expect(tts.spoken, ['HA', 'Oo']);
  });

  testWidgets('NG is one letter; the weakest letter sets the confidence',
      (tester) async {
    await start(tester);
    await sign(tester, ng, confidence: 95);
    await sign(tester, a, confidence: 61);
    await wait(tester, 2500);
    final word = state().entries.single;
    expect(word.textFor('fil'), 'NGA');
    expect(word.confidence, 61);
  });

  testWidgets('send now, delete last letter, discard', (tester) async {
    final c = await start(tester);
    await sign(tester, h);
    await sign(tester, a);
    c.deleteDraftLetter();
    expect(state().draft!.word, 'H');
    c.commitDraft();
    expect(state().entries.single.textFor('fil'), 'H');

    await sign(tester, l);
    c.discardDraft();
    expect(state().draft, isNull);
    await wait(tester, 3000);
    expect(state().entries, hasLength(1)); // nothing sent later
    expect(tts.spoken, ['H']);

    await sign(tester, o);
    c.deleteDraftLetter(); // deleting the only letter discards it
    expect(state().draft, isNull);
  });

  testWidgets('clearing the transcript drops an open draft', (tester) async {
    final c = await start(tester);
    await sign(tester, h);
    c.clear();
    await wait(tester, 3000);
    expect(state().draft, isNull);
    expect(state().entries, isEmpty);
    expect(tts.spoken, isEmpty);
  });

  testWidgets('spelling OFF: each letter is its own bubble, right away',
      (tester) async {
    await start(tester, spell: false);
    await sign(tester, h);
    await sign(tester, a);
    expect(state().draft, isNull);
    expect(state().entries.map((e) => e.textFor('fil')), ['H', 'A']);
    expect(tts.spoken, ['H', 'A']);
    expect(logStore.events.map((e) => e.source).toSet(), {'phone-tflite'});
  });

  testWidgets('turning spelling off sends the open draft', (tester) async {
    final c = await start(tester);
    await sign(tester, h);
    await sign(tester, a);
    await c.setSpellWords(false);
    await tester.pump();
    expect(state().entries.single.textFor('fil'), 'HA');
    expect(settings.spellWordsFlag, isFalse);
    await sign(tester, l);
    expect(state().entries.last.textFor('fil'), 'L');
  });

  testWidgets('the delay setting is clamped to 1.5–5 s', (tester) async {
    final c = await start(tester);
    await c.setSpellDelayMs(800);
    expect(state().spellDelayMs, 1500);
    await c.setSpellDelayMs(9000);
    expect(settings.spellDelay, 5000);
  });
}
