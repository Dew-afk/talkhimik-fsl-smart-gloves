import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/application/providers.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/ui/screens/dataset_review_screen.dart';

import '../helpers/fake_glove_connection.dart';
import '../helpers/in_memory_calinfo_cache.dart';
import '../helpers/in_memory_settings_service.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('talkhimik_review_screen');
    // 6 good A takes (fist), 6 good B takes (flat), and take 99: a flat
    // hand recorded as A.
    final lines = [
      'timestamp_ms,session_id,signer_id,hand,calibration_id,label,take_id,'
          'ang_thumb,ang_pointer,ang_middle,ang_ring,ang_pinky,'
          'roll,pitch,yaw,quality_flag',
    ];
    var ts = 0;
    void add(String label, int take, String angles) {
      for (var i = 0; i < 5; i++) {
        lines.add('${ts += 200},S-1,P-001,L,13,$label,$take,$angles,0,60,0,31');
      }
    }

    for (var t = 1; t <= 6; t++) {
      add('A', t, '10,90,90,90,90');
      add('B', t + 10, '80,0,0,0,0');
    }
    add('A', 99, '80,0,0,0,0');
    await File('${dir.path}/talkhimik_L_S-1_cal13.csv')
        .writeAsString(lines.join('\r\n'));
    await File('${dir.path}/talkhimik_L_S-1_cal13_sidecar.json')
        .writeAsString(jsonEncode({
      'session_id': 'S-1', 'signer_id': 'P-001', 'hand': 'L',
      'calibration_id': 13, 'rows': lines.length - 1, 'dropped_frames': 0,
    }));
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('grades takes and leaves out the bad one', (tester) async {
    final settings = InMemorySettingsService()..participant = 'P-001';
    await tester.pumpWidget(ProviderScope(
      overrides: [
        gloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
        rightGloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
        settingsServiceProvider.overrideWithValue(settings),
        calInfoCacheProvider.overrideWithValue(InMemoryCalInfoCache()),
        datasetDirectoryProvider.overrideWithValue(Future.value(dir)),
      ],
      child: const MaterialApp(home: DatasetReviewScreen()),
    ));
    Future<void> settle(Finder until) async {
      // File I/O runs in real time: pump until [until] shows up.
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50)));
        await tester.pump();
        if (until.evaluate().isNotEmpty) return;
      }
    }

    final before = find.text(AppStrings.reviewSummary(12, 0, 1));
    await settle(before);
    expect(before, findsOneWidget);

    await tester.tap(find.byKey(const Key('review-auto-clean')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.reviewConfirm));
    await tester.pump();
    final after = find.text(AppStrings.reviewSummary(12, 0, 0));
    await settle(after);
    expect(after, findsOneWidget);
    final sidecar = jsonDecode(await tester.runAsync(() =>
        File('${dir.path}/talkhimik_L_S-1_cal13_sidecar.json')
            .readAsString()) ?? '{}') as Map;
    expect(sidecar['excluded_takes'], [99]);
  });

  testWidgets('long-press selects several takes, then leaves them out',
      (tester) async {
    final settings = InMemorySettingsService()..participant = 'P-001';
    await tester.pumpWidget(ProviderScope(
      overrides: [
        gloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
        rightGloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
        settingsServiceProvider.overrideWithValue(settings),
        calInfoCacheProvider.overrideWithValue(InMemoryCalInfoCache()),
        datasetDirectoryProvider.overrideWithValue(Future.value(dir)),
      ],
      child: const MaterialApp(home: DatasetReviewScreen()),
    ));
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    await settle(() => find.text('A').evaluate().isNotEmpty);
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();

    await tester.longPress(find.byKey(const Key('review-take-S-1-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('review-take-S-1-2')));
    await tester.pump();
    expect(find.text(AppStrings.reviewSelected(2)), findsOneWidget);

    await tester.tap(find.byKey(const Key('review-selected-exclude')));
    await tester.pump();
    String sidecar() => File('${dir.path}/talkhimik_L_S-1_cal13_sidecar.json')
        .readAsStringSync();
    await settle(() => sidecar().contains('excluded_takes') &&
        find.text(AppStrings.reviewSelected(2)).evaluate().isEmpty);
    expect((jsonDecode(sidecar()) as Map)['excluded_takes'], [1, 2]);
    expect(find.text(AppStrings.reviewTitle), findsOneWidget); // back to normal
  });

  testWidgets('Both reviews two-hand takes and edits the files of both gloves',
      (tester) async {
    // Same left hand for A and B; only the right glove differs.
    void write(String hand, String id, Map<String, String> shapes, int t0) {
      final lines = [
        'timestamp_ms,session_id,signer_id,hand,calibration_id,label,take_id,'
            'ang_thumb,ang_pointer,ang_middle,ang_ring,ang_pinky,'
            'roll,pitch,yaw,quality_flag',
      ];
      for (var t = 1; t <= 12; t++) {
        final label = t <= 6 ? 'A' : 'B';
        for (var i = 0; i < 5; i++) {
          lines.add('${t0 + t * 10000 + i * 200},$id,P-001,$hand,13,$label,$t,'
              '${shapes[label]},0,60,0,31');
        }
      }
      File('${dir.path}/talkhimik_${hand}_${id}_cal13.csv')
          .writeAsStringSync(lines.join('\r\n'));
      File('${dir.path}/talkhimik_${hand}_${id}_cal13_sidecar.json')
          .writeAsStringSync(jsonEncode({
        'session_id': id, 'signer_id': 'P-001', 'hand': hand,
        'calibration_id': 13, 'rows': lines.length - 1,
        'dropped_frames': 0, 'two_hand': true,
      }));
    }

    write('L', 'S-2', {'A': '10,90,90,90,90', 'B': '10,90,90,90,90'}, 0);
    write('R', 'S-3', {'A': '80,0,0,0,0', 'B': '10,90,90,90,90'}, 20);

    final settings = InMemorySettingsService()..participant = 'P-001';
    await tester.pumpWidget(ProviderScope(
      overrides: [
        gloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
        rightGloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
        settingsServiceProvider.overrideWithValue(settings),
        calInfoCacheProvider.overrideWithValue(InMemoryCalInfoCache()),
        datasetDirectoryProvider.overrideWithValue(Future.value(dir)),
      ],
      child: const MaterialApp(home: DatasetReviewScreen()),
    ));
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    await settle(() => find.text('A').evaluate().isNotEmpty);
    await tester.tap(find.text(AppStrings.recordHandBoth));
    final summary = find.text(AppStrings.reviewSummary(12, 0, 0));
    await settle(() => summary.evaluate().isNotEmpty);
    expect(summary, findsOneWidget); // the one-hand session is not listed

    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const Key('review-take-S-2-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('review-selected-exclude')));
    await tester.pump();
    Map side(String hand, String id) {
      try {
        return jsonDecode(
            File('${dir.path}/talkhimik_${hand}_${id}_cal13_sidecar.json')
                .readAsStringSync()) as Map;
      } on FormatException {
        return const {}; // caught mid-write
      }
    }

    await settle(() =>
        side('R', 'S-3').containsKey('excluded_takes') &&
        find.text(AppStrings.reviewSelected(1)).evaluate().isEmpty);
    expect(side('L', 'S-2')['excluded_takes'], [1]);
    expect(side('R', 'S-3')['excluded_takes'], [1]);
  });
}
