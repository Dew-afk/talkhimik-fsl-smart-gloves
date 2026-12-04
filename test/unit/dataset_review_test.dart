import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/data/dataset/dataset_file_writer.dart';
import 'package:talkhimik_app/domain/dataset/take_review.dart';
import 'package:talkhimik_app/domain/models/telemetry_packet.dart';

/// [n] rows of one take; [wobble] alternates the fingers by +-wobble.
List<ReviewRow> take(String label, int id, List<double> shape,
    {int n = 6,
    double roll = 0,
    double pitch = 60,
    double wobble = 0,
    int cal = 13,
    int gapAt = -1,
    int t0 = 0}) {
  var ts = t0 + id * 10000;
  return [
    for (var i = 0; i < n; i++)
      ReviewRow(
        label: label,
        takeId: id,
        timestampMs: ts += (i == gapAt ? 1000 : 200),
        calibrationId: cal,
        angles: [for (final a in shape) a + (i.isEven ? wobble : -wobble)],
        rollDeg: roll,
        pitchDeg: pitch,
      ),
  ];
}

ReviewSession session(List<ReviewRow> rows, {Set<int> excluded = const {}}) =>
    ReviewSession(
      sessionId: 'S-1',
      csvName: 'a.csv',
      sidecarName: 'a_sidecar.json',
      hand: GloveHand.left,
      signerId: 'dewey',
      twoHand: false,
      excludedTakes: excluded,
      trimmedTakes: const {},
      rows: rows,
    );

const fist = [10.0, 90.0, 90.0, 90.0, 90.0];
const flat = [80.0, 0.0, 0.0, 0.0, 0.0];

List<ReviewRow> clean() => [
      for (var i = 1; i <= 8; i++) ...take('A', i, fist),
      for (var i = 11; i <= 18; i++) ...take('B', i, flat),
    ];

TakeReport report(DatasetReview r, int id) =>
    r.words.expand((w) => w.takes).firstWhere((t) => t.takeId == id);

void main() {
  test('clean, distinct words are all good and sure', () {
    final r = TakeReview.review([session(clean())]);
    expect(r.count(TakeGrade.good), 16);
    expect(r.count(TakeGrade.bad), 0);
    expect(r.meanConfidence, greaterThan(0.99));
    expect(r.words.first.nearest, 'B');
    expect(r.words.first.veryClose, isFalse);
  });

  test('a mislabeled take is bad and names the word it looks like', () {
    final r = TakeReview.review([
      session([...clean(), ...take('A', 9, flat)]),
    ]);
    final t = report(r, 9);
    expect(t.grade, TakeGrade.bad);
    expect(t.issues, contains(TakeIssue.looksLikeOther));
    expect(t.guess, 'B');
  });

  test('wobble, gaps, short takes and other calibrations are flagged', () {
    final r = TakeReview.review([
      session([
        ...clean(),
        ...take('A', 20, fist, wobble: 10),
        ...take('A', 21, fist, gapAt: 3),
        ...take('A', 22, fist, n: 2),
        ...take('A', 23, fist, cal: 12),
      ]),
    ]);
    expect(report(r, 20).issues, contains(TakeIssue.wobbly));
    expect(report(r, 21).issues, [TakeIssue.dropouts]);
    expect(report(r, 21).grade, TakeGrade.check);
    expect(report(r, 22).issues, contains(TakeIssue.tooShort));
    expect(report(r, 22).grade, TakeGrade.bad);
    expect(report(r, 23).issues, [TakeIssue.otherCalibration]);
  });

  test('a wrist far from the usual is flagged', () {
    final r = TakeReview.review([
      session([...clean(), ...take('A', 30, fist, roll: 90)]),
    ]);
    expect(report(r, 30).issues, contains(TakeIssue.wristOff));
  });

  test('words that differ only in spread are very close', () {
    const u = [90.0, 0.0, 15.0, 70.0, 60.0];
    const v = [90.0, 0.0, 17.0, 70.0, 60.0];
    final r = TakeReview.review([
      session([
        for (var i = 1; i <= 6; i++) ...take('U', i, u),
        for (var i = 11; i <= 16; i++) ...take('V', i, v, roll: 10),
      ]),
    ]);
    expect(r.words.first.nearest, 'V');
    expect(r.words.first.veryClose, isTrue);
  });

  test('left-out takes are listed but not used; wrong moves are skipped',
      () {
    final rows = [...clean(), ...take('A', 9, flat), ...take('_wrong_A', 40, flat)];
    final r = TakeReview.review([session(rows, excluded: {9})]);
    expect(report(r, 9).excluded, isTrue);
    expect(r.count(TakeGrade.bad), 0); // the excluded bad take is not counted
    expect(r.words.map((w) => w.label), ['A', 'B']);
  });

  test('withoutBad leaves out exactly the bad takes', () {
    final s = [session([...clean(), ...take('A', 9, flat)])];
    final r = TakeReview.review(s);
    final cleaned = TakeReview.withoutBad(s, r);
    expect(cleaned.single.excludedTakes, {9});
    expect(TakeReview.review(cleaned).count(TakeGrade.bad), 0);
  });

  group('Both mode', () {
    ReviewSession half(String id, GloveHand hand, List<ReviewRow> rows) =>
        ReviewSession(
          sessionId: id,
          csvName: '$id.csv',
          sidecarName: '${id}_sidecar.json',
          hand: hand,
          signerId: 'dewey',
          twoHand: true,
          excludedTakes: const {},
          trimmedTakes: const {},
          rows: rows,
        );
    // Same left hand for both words: only the right glove tells them apart.
    final left = half('L1', GloveHand.left, [
      for (var i = 1; i <= 8; i++) ...take('A', i, fist),
      for (var i = 11; i <= 18; i++) ...take('B', i, fist),
    ]);
    List<ReviewRow> rightRows({bool lose3 = false}) => [
          for (var i = 1; i <= 8; i++)
            ...take('A', i, flat, t0: 50, n: lose3 && i == 3 ? 2 : 6),
          for (var i = 11; i <= 18; i++) ...take('B', i, fist, t0: 50),
        ];

    test('pairs each left session with the right one recorded with it', () {
      final other = half('R0', GloveHand.right,
          take('A', 1, flat, t0: 9000000)); // another time: not a match
      final paired = TakeReview.pairBoth([
        left,
        other,
        half('R1', GloveHand.right, rightRows()),
        half('L2', GloveHand.left, take('A', 1, fist, t0: 5000000)), // alone
      ]);
      expect(paired, hasLength(1));
      expect(paired.single.right!.sessionId, 'R1');
      expect(paired.single.rows.every((r) => r.partner != null), isTrue);
    });

    test('words that differ only in the right hand are told apart', () {
      final r = TakeReview.review(TakeReview.pairBoth(
          [left, half('R1', GloveHand.right, rightRows())]));
      expect(r.count(TakeGrade.good), 16);
      expect(r.words.every((w) => !w.veryClose), isTrue);
    });

    test('a take missing most right readings is flagged', () {
      final r = TakeReview.review(TakeReview.pairBoth(
          [left, half('R1', GloveHand.right, rightRows(lose3: true))]));
      expect(report(r, 3).issues, contains(TakeIssue.otherGloveMissing));
      expect(report(r, 4).issues, isNot(contains(TakeIssue.otherGloveMissing)));
    });
  });

  group('writer', () {
    late Directory dir;
    late DatasetFileWriter writer;
    const base = 'talkhimik_L_S-1_cal13';

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('talkhimik_review_test');
      writer = DatasetFileWriter(() async => dir);
      final rows = [...take('A', 1, fist), ...take('A', 2, fist, n: 3)];
      await File('${dir.path}/$base.csv').writeAsString([
        'timestamp_ms,session_id,signer_id,hand,calibration_id,label,take_id,'
            'ang_thumb,ang_pointer,ang_middle,ang_ring,ang_pinky,'
            'roll,pitch,yaw,quality_flag',
        for (final r in rows)
          '${r.timestampMs},S-1,dewey,L,13,${r.label},${r.takeId},'
              '${r.angles.join(',')},${r.rollDeg},${r.pitchDeg},0,31',
      ].join('\r\n'));
      await File('${dir.path}/${base}_sidecar.json').writeAsString(jsonEncode({
        'session_id': 'S-1', 'signer_id': 'dewey', 'hand': 'L',
        'calibration_id': 13, 'rows': 9, 'dropped_frames': 0,
      }));
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<ReviewSession> read() async =>
        (await writer.readReviewSessions()).single;

    test('reads rows and saves left-out takes in the sidecar', () async {
      var s = await read();
      expect(s.rows, hasLength(9));
      expect(s.signerId, 'dewey');
      await writer.setExcludedTakes(s.sidecarName, {2});
      s = await read();
      expect(s.excludedTakes, {2});
    });

    test('trim drops the first and last row once; short takes are kept',
        () async {
      var s = await read();
      expect(await writer.trimTake(s, 1), 2);
      expect(await writer.trimTake(s, 2), 0); // 3 rows: too short
      s = await read();
      expect(s.rows.where((r) => r.takeId == 1), hasLength(4));
      expect(s.trimmedTakes, {1});
      expect(await writer.trimTake(s, 1), 0); // once per take
    });

    test('delete removes the rows and the take from the review marks',
        () async {
      var s = await read();
      await writer.setExcludedTakes(s.sidecarName, {2});
      s = await read();
      expect(await writer.deleteTakeRows(s, {2}), 3);
      s = await read();
      expect(s.rows.every((r) => r.takeId == 1), isTrue);
      expect(s.excludedTakes, isEmpty);
    });
  });
}
