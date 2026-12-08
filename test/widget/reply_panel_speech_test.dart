import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/ui/widgets/reply_panel.dart';

void main() {
  const channel = MethodChannel('talkhimik/speech');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> pumpPanel(WidgetTester tester) => tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: ReplyPanel())),
        ),
      );

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('mic puts mixed Filipino/English speech in the reply field',
      (tester) async {
    messenger.setMockMethodCallHandler(
        channel, (call) async => 'Kumusta ka, how are you?');
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('speak-reply-button')));
    await tester.pump();
    expect(find.text('Kumusta ka, how are you?'), findsOneWidget);
  });

  testWidgets('no recognizer shows a message instead of crashing',
      (tester) async {
    messenger.setMockMethodCallHandler(
        channel, (call) async => throw PlatformException(code: 'unavailable'));
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('speak-reply-button')));
    await tester.pump();
    expect(find.text(AppStrings.speechUnavailable), findsOneWidget);
  });
}
