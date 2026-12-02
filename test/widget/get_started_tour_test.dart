import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/ui/screens/home_screen.dart';
import 'package:talkhimik_app/ui/widgets/get_started_tour.dart';

import '../helpers/in_memory_settings_service.dart';
import '../helpers/test_overrides.dart';

void main() {
  late InMemorySettingsService settings;
  final en = GuideText.of('en');

  setUp(() {
    settings = InMemorySettingsService()..getStartedSeenFlag = false;
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: testOverrides(settings: settings),
      child: const MaterialApp(home: HomeScreen()),
    ));
    await tester.pumpAndSettle();
  }

  Rect? hole(WidgetTester tester) => (tester
          .widget<CustomPaint>(find.byKey(GetStartedTour.spotlightKey))
          .painter! as SpotlightPainter)
      .hole;

  testWidgets('opens on first launch and Done marks it seen', (tester) async {
    await pumpHome(tester);

    expect(find.byKey(GetStartedTour.bubbleKey), findsOneWidget);
    expect(find.text(en.welcome.title), findsOneWidget);
    expect(find.text(en.stepOf(1, 8)), findsOneWidget);

    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byKey(GetStartedTour.nextKey));
      await tester.pumpAndSettle();
    }
    expect(find.text(en.help.title), findsOneWidget);
    expect(find.text(en.done), findsOneWidget);
    expect(find.byKey(GetStartedTour.skipKey), findsNothing);

    await tester.tap(find.byKey(GetStartedTour.nextKey));
    await tester.pumpAndSettle();
    expect(find.byKey(GetStartedTour.bubbleKey), findsNothing);
    expect(settings.getStartedSeenFlag, isTrue);
  });

  testWidgets('does not open again once seen', (tester) async {
    settings.getStartedSeenFlag = true;
    await pumpHome(tester);
    expect(find.byKey(GetStartedTour.bubbleKey), findsNothing);
  });

  testWidgets('Skip closes it and marks it seen', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(GetStartedTour.skipKey));
    await tester.pumpAndSettle();
    expect(find.byKey(GetStartedTour.bubbleKey), findsNothing);
    expect(settings.getStartedSeenFlag, isTrue);
  });

  testWidgets('the ? button reopens it; Back goes to the previous stop',
      (tester) async {
    settings.getStartedSeenFlag = true;
    await pumpHome(tester);

    await tester.tap(find.byTooltip(en.helpTooltip));
    await tester.pumpAndSettle();
    expect(find.text(en.welcome.title), findsOneWidget);
    expect(find.byKey(GetStartedTour.backKey), findsNothing);

    await tester.tap(find.byKey(GetStartedTour.nextKey));
    await tester.pumpAndSettle();
    expect(find.text(en.charge.title), findsOneWidget);

    await tester.tap(find.byKey(GetStartedTour.backKey));
    await tester.pumpAndSettle();
    expect(find.text(en.welcome.title), findsOneWidget);
  });

  testWidgets('each stop spotlights its real widget', (tester) async {
    await pumpHome(tester);
    expect(hole(tester), isNull); // welcome: centered card

    // Stop 3 (Connect), 4 (status), 5 (Settings), 7 (transcript), 8 (?).
    final expected = <int, GlobalKey>{
      3: GuideTargets.connect,
      4: GuideTargets.status,
      5: GuideTargets.settings,
      7: GuideTargets.transcript,
      8: GuideTargets.help,
    };
    for (var stop = 2; stop <= 8; stop++) {
      await tester.tap(find.byKey(GetStartedTour.nextKey));
      await tester.pumpAndSettle();
      final key = expected[stop];
      if (key == null) continue;
      final r = hole(tester);
      expect(r, isNotNull, reason: 'stop $stop');
      expect(r!.contains(tester.getCenter(find.byKey(key))), isTrue,
          reason: 'stop $stop');
    }
  });

  testWidgets('screen underneath cannot be tapped during the tour',
      (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byTooltip('Settings'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byKey(GetStartedTour.bubbleKey), findsOneWidget);
    expect(find.text('Settings'), findsNothing); // did not navigate
  });

  testWidgets('follows the guide language setting', (tester) async {
    settings.guideLang = 'fil';
    await pumpHome(tester);
    final fil = GuideText.of('fil');
    expect(find.text(fil.welcome.title), findsOneWidget);
    expect(find.text(fil.next), findsOneWidget);
    expect(find.text(en.welcome.title), findsNothing);
  });
}
