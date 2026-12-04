import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../dataset/coverage_index.dart';

/// On-phone training: a Dart port of the core of `ml/train.py` (loader
/// rules, grouped split, Adam MLP in -> 32 -> 32 -> softmax with class
/// weights + augmentation + early stopping, confidence floor, movement
/// gates/paths, two-hand pairing). It writes the same labels.json /
/// weights.json the app already runs, so a word recorded on the phone can
/// be recognized without a computer or a new APK.
///
/// Left to `ml/train.py` (thesis evaluation only): leave-one-signer-out,
/// wrong-move scoring, the per-word conflict report, confusion PNG/CSV.
/// Same algorithm and constants, but a different random generator, so the
/// numbers are close to, not identical with, the Python run.

const _fingers = ['thumb', 'pointer', 'middle', 'ring', 'pinky'];
const _motionLabels = {'J', 'Z'};
const _minTakes = 5;
const _hidden = [32, 32];
const _maxEpochs = 200;
const _patience = 10;
const _augAngle = 3.0;
const _augRollPitch = 5.0;
const _minFloor = 0.80;
const _pathPoints = 5;
const _pathTolerance = 0.3;
const _minPathRows = 3;
const _movingSpread = 10.0;
const _motionWindowMs = 1500;
const _defaultMotionSpan = 40.0;
const _pairMs = 150;

const _inputA = [
  'ang_thumb', 'ang_pointer', 'ang_middle', 'ang_ring', 'ang_pinky' //
];
const _inputB = [..._inputA, 'roll', 'pitch'];
const _inputC = [..._inputA, 'up_x', 'up_y', 'up_z'];
final _input2 = [
  for (final c in _inputB) 'L_$c',
  for (final c in _inputB) 'R_$c',
];
List<String> _columns(String variant) => switch (variant) {
      'A' => _inputA,
      'B' => _inputB,
      'C' => _inputC,
      _ => _input2,
    };

/// One recording session as stored on the phone: CSV text + sidecar JSON.
typedef DatasetFile = ({String csv, String sidecar});

/// Everything the trainer needs; plain data so it can cross an isolate.
class TrainingInput {
  const TrainingInput({
    required this.files,
    required this.wordIds,
    this.signer,
    this.deletedLabels = const {},
    this.seed = 7,
  });

  final List<DatasetFile> files;

  /// Label → word id (built-in vocabulary + custom words).
  final Map<String, int> wordIds;

  /// Train on this person's recordings only (null: everyone's).
  final String? signer;
  final Set<String> deletedLabels;
  final int seed;
}

/// One trained model, ready to save.
class TrainedModel {
  const TrainedModel({
    required this.labelsJson,
    required this.weightsJson,
    required this.hand,
    required this.variant,
    required this.classes,
    required this.accuracy,
    required this.floor,
    required this.optimistic,
    required this.rows,
  });

  final String labelsJson;
  final String weightsJson;
  final String hand; // 'L' | 'R' | 'LR'
  final String variant;
  final List<String> classes;

  /// Held-out test accuracy (0..1).
  final double accuracy;
  final double floor;

  /// True when the split was by take (one sitting): accuracy is optimistic.
  final bool optimistic;
  final int rows;
}

class TrainingOutput {
  const TrainingOutput(
      {this.oneHand,
      this.rightHand,
      this.twoHand,
      this.twoHandSkipped,
      this.handsSkipped = const {},
      this.problem});

  /// The left glove's model (the right's when only the right has one).
  final TrainedModel? oneHand;

  /// The right glove's model when [oneHand] is the left's.
  final TrainedModel? rightHand;
  final TrainedModel? twoHand;

  /// Gloves ('L'/'R') with recordings that made no model (too few words or
  /// takes).
  final Set<String> handsSkipped;

  /// Both recordings exist but made no two-hand model: takes per word
  /// found (null when trained or when there are no Both recordings).
  final Map<String, int>? twoHandSkipped;

  /// Why nothing could be trained (null on success).
  final String? problem;
}

// ------------------------------------------------------------------- rows

class TrainRow {
  TrainRow({
    required this.signer,
    required this.session,
    required this.take,
    required this.hand,
    required this.calibrationId,
    required this.label,
    required this.angles,
    required this.roll,
    required this.pitch,
    this.ts = 0,
  });

  final String signer;
  final String session;
  final int take;
  final String hand;
  final int calibrationId;
  final String label;
  final List<double> angles;
  final double roll;
  final double pitch;
  final int ts;

  TrainRow withSession(String s) => TrainRow(
      signer: signer,
      session: s,
      take: take,
      hand: hand,
      calibrationId: calibrationId,
      label: label,
      angles: angles,
      roll: roll,
      pitch: pitch,
      ts: ts);

  double col(String name) {
    final f = _inputA.indexOf(name);
    if (f >= 0) return angles[f];
    return name == 'roll' ? roll : pitch;
  }
}

int _parseInt(String s) {
  final t = s.trim().toLowerCase();
  if (t.isEmpty) return 0;
  return t.startsWith('0x') ? int.parse(t.substring(2), radix: 16) : int.parse(t);
}

/// `ml/load_dataset.py` rules: sidecar required, calibration ids must match,
/// all five fingers present, bad-quality rows dropped, wrong moves and
/// deleted words skipped, takes left out in Review (sidecar
/// `excluded_takes`) skipped, labels with fewer than [minTakes] takes
/// dropped. [twoHand] returns only Both-mode sessions (with timestamps).
List<TrainRow> loadRows(List<DatasetFile> files,
    {bool twoHand = false,
    Set<String> deleted = const {},
    int minTakes = _minTakes}) {
  final rows = <TrainRow>[];
  for (final f in files) {
    final Map<String, Object?> sidecar;
    try {
      sidecar = jsonDecode(f.sidecar) as Map<String, Object?>;
    } catch (_) {
      continue;
    }
    if ((sidecar['two_hand'] == true) != twoHand) continue;
    final lines = const LineSplitter()
        .convert(f.csv)
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) continue;
    final header = CoverageIndexStore.splitCsv(lines.first);
    int at(String c) => header.indexOf(c);
    const required = [
      'timestamp_ms', 'session_id', 'signer_id', 'hand', //
      'calibration_id', 'label', 'take_id',
    ];
    if (required.any((c) => at(c) < 0)) continue;
    if (_fingers.any((n) => at('ang_$n') < 0)) continue;
    final blocks = sidecar['fingers'] as Map? ?? const {};
    var validMask = 0;
    for (var i = 0; i < _fingers.length; i++) {
      if ((blocks[_fingers[i]] as Map?)?['valid'] == true) validMask |= 1 << i;
    }
    final first = CoverageIndexStore.splitCsv(lines[1]);
    if (first[at('calibration_id')] != '${sidecar['calibration_id']}') continue;
    final excluded = {
      for (final t in (sidecar['excluded_takes'] as List?) ?? const []) '$t',
    };
    for (final line in lines.skip(1)) {
      final r = CoverageIndexStore.splitCsv(line);
      if (r.length < header.length) continue;
      if (excluded.contains(r[at('take_id')])) continue;
      final label = r[at('label')].trim();
      if (label.isEmpty || (label.startsWith('_') && label != restLabel)) {
        continue;
      }
      if (deleted.contains(label)) continue;
      try {
        final q = at('quality_flag') < 0 ? 0 : _parseInt(r[at('quality_flag')]);
        if (q & validMask != validMask) continue;
        final angles = [for (final n in _fingers) double.parse(r[at('ang_$n')])];
        if (angles.any((a) => a < -0.5 || a > 90.5)) continue;
        double opt(String c) =>
            at(c) < 0 || r[at(c)].isEmpty ? 0 : double.parse(r[at(c)]);
        rows.add(TrainRow(
          signer: r[at('signer_id')],
          session: r[at('session_id')],
          take: int.parse(r[at('take_id')]),
          hand: r[at('hand')],
          calibrationId: int.parse(r[at('calibration_id')]),
          label: label,
          angles: angles,
          roll: opt('roll'),
          pitch: opt('pitch'),
          ts: int.parse(r[at('timestamp_ms')]),
        ));
      } on FormatException {
        continue; // unreadable row = bad quality
      }
    }
  }
  final takes = takesPerLabel(rows, twoHand: twoHand);
  return [
    for (final r in rows)
      if ((takes[r.label] ?? 0) >= minTakes) r,
  ];
}

/// Takes per label; a Both take (L + R) counts once.
Map<String, int> takesPerLabel(Iterable<TrainRow> rows,
    {bool twoHand = false}) {
  final takes = <String, Set<String>>{};
  for (final r in rows) {
    if (twoHand && r.hand != 'R') continue;
    takes.putIfAbsent(r.label, () => {}).add('${r.session}|${r.take}');
  }
  return {for (final e in takes.entries) e.key: e.value.length};
}

// ----------------------------------------------------------------- motion

Map<String, List<TrainRow>> _takes(List<TrainRow> rows) {
  final out = <String, List<TrainRow>>{};
  for (final r in rows) {
    out.putIfAbsent('${r.label}\u0000${r.session}\u0000${r.take}', () => [])
        .add(r);
  }
  return out;
}

String _labelOf(String takeKey) => takeKey.split('\u0000').first;

List<double> _up(double rollDeg, double pitchDeg) {
  final r = rollDeg * math.pi / 180, p = pitchDeg * math.pi / 180;
  return [math.sin(p), math.cos(p) * math.sin(r), math.cos(p) * math.cos(r)];
}

double _spread(List<List<double>> up) {
  var minCos = 1.0;
  for (final a in up) {
    for (final b in up) {
      final c = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0);
      if (c < minCos) minCos = c;
    }
  }
  return math.acos(minCos) * 180 / math.pi;
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

double _round(double v, int digits) {
  final m = math.pow(10, digits);
  return (v * m).round() / m;
}

/// Labels whose typical take turns the hand, plus J and Z.
Set<String> movingLabels(List<TrainRow> rows) {
  final spreads = <String, List<double>>{};
  for (final e in _takes(rows).entries) {
    final label = _labelOf(e.key);
    if (e.value.length >= _minPathRows && label != restLabel) {
      spreads.putIfAbsent(label, () => []).add(
          _spread([for (final r in e.value) _up(r.roll, r.pitch)]));
    }
  }
  return {
    ...rows.map((r) => r.label).toSet().intersection(_motionLabels),
    for (final e in spreads.entries)
      if (_median(e.value) >= _movingSpread) e.key,
  };
}

/// Per moving label, each recorded take as 5 up-directions + tolerance.
Map<String, List<Map<String, Object>>> motionPaths(List<TrainRow> rows) {
  final moving = movingLabels(rows);
  final paths = <String, List<Map<String, Object>>>{};
  for (final e in _takes(rows).entries) {
    final label = _labelOf(e.key);
    if (!moving.contains(label) || e.value.length < _minPathRows) continue;
    final up = [for (final r in e.value) _up(r.roll, r.pitch)];
    final n = up.length;
    final pts = <List<double>>[];
    for (var k = 0; k < _pathPoints; k++) {
      final x = (n - 1) * k / (_pathPoints - 1);
      final i = x.floor().clamp(0, n - 1), j = (i + 1).clamp(0, n - 1);
      final t = x - i;
      final p = [for (var c = 0; c < 3; c++) up[i][c] * (1 - t) + up[j][c] * t];
      final len = math.sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]);
      pts.add([for (final v in p) v / len]);
    }
    final size = _spread(pts);
    if (size < _movingSpread) continue; // a still take must not pass a still hand
    paths.putIfAbsent(label, () => []).add({
      'tol_deg': _round(_pathTolerance * size, 1),
      'points': [
        for (final p in pts) [for (final v in p) _round(v, 4)]
      ],
    });
  }
  return paths;
}

/// Per moving label, the pitch change (deg) that gates it.
Map<String, double> motionGates(List<TrainRow> rows) {
  final moving = movingLabels(rows);
  final spans = <String, double>{};
  for (final e in _takes(rows).entries) {
    if (e.value.length < 2) continue;
    final p = e.value.map((r) => r.pitch);
    spans[e.key] = p.reduce(math.max) - p.reduce(math.min);
  }
  final still = [
    for (final e in spans.entries)
      if (!moving.contains(_labelOf(e.key))) e.value
  ]..sort();
  final stillHi =
      still.isEmpty ? 0.0 : still[(0.95 * (still.length - 1)).floor()];
  return {
    for (final label in moving.toList()..sort())
      label: () {
        final m = [
          for (final e in spans.entries)
            if (_labelOf(e.key) == label) e.value
        ];
        return m.isEmpty
            ? _defaultMotionSpan
            : _round((stillHi + m.reduce(math.min)) / 2, 1);
      }(),
  };
}

// ------------------------------------------------------------------ split

/// Grouped split by session (~70/15/15); every label keeps a train session.
(Set<String>, Set<String>, Set<String>) splitSessions(
    List<TrainRow> rows, math.Random rng) {
  final byLabel = <String, Set<String>>{};
  for (final r in rows) {
    byLabel.putIfAbsent(r.label, () => {}).add(r.session);
  }
  final all = (byLabel.values.expand((s) => s).toSet().toList()..sort())
    ..shuffle(rng);
  final single = {
    for (final s in byLabel.values)
      if (s.length == 1) s.first
  };
  final candidates = all.where((s) => !single.contains(s)).toList();
  final test = <String>{}, val = <String>{};
  for (final s in candidates) {
    if (test.length / math.max(all.length, 1) >= 0.15) break;
    test.add(s);
  }
  for (final s in candidates) {
    if (test.contains(s)) continue;
    if (val.length / math.max(all.length, 1) >= 0.15) break;
    val.add(s);
  }
  for (final ss in byLabel.values) {
    if (ss.any((s) => !test.contains(s) && !val.contains(s))) continue;
    final sorted = ss.toList()..sort();
    final victim = sorted.where(test.contains).firstOrNull ??
        sorted.where(val.contains).firstOrNull;
    test.remove(victim);
    val.remove(victim);
  }
  final train = all.toSet().difference(test).difference(val);
  return (train, val, test);
}

// -------------------------------------------------------------------- MLP

/// Dense layer, weights row-major (in × out).
class _Layer {
  _Layer(this.inputs, this.outputs)
      : w = Float64List(inputs * outputs),
        b = Float64List(outputs);
  final int inputs, outputs;
  final Float64List w, b;
  _Layer copy() => _Layer(inputs, outputs)
    ..w.setAll(0, w)
    ..b.setAll(0, b);
}

List<Float64List> _features(List<TrainRow> rows, String variant) => [
      for (final r in rows)
        Float64List.fromList(switch (variant) {
          'C' => [...r.angles, ..._up(r.roll, r.pitch)],
          _ => [for (final c in _columns(variant)) r.col(c)],
        }),
    ];

/// Softmax probabilities of [x] (already standardized).
Float64List _forward(List<_Layer> layers, Float64List x,
    [List<Float64List>? acts]) {
  var a = x;
  acts?.add(a);
  for (var li = 0; li < layers.length; li++) {
    final l = layers[li];
    final z = Float64List.fromList(l.b);
    for (var i = 0; i < l.inputs; i++) {
      final ai = a[i];
      if (ai == 0) continue;
      final row = i * l.outputs;
      for (var o = 0; o < l.outputs; o++) {
        z[o] += ai * l.w[row + o];
      }
    }
    if (li < layers.length - 1) {
      for (var o = 0; o < z.length; o++) {
        if (z[o] < 0) z[o] = 0; // relu
      }
      acts?.add(z);
    }
    a = z;
  }
  var mx = a[0];
  for (final v in a) {
    if (v > mx) mx = v;
  }
  var sum = 0.0;
  for (var o = 0; o < a.length; o++) {
    a[o] = math.exp(a[o] - mx);
    sum += a[o];
  }
  for (var o = 0; o < a.length; o++) {
    a[o] /= sum;
  }
  return a;
}

class _Fit {
  _Fit(this.layers, this.mu, this.sigma);
  final List<_Layer> layers;
  final Float64List mu, sigma;

  Float64List norm(Float64List x) =>
      Float64List.fromList([for (var j = 0; j < x.length; j++) (x[j] - mu[j]) / sigma[j]]);

  Float64List prob(Float64List raw) => _forward(layers, norm(raw));
}

/// Adds the gradient of [weight] × cross-entropy(x, [target]) to [gW]/[gB].
void _backprop(List<_Layer> layers, Float64List x, int target, double weight,
    List<Float64List> gW, List<Float64List> gB) {
  final acts = <Float64List>[];
  var delta = Float64List.fromList(_forward(layers, x, acts));
  delta[target] -= 1; // dL/dz of softmax + cross-entropy
  for (var o = 0; o < delta.length; o++) {
    delta[o] *= weight;
  }
  for (var li = layers.length - 1; li >= 0; li--) {
    final l = layers[li], a = acts[li];
    for (var i = 0; i < l.inputs; i++) {
      final ai = a[i];
      if (ai == 0) continue;
      final row = i * l.outputs;
      for (var o = 0; o < l.outputs; o++) {
        gW[li][row + o] += ai * delta[o];
      }
    }
    for (var o = 0; o < l.outputs; o++) {
      gB[li][o] += delta[o];
    }
    if (li == 0) break;
    // Back through layer li, then the relu that produced its input a.
    final prev = Float64List(l.inputs);
    for (var i = 0; i < l.inputs; i++) {
      if (a[i] <= 0) continue;
      var sum = 0.0;
      final row = i * l.outputs;
      for (var o = 0; o < l.outputs; o++) {
        sum += l.w[row + o] * delta[o];
      }
      prev[i] = sum;
    }
    delta = prev;
  }
}

/// Largest relative gap between [_backprop] and finite differences on a
/// random 7 → 32 → 32 → 4 network (tests only).
@visibleForTesting
double debugGradientError(int seed) {
  final rng = math.Random(seed);
  final sizes = [7, ..._hidden, 4];
  final layers = [
    for (var i = 0; i + 1 < sizes.length; i++)
      _Layer(sizes[i], sizes[i + 1])
        ..w.setAll(0, [
          for (var q = 0; q < sizes[i] * sizes[i + 1]; q++) rng.nextDouble() - 0.5
        ])
        ..b.setAll(0, [for (var q = 0; q < sizes[i + 1]; q++) rng.nextDouble() * 0.2]),
  ];
  final x = Float64List.fromList([for (var j = 0; j < 7; j++) rng.nextDouble() * 2 - 1]);
  const target = 2;
  final gW = [for (final l in layers) Float64List(l.w.length)];
  final gB = [for (final l in layers) Float64List(l.b.length)];
  _backprop(layers, x, target, 1, gW, gB);
  double loss() => -math.log(_forward(layers, x)[target]);
  var worst = 0.0;
  for (var li = 0; li < layers.length; li++) {
    for (final (p, g) in [(layers[li].w, gW[li]), (layers[li].b, gB[li])]) {
      for (var q = 0; q < p.length; q += 7) {
        final keep = p[q];
        p[q] = keep + 1e-5;
        final up = loss();
        p[q] = keep - 1e-5;
        final down = loss();
        p[q] = keep;
        final numeric = (up - down) / 2e-5;
        final err = (numeric - g[q]).abs() / math.max(1e-4, numeric.abs() + g[q].abs());
        if (err > worst) worst = err;
      }
    }
  }
  return worst;
}

/// Adam + class weights + per-batch augmentation + early stopping
/// (`train_mlp`). X are raw degrees; standardization happens here.
_Fit _trainMlp(List<Float64List> x, List<int> y, int k, List<Float64List> xv,
    List<int> yv, List<String> names, math.Random rng) {
  final n = x.length, d = x.first.length;
  final mu = Float64List(d), sigma = Float64List(d);
  for (final r in x) {
    for (var j = 0; j < d; j++) {
      mu[j] += r[j] / n;
    }
  }
  for (final r in x) {
    for (var j = 0; j < d; j++) {
      sigma[j] += (r[j] - mu[j]) * (r[j] - mu[j]) / n;
    }
  }
  for (var j = 0; j < d; j++) {
    sigma[j] = math.sqrt(sigma[j]) + 1e-6;
  }
  final scale = [
    for (var j = 0; j < d; j++)
      sigma[j] < 1e-3
          ? 0.0
          : names[j].contains('ang_')
              ? _augAngle
              : names[j].startsWith('up_')
                  ? _augRollPitch * math.pi / 180
                  : _augRollPitch,
  ];
  final counts = List<double>.filled(k, 0);
  for (final c in y) {
    counts[c]++;
  }
  final classW = [for (final c in counts) c > 0 ? n / (k * c) : 1.0];

  final sizes = [d, ..._hidden, k];
  final layers = <_Layer>[];
  for (var i = 0; i + 1 < sizes.length; i++) {
    final l = _Layer(sizes[i], sizes[i + 1]);
    final bound = math.sqrt(6.0 / (sizes[i] + sizes[i + 1]));
    for (var p = 0; p < l.w.length; p++) {
      l.w[p] = (rng.nextDouble() * 2 - 1) * bound;
    }
    layers.add(l);
  }
  final mW = [for (final l in layers) Float64List(l.w.length)];
  final vW = [for (final l in layers) Float64List(l.w.length)];
  final mB = [for (final l in layers) Float64List(l.b.length)];
  final vB = [for (final l in layers) Float64List(l.b.length)];
  final xvn = [
    for (final r in xv)
      Float64List.fromList([for (var j = 0; j < d; j++) (r[j] - mu[j]) / sigma[j]])
  ];

  var best = double.infinity;
  List<_Layer>? bestLayers;
  var bad = 0;
  final order = List<int>.generate(n, (i) => i);
  for (var epoch = 0; epoch < _maxEpochs; epoch++) {
    order.shuffle(rng);
    final c1 = 1 - math.pow(0.9, epoch + 1), c2 = 1 - math.pow(0.999, epoch + 1);
    for (var s = 0; s < n; s += 32) {
      final batch = order.sublist(s, math.min(s + 32, n));
      final gW = [for (final l in layers) Float64List(l.w.length)];
      final gB = [for (final l in layers) Float64List(l.b.length)];
      for (final idx in batch) {
        final xa = Float64List(d);
        for (var j = 0; j < d; j++) {
          xa[j] = (x[idx][j] + (rng.nextDouble() * 2 - 1) * scale[j] - mu[j]) /
              sigma[j];
        }
        _backprop(layers, xa, y[idx], classW[y[idx]] / batch.length, gW, gB);
      }
      for (var li = 0; li < layers.length; li++) {
        void adam(Float64List p, Float64List g, Float64List m, Float64List v) {
          for (var q = 0; q < p.length; q++) {
            m[q] = 0.9 * m[q] + 0.1 * g[q];
            v[q] = 0.999 * v[q] + 0.001 * g[q] * g[q];
            p[q] -= 0.001 * (m[q] / c1) / (math.sqrt(v[q] / c2) + 1e-8);
          }
        }

        adam(layers[li].w, gW[li], mW[li], vW[li]);
        adam(layers[li].b, gB[li], mB[li], vB[li]);
      }
    }
    var loss = 0.0;
    for (var i = 0; i < xvn.length; i++) {
      loss -= math.log(math.max(_forward(layers, xvn[i])[yv[i]], 1e-9));
    }
    loss /= math.max(xvn.length, 1);
    if (loss < best - 1e-4) {
      best = loss;
      bad = 0;
      bestLayers = [for (final l in layers) l.copy()];
    } else if (++bad >= _patience) {
      break;
    }
  }
  return _Fit(bestLayers ?? layers, mu, sigma);
}

/// Lowest threshold with held-out precision >= 95% (never below 0.80);
/// second value: whether 95% was reached at all.
(double, bool) _confidenceFloor(List<Float64List> probs, List<int> y) {
  for (var t = 50; t < 100; t++) {
    var kept = 0, right = 0;
    for (var i = 0; i < probs.length; i++) {
      final p = probs[i];
      var arg = 0;
      for (var o = 1; o < p.length; o++) {
        if (p[o] > p[arg]) arg = o;
      }
      if (p[arg] >= t / 100) {
        kept++;
        if (arg == y[i]) right++;
      }
    }
    if (kept > 0 && right / kept >= 0.95) {
      return (math.max(t / 100, _minFloor), true);
    }
  }
  return (_minFloor, false);
}

// ----------------------------------------------------------------- export

String _weightsJson(_Fit fit, String variant, List<String> classes) {
  final first = fit.layers.first;
  final w = Float64List(first.w.length), b = Float64List.fromList(first.b);
  for (var i = 0; i < first.inputs; i++) {
    final s = math.max(fit.sigma[i], 1e-6);
    for (var o = 0; o < first.outputs; o++) {
      w[i * first.outputs + o] = first.w[i * first.outputs + o] / s;
      b[o] -= w[i * first.outputs + o] * fit.mu[i];
    }
  }
  final baked = [
    (_Layer(first.inputs, first.outputs)
      ..w.setAll(0, w)
      ..b.setAll(0, b)),
    ...fit.layers.skip(1),
  ];
  return jsonEncode({
    'format': 'mlp-weights-v1',
    'variant': variant,
    'input_order': _columns(variant),
    'input_mean': fit.mu,
    'input_std': fit.sigma,
    'normalization': 'baked_into_first_layer',
    'hidden': _hidden,
    'classes': classes,
    'layers': [
      for (final l in baked)
        {
          'weights': [
            for (var i = 0; i < l.inputs; i++)
              l.w.sublist(i * l.outputs, (i + 1) * l.outputs)
          ],
          'bias': l.b,
        }
    ],
  });
}

String _labelsJson(String hand, String variant, List<String> classes,
    double floor, bool reached, double accuracy, List<TrainRow> rows,
    Map<String, int> wordIds) {
  final gates = motionGates(rows), paths = motionPaths(rows);
  return jsonEncode({
    'version': 1,
    'hand': hand,
    'input_spec': {
      'order': _columns(variant),
      'units': _columns(variant).length,
      'variant': variant,
    },
    'classes': [
      for (var i = 0; i < classes.length; i++)
        {
          'index': i,
          'label': classes[i],
          'word_id': classes[i] == restLabel ? 0 : wordIds[classes[i]] ?? 0,
        }
    ],
    'confidence_floor': floor,
    'floor_precision_95': reached,
    'rest_class': restLabel,
    'motion_labels': {
      for (final e in gates.entries)
        e.key: {
          'pitch_span_deg': e.value,
          'window_ms': _motionWindowMs,
          'paths': paths[e.key] ?? const [],
        }
    },
    'trained_on': {
      'dataset_hash': 'phone-${DateTime.now().millisecondsSinceEpoch}',
      'trained_by': 'phone',
      'session_ids': (rows.map((r) => r.session).toSet().toList()..sort()),
      'calibration_ids':
          (rows.map((r) => r.calibrationId).toSet().toList()..sort()),
      'signers': (rows.map((r) => r.signer).toSet().toList()..sort()),
      'variant': variant,
    },
    'metrics': {'accuracy': _round(accuracy, 4)},
    'created_at': DateTime.now().toUtc().toIso8601String(),
  });
}

// ------------------------------------------------------------------- main

/// Splits [rows] (by session, else by take), trains each variant and
/// returns the best by held-out accuracy.
TrainedModel? _trainBest(List<TrainRow> rows, String hand,
    List<String> variants, Map<String, int> wordIds, int seed) {
  final classes = rows.map((r) => r.label).toSet().toList()..sort();
  if (classes.length < 2) return null;
  var data = rows;
  var split = splitSessions(data, math.Random(seed));
  var optimistic = false;
  if (split.$1.isEmpty || split.$2.isEmpty || split.$3.isEmpty) {
    data = [for (final r in rows) r.withSession('${r.session}#take${r.take}')];
    split = splitSessions(data, math.Random(seed));
    optimistic = true;
  }
  List<TrainRow> part(Set<String> s) =>
      [for (final r in data) if (s.contains(r.session)) r];
  final tr = part(split.$1), va = part(split.$2), te = part(split.$3);
  if (tr.isEmpty) return null;
  List<int> yIdx(List<TrainRow> rs) =>
      [for (final r in rs) classes.indexOf(r.label)];

  TrainedModel? best;
  for (final variant in variants) {
    final fit = _trainMlp(
        _features(tr, variant),
        yIdx(tr),
        classes.length,
        _features(va.isEmpty ? tr : va, variant),
        yIdx(va.isEmpty ? tr : va),
        _columns(variant),
        math.Random(seed));
    final test = te.isEmpty ? va : te;
    final probs = [for (final x in _features(test, variant)) fit.prob(x)];
    final y = yIdx(test);
    var right = 0;
    for (var i = 0; i < probs.length; i++) {
      final p = probs[i];
      var arg = 0;
      for (var o = 1; o < p.length; o++) {
        if (p[o] > p[arg]) arg = o;
      }
      if (arg == y[i]) right++;
    }
    final acc = probs.isEmpty ? 0.0 : right / probs.length;
    if (best != null && acc <= best.accuracy) continue;
    final (floor, reached) = _confidenceFloor(probs, y);
    best = TrainedModel(
      labelsJson:
          _labelsJson(hand, variant, classes, floor, reached, acc, rows, wordIds),
      weightsJson: _weightsJson(fit, variant, classes),
      hand: hand,
      variant: variant,
      classes: classes,
      accuracy: acc,
      floor: floor,
      optimistic: optimistic,
      rows: rows.length,
    );
  }
  return best;
}

/// Both-mode rows → one row per left reading joined with the nearest right
/// reading of the same take (within 150 ms). Roll/pitch/session come from
/// the right hand, which the app's movement check follows.
List<TrainRow> pairTwoHand(List<TrainRow> rows) {
  final right = <String, List<TrainRow>>{};
  for (final r in rows) {
    if (r.hand == 'R') {
      right.putIfAbsent('${r.signer}|${r.label}|${r.take}', () => []).add(r);
    }
  }
  final out = <TrainRow>[];
  for (final l in rows) {
    if (l.hand != 'L') continue;
    final cands = right['${l.signer}|${l.label}|${l.take}'];
    if (cands == null) continue;
    final r = cands.reduce(
        (a, b) => (a.ts - l.ts).abs() <= (b.ts - l.ts).abs() ? a : b);
    if ((r.ts - l.ts).abs() > _pairMs) continue;
    out.add(_PairedRow(l, r));
  }
  return out;
}

class _PairedRow extends TrainRow {
  _PairedRow(this.left, this.right)
      : super(
          signer: right.signer,
          session: right.session,
          take: right.take,
          hand: 'LR',
          calibrationId: right.calibrationId,
          label: right.label,
          angles: right.angles,
          roll: right.roll,
          pitch: right.pitch,
          ts: right.ts,
        );
  _PairedRow._s(this.left, this.right, String session)
      : super(
          signer: right.signer,
          session: session,
          take: right.take,
          hand: 'LR',
          calibrationId: right.calibrationId,
          label: right.label,
          angles: right.angles,
          roll: right.roll,
          pitch: right.pitch,
          ts: right.ts,
        );
  final TrainRow left, right;

  @override
  TrainRow withSession(String s) => _PairedRow._s(left, right, s);

  @override
  double col(String name) => name.startsWith('L_')
      ? left.col(name.substring(2))
      : name.startsWith('R_')
          ? right.col(name.substring(2))
          : super.col(name);
}

/// Trains one model per glove and, when Both-mode recordings exist, the
/// two-hand model. Runs in an isolate.
TrainingOutput trainModels(TrainingInput input) {
  bool mine(TrainRow r) => input.signer == null || r.signer == input.signer;
  final one = loadRows(input.files, deleted: input.deletedLabels)
      .where(mine)
      .toList();
  final byHand = <String, List<TrainRow>>{};
  for (final r in one) {
    byHand.putIfAbsent(r.hand, () => []).add(r);
  }
  // Before: only the glove with the most rows was trained; the other was
  // silently dropped. Takes are counted per glove.
  final models = <String, TrainedModel?>{
    for (final e in byHand.entries)
      e.key: () {
        final takes = takesPerLabel(e.value);
        return _trainBest(
            [for (final r in e.value) if (takes[r.label]! >= _minTakes) r],
            e.key,
            const ['A', 'B', 'C'],
            input.wordIds,
            input.seed);
      }(),
  };
  final left = models['L'];
  final oneModel = left ?? models['R'];
  final rightModel = left == null ? null : models['R'];

  final both = pairTwoHand(loadRows(input.files,
          twoHand: true, deleted: input.deletedLabels)
      .where(mine)
      .toList());
  final twoModel =
      _trainBest(both, 'LR', const ['2'], input.wordIds, input.seed);
  // Silent skips confused people: report what the Both recordings hold.
  final found = twoModel != null
      ? const <String, int>{}
      : takesPerLabel(
          loadRows(input.files,
                  twoHand: true, deleted: input.deletedLabels, minTakes: 0)
              .where(mine),
          twoHand: true);

  return TrainingOutput(
    oneHand: oneModel,
    rightHand: rightModel,
    twoHand: twoModel,
    twoHandSkipped: found.isEmpty ? null : found,
    handsSkipped: {
      for (final e in models.entries)
        if (e.value == null) e.key
    },
    problem: oneModel == null && twoModel == null
        ? 'Record at least two signs (each with 5 or more takes) first.'
        : null,
  );
}
