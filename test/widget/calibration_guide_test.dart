import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/application/providers.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/core/theme/app_theme.dart';
import 'package:talkhimik_app/data/glove/glove_connection.dart';
import 'package:talkhimik_app/domain/models/device_status.dart';
import 'package:talkhimik_app/domain/models/telemetry_packet.dart';
import 'package:talkhimik_app/ui/screens/calibration_screen.dart';
import 'package:talkhimik_app/ui/widgets/hand_view.dart';

import '../helpers/fake_glove_connection.dart';
import '../helpers/in_memory_calinfo_cache.dart';
import '../helpers/in_memory_settings_service.dart';

HandPainter painterIn(WidgetTester tester, Finder within) =>
    tester.widget<CustomPaint>(find.descendant(
            of: within, matching: find.byType(CustomPaint)))
        .painter! as HandPainter;

TelemetryPacket frame(int adc, {int seq = 1}) => TelemetryPacket(
      hand: GloveHand.left,
      seq: seq,
      angles: const [0, 0, 0, 0, 0],
      rollDeg: 0,
      pitchDeg: 0,
      yawDeg: 0,
      rawAdc: [adc, adc, adc, adc, adc],
      calibrationId: 1,
      quality: 0x1F,
      receivedAt: DateTime.now(),
    );

void main() {
  late FakeGloveConnection glove;
  late InMemorySettingsService settings;

  Widget screen({bool reduceMotion = false, ThemeData? theme}) => ProviderScope(
        overrides: [
          gloveConnectionProvider.overrideWithValue(glove),
          calInfoCacheProvider.overrideWithValue(InMemoryCalInfoCache()),
          settingsServiceProvider.overrideWithValue(settings),
        ],
        child: MaterialApp(
          theme: theme,
          home: reduceMotion
              ? const MediaQuery(
                  data: MediaQueryData(disableAnimations: true),
                  child: CalibrationScreen())
              : const CalibrationScreen(),
        ),
      );

  Future<void> startStep(WidgetTester tester, int step) async {
    await tester.tap(find.text(AppStrings.leftHandLabel));
    await tester.pumpAndSettle();
    glove.emitStatus(
        DeviceStatusPacket(mode: GloveMode.calibrating, calibrationStep: step));
    await tester.pumpAndSettle();
  }

  setUp(() {
    glove = FakeGloveConnection();
    settings = InMemorySettingsService();
  });

  testWidgets('demo and live hand sit side by side on the same finger',
      (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 4); // pointer, 90°

    expect(find.byKey(const Key('guide-pair-row')), findsOneWidget);
    final demo = find.byKey(const Key('demo-hand-left'));
    final live = find.byKey(const Key('guide-hand-left'));
    expect(tester.getCenter(demo).dx, lessThan(tester.getCenter(live).dx));
    expect(painterIn(tester, demo).highlightFinger, 1);
    expect(painterIn(tester, live).highlightFinger, 1);
    // The instruction lives inside the demo card.
    expect(
        find.descendant(
            of: find.byKey(const Key('guide-demo-card')),
            matching: find.text(AppStrings.calibrationBendPrompt('pointer'))),
        findsOneWidget);
    // Loops finished (screen settled): the demo holds the 90° target.
    expect(painterIn(tester, demo).pose.fingerDeg[1], closeTo(90, 0.5));
    expect(find.byKey(const Key('demo-replay-left')), findsOneWidget);
  });

  testWidgets('Capture and Cancel stay on screen at 360×640 and still work',
      (tester) async {
    // The real app font and theme: the default test font draws every glyph
    // as a full square (~2× Inter's width), which would overstate how
    // tall the wrapped instruction text is on a phone.
    await tester.runAsync(() async {
      final inter = FontLoader('Inter');
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        final bytes = File('assets/fonts/Inter-$w.ttf').readAsBytesSync();
        inter.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await inter.load();
    });
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(screen(theme: buildLightTheme()));
    await startStep(tester, 1);

    expect(find.byKey(const Key('guide-pair-row')), findsOneWidget);
    // Both hands are big enough to see a bend (126 dp before the redesign).
    for (final key in ['demo-hand-left', 'guide-hand-left']) {
      expect(tester.getSize(find.byKey(Key(key))).width,
          greaterThanOrEqualTo(156),
          reason: key);
    }
    for (final label in [
      AppStrings.calibrationCapture,
      AppStrings.calibrationAbort,
    ]) {
      expect(tester.getRect(find.text(label)).bottom, lessThanOrEqualTo(640),
          reason: label);
    }
    await tester.tap(find.text(AppStrings.calibrationCapture));
    await tester.pumpAndSettle();
    expect(glove.commands, contains(AppCommand.captureFlat));
  });

  testWidgets('very large text stacks the demo above the live hand',
      (tester) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(screen());
    await startStep(tester, 1);

    expect(find.byKey(const Key('guide-pair-column')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce motion shows the target pose without a replay',
      (tester) async {
    await tester.pumpWidget(screen(reduceMotion: true));
    await startStep(tester, 2); // thumb, 90°

    final demo = find.byKey(const Key('demo-hand-left'));
    expect(painterIn(tester, demo).pose.fingerDeg[0], 90);
    expect(find.byKey(const Key('demo-replay-left')), findsNothing);
  });

  testWidgets('replay plays the demo again', (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 1);

    await tester.tap(find.byKey(const Key('demo-replay-left')));
    await tester.pump();
    expect(find.byKey(const Key('demo-replay-left')), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('demo-replay-left')), findsOneWidget);
  });

  group('Capture glow', () {
    BoxDecoration decoration(WidgetTester tester) => tester
        .widget<AnimatedContainer>(
            find.byKey(const Key('calibration-capture')))
        .decoration! as BoxDecoration;

    Future<void> sendFrames(WidgetTester tester, List<int> adc) async {
      for (final (i, v) in adc.indexed) {
        glove.emitTelemetry(frame(v, seq: i + 1));
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    testWidgets('glows blue while the finger is held steady', (tester) async {
      await tester.pumpWidget(screen());
      await startStep(tester, 1);
      expect(decoration(tester).boxShadow, isEmpty); // no frames yet

      await sendFrames(tester, [2000, 2004, 2001, 2006, 2003, 2002]);
      expect(decoration(tester).boxShadow, isNotEmpty);

      await tester.pumpWidget(const SizedBox()); // cancels the re-check timer
    });

    testWidgets('stays grey while the finger moves, and still captures',
        (tester) async {
      await tester.pumpWidget(screen());
      await startStep(tester, 1);

      await sendFrames(tester, [2000, 2300, 1800, 2400, 1900, 2350]);
      expect(decoration(tester).boxShadow, isEmpty);

      await tester.tap(find.text(AppStrings.calibrationCapture));
      await tester.pumpAndSettle();
      expect(glove.commands, contains(AppCommand.captureFlat));
    });

    testWidgets('stays grey before step 1 even when steady', (tester) async {
      await tester.pumpWidget(screen());
      await tester.tap(find.text(AppStrings.leftHandLabel));
      await tester.pumpAndSettle(); // step 0: waiting for the glove

      await sendFrames(tester, [2000, 2001, 2002, 2001, 2000, 2001]);
      expect(decoration(tester).boxShadow, isEmpty);
    });
  });

  testWidgets('motion sensor card shows the demo beside the live hand',
      (tester) async {
    await tester.pumpWidget(screen());
    glove.emitStatus(const DeviceStatusPacket(
        mode: GloveMode.streaming,
        lastErrorCode: 0,
        mountUncalibrated: true,
        mountCalibrationId: 0));
    await tester.pumpAndSettle();

    final demo = find.byKey(const Key('demo-hand-left'));
    await tester.scrollUntilVisible(demo, 200);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guide-hand-left')), findsOneWidget);
    expect(painterIn(tester, demo).compact, isTrue);
    expect(find.text(GuideTextFixture.en.tipStill), findsWidgets);
  });

  testWidgets('tips follow the guide language setting', (tester) async {
    settings.guideLang = 'fil';
    await tester.pumpWidget(screen());
    await startStep(tester, 1);

    expect(find.text(GuideTextFixture.fil.tipFlat), findsOneWidget);
    expect(find.text(GuideTextFixture.en.tipFlat), findsNothing);
    // The protocol prompt itself is unchanged.
    expect(find.text(AppStrings.calibrationFlatPrompt('thumb')),
        findsOneWidget);
  });

  testWidgets('both hands use the calibration view; Reset returns to it',
      (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 3);

    for (final key in ['demo-hand-left', 'guide-hand-left']) {
      final p = painterIn(tester, find.byKey(Key(key)));
      expect(p.preset, HandViewPreset.calibration, reason: key);
      expect((p.orbitYawDeg, p.orbitTiltDeg),
          HandViewPreset.calibration.orbitFor(GloveHand.left));
    }

    final live = find.byKey(const Key('guide-hand-left'));
    // Many small moves, like a finger: a one-step drag only wins the
    // gesture from the scrolling list and delivers no movement.
    await tester.timedDrag(
        find.descendant(of: live, matching: find.byType(CustomPaint)).first,
        const Offset(120, 0),
        const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(painterIn(tester, live).orbitYawDeg, isNot(-100));
    await tester.tap(find.descendant(
        of: live, matching: find.byKey(const Key('hand-reset-view'))));
    await tester.pumpAndSettle();
    expect(painterIn(tester, live).orbitYawDeg, -100);
  });

  testWidgets('the live hand ignores drifting yaw on this screen',
      (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 1);
    glove.emitTelemetry(TelemetryPacket(
      hand: GloveHand.left,
      seq: 1,
      angles: const [0, 0, 0, 0, 0],
      rollDeg: 4,
      pitchDeg: -3,
      yawDeg: 73,
      rawAdc: const [2000, 2000, 2000, 2000, 2000],
      calibrationId: 1,
      quality: 0x1F,
      receivedAt: DateTime.now(),
    ));
    await tester.pumpAndSettle();
    final p = painterIn(tester, find.byKey(const Key('guide-hand-left')));
    expect(p.pose.yawDeg, 0);
    expect(p.pose.rollDeg, closeTo(4, 0.1)); // packed to 0.01 rad-ish
  });

  testWidgets('one label, on the highlighted finger, clear of the finger',
      (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 4); // pointer, 90°

    final p = painterIn(tester, find.byKey(const Key('guide-hand-left')));
    final rect = p.lastLabelRect;
    expect(rect, isNotNull);
    // The label sits outside the fingertip it points at.
    final tip = HandPainter.fingerTipOffsetsFor(
        tester.getSize(find.descendant(
            of: find.byKey(const Key('guide-hand-left')),
            matching: find.byType(CustomPaint))),
        p.pose,
        preset: HandViewPreset.calibration)[1];
    expect(rect!.inflate(-2).contains(tip), isFalse);
  });

  testWidgets('every finger live angle is listed under your hand',
      (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 4);
    final chips = find.byKey(const Key('angle-chips-left'));
    expect(chips, findsOneWidget);
    expect(find.descendant(of: chips, matching: find.text('–')),
        findsNWidgets(5)); // no frames yet

    glove.emitTelemetry(TelemetryPacket(
      hand: GloveHand.left,
      seq: 1,
      angles: const [3, 62, 4, 1, 0],
      rollDeg: 0,
      pitchDeg: 0,
      yawDeg: 0,
      rawAdc: const [2000, 2000, 2000, 2000, 2000],
      calibrationId: 1,
      quality: 0x1F,
      receivedAt: DateTime.now(),
    ));
    await tester.pumpAndSettle();
    for (final v in ['3°', '62°', '4°', '1°', '0°']) {
      expect(find.descendant(of: chips, matching: find.text(v)),
          findsOneWidget, reason: v);
    }
    // The demo hand has no chips.
    expect(find.byKey(const Key('angle-chips-right')), findsNothing);
  });

  testWidgets('progress shows each finger, flat then bend', (tester) async {
    await tester.pumpWidget(screen());
    await startStep(tester, 4);
    expect(find.byKey(const Key('calibration-step-dots')), findsOneWidget);
    expect(find.text(AppStrings.calibrationStepOf(4)), findsOneWidget);
  });
}

/// Shorthand so the tests read like the UI.
abstract final class GuideTextFixture {
  static final en = GuideText.of('en');
  static final fil = GuideText.of('fil');
}
