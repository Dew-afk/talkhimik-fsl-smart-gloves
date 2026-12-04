import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/data/model/model_trainer.dart';
import 'package:talkhimik_app/domain/classifier/hand_frame.dart';
import 'package:talkhimik_app/domain/classifier/mlp_classifier.dart';
import 'package:talkhimik_app/domain/classifier/model_bundle.dart';
import 'package:talkhimik_app/domain/models/telemetry_packet.dart';

const _header = 'timestamp_ms,session_id,signer_id,hand,calibration_id,label,'
    'take_id,ang_thumb,ang_pointer,ang_middle,ang_ring,ang_pinky,roll,pitch,'
    'yaw,quality_flag';

String _sidecar({bool twoHand = false, int cal = 3}) => jsonEncode({
      'calibration_id': cal,
      'two_hand': twoHand,
      'fingers': {
        for (final f in ['thumb', 'pointer', 'middle', 'ring', 'pinky'])
          f: {'valid': true},
      },
    });

/// One session file: [takes] takes per label, 8 rows each, angles around
/// the label's centre with a little noise.
DatasetFile _session(String id, Map<String, List<double>> centres,
    {int takes = 3,
    String hand = 'R',
    String signer = 'ana',
    bool twoHand = false,
    int t0 = 0,
    math.Random? rng}) {
  final r = rng ?? math.Random(1);
  final lines = [_header];
  var ts = t0;
  for (final e in centres.entries) {
    for (var t = 0; t < takes; t++) {
      for (var i = 0; i < 8; i++) {
        final a = [for (final c in e.value) (c + r.nextDouble() * 4 - 2).clamp(0, 90)];
        lines.add('${ts += 200},$id,$signer,$hand,3,${e.key},$t,'
            '${a.map((v) => v.toStringAsFixed(2)).join(',')},0.0,0.0,0.0,31');
      }
    }
  }
  return (csv: lines.join('\r\n'), sidecar: _sidecar(twoHand: twoHand));
}

HandFrame _frame(List<double> angles) => HandFrame(
      hand: GloveHand.right,
      angles: angles,
      rollDeg: 0,
      pitchDeg: 0,
      yawDeg: 0,
      validMask: 31,
      calibrationId: 3,
      uncalibratedFlag: false,
      timestamp: DateTime(2026),
    );

TrainRow _row(String label, String session, int take, double roll,
        double pitch) =>
    TrainRow(
        signer: 's',
        session: session,
        take: take,
        hand: 'R',
        calibrationId: 1,
        label: label,
        angles: const [0, 0, 0, 0, 0],
        roll: roll,
        pitch: pitch);

void main() {
  group('loadRows (ml/load_dataset.py rules)', () {
    test('drops bad-quality rows, wrong moves, few-take labels, Both mode', () {
      final good = _session('S1', {'A': [0, 0, 0, 0, 0]}, takes: 5);
      final lines = good.csv.split('\r\n');
      lines[1] = lines[1].replaceFirst(RegExp(r',31$'), ',15'); // pinky invalid
      final rows = loadRows([
        (csv: lines.join('\r\n'), sidecar: good.sidecar),
        _session('S2', {'_wrong_A': [9, 9, 9, 9, 9]}, takes: 5),
        _session('S3', {'B': [90, 90, 90, 90, 90]}, takes: 4), // < 5 takes
        _session('S4', {'C': [45, 45, 45, 45, 45]}, takes: 5, twoHand: true),
      ]);
      expect(rows.map((r) => r.label).toSet(), {'A'});
      expect(rows.length, 5 * 8 - 1);
    });

    test('skips a session whose calibration id does not match its sidecar',
        () {
      final f = _session('S1', {'A': [0, 0, 0, 0, 0]}, takes: 5);
      expect(loadRows([(csv: f.csv, sidecar: _sidecar(cal: 9))]), isEmpty);
    });

    test('takes left out in Review are skipped', () {
      final f = _session('S1', {'A': [0, 0, 0, 0, 0]}, takes: 6);
      final side = jsonDecode(f.sidecar) as Map<String, Object?>
        ..['excluded_takes'] = [0];
      final rows = loadRows([(csv: f.csv, sidecar: jsonEncode(side))]);
      expect(rows.any((r) => r.take == 0), isFalse);
      expect(rows.length, 5 * 8);
    });

    test('deleted custom words are skipped', () {
      final f = _session('S1', {'Kape': [0, 0, 0, 0, 0]}, takes: 5);
      expect(loadRows([f], deleted: {'Kape'}), isEmpty);
    });
  });

  group('movement (matches ml/train.py on the same takes)', () {
    // Same fixture as the Python reference run: J turns the hand, A and
    // REST are held still.
    final rows = [
      for (final label in ['A', 'J', '_rest'])
        for (var t = 0; t < 6; t++)
          for (var i = 0; i < 6; i++)
            switch (label) {
              'A' => _row(label, 'S${t % 3}', t, 5, 10 + 0.5 * i),
              'J' => _row(label, 'S${t % 3}', t, 20 + 2.0 * i, 12.0 * i),
              _ => _row(label, 'S${t % 3}', t, 0, 30 + 0.2 * i),
            },
    ];

    test('moving labels and pitch gate', () {
      expect(movingLabels(rows), {'J'});
      // Python: 31.2 (it rounds 31.25 half-to-even; Dart rounds up).
      expect(motionGates(rows)['J'], closeTo(31.25, 0.06));
    });

    test('recorded paths', () {
      final paths = motionPaths(rows);
      expect(paths.keys, ['J']);
      expect(paths['J'], hasLength(6));
      final first = paths['J']!.first;
      expect(first['tol_deg'], closeTo(18.2, 0.05));
      const python = [
        [0.0, 0.342, 0.9397],
        [0.2587, 0.3693, 0.8926],
        [0.5001, 0.3652, 0.7852],
        [0.7073, 0.3256, 0.6275],
        [0.866, 0.25, 0.433],
      ];
      final pts = first['points']! as List<List<double>>;
      for (var i = 0; i < 5; i++) {
        for (var c = 0; c < 3; c++) {
          expect(pts[i][c], closeTo(python[i][c], 1e-3));
        }
      }
    });
  });

  test('pairTwoHand joins L and R readings of a take within 150 ms', () {
    TrainRow r(String hand, int ts, {int take = 0}) => TrainRow(
        signer: 's',
        session: 'S$hand',
        take: take,
        hand: hand,
        calibrationId: 1,
        label: 'Salamat',
        angles: [hand == 'L' ? 10 : 80, 0, 0, 0, 0],
        roll: hand == 'L' ? 1 : 2,
        pitch: 0,
        ts: ts);
    final paired = pairTwoHand([r('L', 1000), r('R', 1100), r('L', 5000)]);
    expect(paired, hasLength(1)); // the second L reading has no R near it
    expect(paired.single.col('L_ang_thumb'), 10);
    expect(paired.single.col('R_ang_thumb'), 80);
    expect(paired.single.col('L_roll'), 1);
    expect(paired.single.session, 'SR'); // the right glove's session
  });

  test('backprop gradients match finite differences in every layer', () {
    for (final seed in [1, 2, 3]) {
      expect(debugGradientError(seed), lessThan(1e-4));
    }
  });

  group('trainModels', () {
    // Three handshapes, six sessions, five takes each.
    final centres = {
      'A': [80.0, 85.0, 85.0, 85.0, 85.0],
      'B': [60.0, 5.0, 5.0, 5.0, 5.0],
      '_rest': [30.0, 30.0, 30.0, 30.0, 30.0],
    };
    final rng = math.Random(4);
    final files = [
      for (var s = 0; s < 6; s++)
        _session('S$s', centres, takes: 5, rng: rng, t0: s * 100000)
    ];

    test('learns the handshapes and exports a model the app can run', () {
      final out = trainModels(TrainingInput(
          files: files, wordIds: const {'A': 1, 'B': 2}));
      final m = out.oneHand!;
      expect(out.problem, isNull);
      expect(out.twoHand, isNull); // no Both-mode recordings
      expect(m.hand, 'R');
      expect(m.classes, ['A', 'B', '_rest']);
      expect(m.accuracy, greaterThan(0.95));
      expect(m.floor, inInclusiveRange(0.80, 0.99));

      final bundle = ModelBundle.assemble(m.labelsJson, m.weightsJson)!;
      expect(bundle.labels.validFor(GloveHand.right), isTrue);
      expect(bundle.labels.classes.map((c) => c.wordId), [1, 2, 0]);
      final clf = DartMlpClassifier(bundle);
      for (final e in centres.entries) {
        expect(clf.classifyFrame(_frame(e.value))!.label, e.key);
      }
    });

    test('learns a shape only hidden layers can separate', () {
      // Same label at two opposite corners: a straight line cannot split
      // these, so the relu layers (and their gradients) must work.
      final xor = [
        for (var s = 0; s < 6; s++)
          _session('X$s', {
            'P': [10, 10, 45, 45, 45],
            'Q': [10, 80, 45, 45, 45],
          }, takes: 5, rng: rng, t0: s * 100000),
        for (var s = 0; s < 6; s++)
          _session('Y$s', {
            'P': [80, 80, 45, 45, 45],
            'Q': [80, 10, 45, 45, 45],
          }, takes: 5, rng: rng, t0: s * 100000),
      ];
      final m = trainModels(TrainingInput(files: xor, wordIds: const {}))
          .oneHand!;
      final clf = DartMlpClassifier(
          ModelBundle.assemble(m.labelsJson, m.weightsJson)!);
      expect(clf.classifyFrame(_frame([10, 10, 45, 45, 45]))!.label, 'P');
      expect(clf.classifyFrame(_frame([80, 80, 45, 45, 45]))!.label, 'P');
      expect(clf.classifyFrame(_frame([10, 80, 45, 45, 45]))!.label, 'Q');
      expect(clf.classifyFrame(_frame([80, 10, 45, 45, 45]))!.label, 'Q');
    });

    test("signer filter trains on that person's recordings only", () {
      final out = trainModels(TrainingInput(
          files: files, wordIds: const {}, signer: 'someone-else'));
      expect(out.oneHand, isNull);
      expect(out.problem, isNotNull);
    });

    test('trains the two-hand model from Both-mode recordings', () {
      final both = [
        for (var s = 0; s < 6; s++)
          for (final hand in ['L', 'R'])
            _session('B$s$hand', {
              'Salamat': hand == 'L' ? [5, 5, 5, 5, 5] : [80, 80, 80, 80, 80],
              '_rest': [30, 30, 30, 30, 30],
            }, takes: 5, hand: hand, twoHand: true, rng: rng, t0: s * 100000),
      ];
      final out =
          trainModels(TrainingInput(files: both, wordIds: const {'Salamat': 104}));
      final m = out.twoHand!;
      expect(m.hand, 'LR');
      expect(m.classes, ['Salamat', '_rest']);
      final bundle = ModelBundle.assemble(m.labelsJson, m.weightsJson)!;
      expect(bundle.labels.inputOrder.first, 'L_ang_thumb');
      expect(bundle.labels.classes.first.wordId, 104);
      expect(out.twoHandSkipped, isNull);
    });

    test('trains a model for each glove', () {
      final lefts = [
        for (var s = 0; s < 6; s++)
          _session('L$s', {
            'A': [80, 85, 85, 85, 85],
            '_rest': [30, 30, 30, 30, 30],
          }, takes: 5, hand: 'L', rng: rng, t0: s * 100000),
      ];
      final out = trainModels(
          TrainingInput(files: [...files, ...lefts], wordIds: const {}));
      expect(out.oneHand!.hand, 'L');
      expect(out.oneHand!.classes, ['A', '_rest']);
      expect(out.rightHand!.hand, 'R'); // before: dropped (fewer rows)
      expect(out.rightHand!.classes, ['A', 'B', '_rest']);
      expect(out.handsSkipped, isEmpty);

      // Right with too few takes: left still trains, right is reported.
      final thin = [
        _session('T', {'A': [80, 85, 85, 85, 85], 'B': [60, 5, 5, 5, 5]},
            takes: 3, rng: rng),
      ];
      final out2 = trainModels(
          TrainingInput(files: [...lefts, ...thin], wordIds: const {}));
      expect(out2.oneHand!.hand, 'L');
      expect(out2.rightHand, isNull);
      expect(out2.handsSkipped, {'R'});
    });

    test('says why the two-hand model was skipped (one word only)', () {
      final one = [
        for (final hand in ['L', 'R'])
          _session('M$hand', {'Maraming Salamat': [5, 5, 5, 5, 5]},
              takes: 12, hand: hand, twoHand: true, rng: rng),
      ];
      final out = trainModels(TrainingInput(
          files: [...files, ...one], wordIds: const {}));
      expect(out.oneHand, isNotNull);
      expect(out.twoHand, isNull);
      expect(out.twoHandSkipped, {'Maraming Salamat': 12});
      expect(trainModels(TrainingInput(files: files, wordIds: const {}))
          .twoHandSkipped, isNull); // no Both recordings: nothing to say
    });
  });
}
