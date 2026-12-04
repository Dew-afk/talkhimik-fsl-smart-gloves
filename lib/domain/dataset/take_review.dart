import 'dart:math' as math;

import '../models/telemetry_packet.dart';

/// One recorded row, as the review needs it (from a session CSV).
class ReviewRow {
  const ReviewRow({
    required this.label,
    required this.takeId,
    required this.timestampMs,
    required this.calibrationId,
    required this.angles,
    required this.rollDeg,
    required this.pitchDeg,
    this.partner,
  });

  final String label;
  final int takeId;
  final int timestampMs;
  final int calibrationId;

  /// Thumb..pinky, degrees.
  final List<double> angles;
  final double rollDeg;
  final double pitchDeg;

  /// Both mode: the right glove's reading nearest this left one (null when
  /// none within [TakeReview.pairMs]).
  final ReviewRow? partner;

  ReviewRow withPartner(ReviewRow? p) => ReviewRow(
        label: label,
        takeId: takeId,
        timestampMs: timestampMs,
        calibrationId: calibrationId,
        angles: angles,
        rollDeg: rollDeg,
        pitchDeg: pitchDeg,
        partner: p,
      );
}

/// One finished session on the phone, with the takes the user left out.
class ReviewSession {
  const ReviewSession({
    required this.sessionId,
    required this.csvName,
    required this.sidecarName,
    required this.hand,
    required this.signerId,
    required this.twoHand,
    required this.excludedTakes,
    required this.trimmedTakes,
    required this.rows,
    this.right,
  });

  final String sessionId;
  final String csvName;
  final String sidecarName;
  final GloveHand hand;
  final String signerId;
  final bool twoHand;
  final Set<int> excludedTakes;
  final Set<int> trimmedTakes;
  final List<ReviewRow> rows;

  /// Both mode: this is the left glove's session and [right] the right
  /// glove's, recorded together. Review fixes go to both files.
  final ReviewSession? right;

  ReviewSession copyWith(
          {Set<int>? excludedTakes,
          List<ReviewRow>? rows,
          ReviewSession? right}) =>
      ReviewSession(
        sessionId: sessionId,
        csvName: csvName,
        sidecarName: sidecarName,
        hand: hand,
        signerId: signerId,
        twoHand: twoHand,
        excludedTakes: excludedTakes ?? this.excludedTakes,
        trimmedTakes: trimmedTakes,
        rows: rows ?? this.rows,
        right: right ?? this.right,
      );
}

enum TakeGrade { good, check, bad }

enum TakeIssue {
  /// The quick classifier thinks it is another word.
  looksLikeOther,

  /// Right word, but under [TakeReview.sureConfidence].
  unsure,

  /// Finger shape far from this word's usual shape.
  shapeOff,

  /// Wrist tilt/turn far from this word's usual one.
  wristOff,

  /// Fingers moved during a still sign.
  wobbly,

  /// Frames missing inside the take (loose wire, weak link).
  dropouts,

  /// Under [TakeReview.minRows] rows.
  tooShort,

  /// Recorded with another calibration than most takes of the word.
  otherCalibration,

  /// Both mode: the other glove's readings are missing for much of the take.
  otherGloveMissing,
}

class TakeReport {
  const TakeReport({
    required this.sessionId,
    required this.takeId,
    required this.label,
    required this.rows,
    required this.grade,
    required this.issues,
    required this.confidence,
    required this.guess,
    required this.excluded,
    required this.trimmed,
    required this.recordedAtMs,
  });

  final String sessionId;
  final int takeId;
  final String label;
  final int rows;
  final TakeGrade grade;
  final List<TakeIssue> issues;

  /// 0..1 that it is [label]; null when the word has no other takes.
  final double? confidence;

  /// The word it looks most like (== [label] when right).
  final String? guess;
  final bool excluded;
  final bool trimmed;
  final int recordedAtMs;
}

class WordReport {
  const WordReport({
    required this.label,
    required this.takes,
    required this.moving,
    required this.nearest,
    required this.veryClose,
  });

  final String label;
  final List<TakeReport> takes;

  /// The hand turns during this sign (J, Z, greetings): no wobble check.
  final bool moving;

  /// The other word whose usual shape is closest.
  final String? nearest;

  /// [nearest] differs only by what the glove cannot sense well.
  final bool veryClose;

  int get used => takes.where((t) => !t.excluded).length;
  int get good =>
      takes.where((t) => !t.excluded && t.grade == TakeGrade.good).length;
}

class DatasetReview {
  const DatasetReview(this.words);

  final List<WordReport> words;

  Iterable<TakeReport> get _used =>
      words.expand((w) => w.takes).where((t) => !t.excluded);

  int count(TakeGrade g) => _used.where((t) => t.grade == g).length;

  /// Mean confidence over used takes that have one (0..1), or null.
  double? get meanConfidence {
    final c = [for (final t in _used) ?t.confidence];
    return c.isEmpty ? null : c.reduce((a, b) => a + b) / c.length;
  }
}

/// Data-quality review of recorded takes, before training (pure Dart).
///
/// The confidence comes from a quick leave-one-take-out nearest-shape
/// classifier, not the trained MLP: a guide to bad takes, not the model's
/// accuracy.
abstract final class TakeReview {
  static const minRows = 3;
  static const sureConfidence = 0.8;
  static const gapMs = 400; // 5 Hz rows are 200 ms apart
  static const deviationFactor = 3.0;
  // shortcut: floors and wobble limit picked from the Nov 2026 recordings
  // (still takes wobble 1-8 deg), revisit with more signers.
  static const minShapeSpreadDeg = 4.0;
  static const minWristSpreadDeg = 8.0;
  static const wobbleDeg = 6.0;
  static const movingSpreadDeg = 10.0; // train.py MOVING_SPREAD
  static const closeFingersDeg = 10.0;
  static const closeWristDeg = 20.0;
  static const restLabel = '_rest';
  static const pairMs = 150; // model_trainer pairTwoHand
  static const maxUnpaired = 0.25;

  /// Both mode: each left session joined with the right session recorded
  /// at the same time (most overlapping time), its readings paired. Left
  /// sessions with no right half are dropped: training cannot use them.
  static List<ReviewSession> pairBoth(List<ReviewSession> sessions) {
    (int, int) span(ReviewSession s) => (
          s.rows.map((r) => r.timestampMs).reduce(math.min),
          s.rows.map((r) => r.timestampMs).reduce(math.max),
        );
    final rights = [
      for (final s in sessions)
        if (s.hand == GloveHand.right && s.rows.isNotEmpty) s,
    ];
    final out = <ReviewSession>[];
    for (final l in sessions) {
      if (l.hand != GloveHand.left || l.rows.isEmpty) continue;
      final (a0, a1) = span(l);
      ReviewSession? best;
      var bestOverlap = 0;
      for (final r in rights) {
        if (r.signerId != l.signerId) continue;
        final (b0, b1) = span(r);
        final overlap = math.min<int>(a1, b1) - math.max<int>(a0, b0);
        if (overlap > bestOverlap) {
          bestOverlap = overlap;
          best = r;
        }
      }
      if (best == null) continue;
      rights.remove(best);
      final byTake = <String, List<ReviewRow>>{};
      for (final r in best.rows) {
        byTake.putIfAbsent('${r.label}|${r.takeId}', () => []).add(r);
      }
      ReviewRow? near(ReviewRow x) {
        final c = byTake['${x.label}|${x.takeId}'];
        if (c == null) return null;
        final r = c.reduce((a, b) =>
            (a.timestampMs - x.timestampMs).abs() <=
                    (b.timestampMs - x.timestampMs).abs()
                ? a
                : b);
        return (r.timestampMs - x.timestampMs).abs() <= pairMs ? r : null;
      }

      out.add(l.copyWith(
          rows: [for (final x in l.rows) x.withPartner(near(x))],
          right: best));
    }
    return out;
  }

  /// Reviews every take of [sessions]; wrong-move labels (`_x`, not rest)
  /// are left out, as in training.
  static DatasetReview review(List<ReviewSession> sessions) {
    final takes = <_Take>[];
    for (final s in sessions) {
      final byTake = <int, List<ReviewRow>>{};
      for (final r in s.rows) {
        if (r.label.isEmpty) continue;
        if (r.label.startsWith('_') && r.label != restLabel) continue;
        byTake.putIfAbsent(r.takeId, () => []).add(r);
      }
      byTake.forEach((id, rows) => takes.add(_Take(
          s.sessionId, id, rows, s.excludedTakes.contains(id),
          s.trimmedTakes.contains(id),
          both: s.right != null)));
    }
    final labels = {for (final t in takes) t.label}.toList()..sort();
    final byLabel = {
      for (final l in labels) l: [for (final t in takes) if (t.label == l) t],
    };
    List<_Take> used(String l) =>
        [for (final t in byLabel[l]!) if (!t.excluded) t];

    final moving = {
      for (final l in labels)
        if (l != restLabel &&
            (l == 'J' ||
                l == 'Z' ||
                _median([for (final t in byLabel[l]!) t.upSpread]) >=
                    movingSpreadDeg))
          l,
    };

    // Per-feature spread inside words, so fingers and wrist weigh alike.
    final dims = takes.isEmpty ? 0 : takes.first.features.length;
    final nShape = takes.isEmpty ? 0 : takes.first.shape.length;
    final scale = List<double>.filled(dims, 0);
    var n = 0;
    for (final l in labels) {
      final u = used(l);
      if (u.length < 2) continue;
      final c = _centroid(u);
      for (final t in u) {
        for (var i = 0; i < dims; i++) {
          scale[i] += math.pow(t.features[i] - c[i], 2);
        }
        n++;
      }
    }
    for (var i = 0; i < dims; i++) {
      scale[i] = math.max(n > 0 ? math.sqrt(scale[i] / n) : 0, 3.0);
    }

    final centroids = {
      for (final l in labels)
        if (used(l).isNotEmpty) l: _centroid(used(l)),
    };

    final words = <WordReport>[];
    for (final l in labels) {
      final all = byLabel[l]!;
      final u = used(l);
      final refShape = [
        for (var f = 0; f < nShape; f++)
          _median([for (final t in u) t.shape[f]]),
      ];
      final refUp = [
        for (var h = 0; h < nShape ~/ 5; h++)
          _unit(_sum([for (final t in u) t.up[h]])),
      ];
      final shapeDev = {for (final t in all) t: _shapeDev(t.shape, refShape)};
      final wristDev = {
        for (final t in all)
          t: [
            for (var h = 0; h < refUp.length; h++)
              _angleDeg(t.up[h], refUp[h]),
          ].fold<double>(0, math.max),
      };
      final shapeLimit = deviationFactor *
          math.max(_median([for (final t in u) shapeDev[t]!]),
              minShapeSpreadDeg);
      final wristLimit = deviationFactor *
          math.max(_median([for (final t in u) wristDev[t]!]),
              minWristSpreadDeg);
      final calMode = _mode([for (final t in u) t.calibrationId]);

      final reports = <TakeReport>[];
      for (final t in all) {
        final issues = <TakeIssue>[];
        final (conf, guess) = _classify(t, byLabel, scale);
        if (guess != null && guess != l) {
          issues.add(TakeIssue.looksLikeOther);
        } else if (conf != null && conf < sureConfidence) {
          issues.add(TakeIssue.unsure);
        }
        if (t.size < minRows) issues.add(TakeIssue.tooShort);
        if (t.unpaired > t.rows.length * maxUnpaired) {
          issues.add(TakeIssue.otherGloveMissing);
        }
        if (u.length >= 3 && shapeDev[t]! > shapeLimit) {
          issues.add(TakeIssue.shapeOff);
        }
        if (u.length >= 3 && wristDev[t]! > wristLimit) {
          issues.add(TakeIssue.wristOff);
        }
        if (!moving.contains(l) && t.wobble > wobbleDeg) {
          issues.add(TakeIssue.wobbly);
        }
        if (t.gaps > 0) issues.add(TakeIssue.dropouts);
        if (calMode != null && t.calibrationId != calMode) {
          issues.add(TakeIssue.otherCalibration);
        }
        final bad = issues.any((i) =>
            i == TakeIssue.looksLikeOther ||
            i == TakeIssue.tooShort ||
            i == TakeIssue.shapeOff);
        reports.add(TakeReport(
          sessionId: t.sessionId,
          takeId: t.takeId,
          label: l,
          rows: t.rows.length,
          grade: bad
              ? TakeGrade.bad
              : issues.isEmpty
                  ? TakeGrade.good
                  : TakeGrade.check,
          issues: issues,
          confidence: conf,
          guess: guess,
          excluded: t.excluded,
          trimmed: t.trimmed,
          recordedAtMs: t.rows.first.timestampMs,
        ));
      }

      String? nearest;
      var veryClose = false;
      final mine = centroids[l];
      if (mine != null) {
        var best = double.infinity;
        centroids.forEach((other, c) {
          if (other == l) return;
          final d = _dist(mine, c, scale);
          if (d < best) {
            best = d;
            nearest = other;
          }
        });
        if (nearest != null) {
          final o = centroids[nearest]!;
          var fingers = 0.0;
          for (var f = 0; f < nShape; f++) {
            fingers = math.max(fingers, (mine[f] - o[f]).abs());
          }
          var wrist = 0.0;
          for (var i = nShape; i < dims; i += 3) {
            wrist = math.max(
                wrist,
                _angleDeg(_unit(mine.sublist(i, i + 3)),
                    _unit(o.sublist(i, i + 3))));
          }
          veryClose = fingers < closeFingersDeg && wrist < closeWristDeg;
        }
      }
      words.add(WordReport(
          label: l,
          takes: reports,
          moving: moving.contains(l),
          nearest: nearest,
          veryClose: veryClose));
    }
    return DatasetReview(words);
  }

  /// What Auto-clean would do: leave out every bad take. Trimming is
  /// separate (it rewrites the CSV).
  static List<ReviewSession> withoutBad(
      List<ReviewSession> sessions, DatasetReview review) {
    final bad = {
      for (final t in review.words.expand((w) => w.takes))
        if (!t.excluded && t.grade == TakeGrade.bad) '${t.sessionId}#${t.takeId}',
    };
    return [
      for (final s in sessions)
        s.copyWith(excludedTakes: {
          ...s.excludedTakes,
          for (final r in s.rows)
            if (bad.contains('${s.sessionId}#${r.takeId}')) r.takeId,
        }),
    ];
  }

  /// Leave-one-take-out: Gaussian score against every word's other takes.
  static (double?, String?) _classify(
      _Take t, Map<String, List<_Take>> byLabel, List<double> scale) {
    final logp = <String, double>{};
    byLabel.forEach((l, takes) {
      final others = [
        for (final o in takes)
          if (!o.excluded && !identical(o, t)) o,
      ];
      if (others.isEmpty) return;
      final d = _dist(t.features, _centroid(others), scale);
      logp[l] = -d * d / 2;
    });
    if (logp.isEmpty) return (null, null);
    final top = logp.values.reduce(math.max);
    final total =
        logp.values.fold<double>(0, (s, v) => s + math.exp(v - top));
    final guess = logp.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final own = logp[t.label];
    return (own == null ? null : math.exp(own - top) / total, guess.key);
  }

  static List<double> _centroid(List<_Take> takes) => [
        for (var i = 0; i < takes.first.features.length; i++)
          takes.fold<double>(0, (s, t) => s + t.features[i]) / takes.length,
      ];

  static double _dist(List<double> a, List<double> b, List<double> scale) {
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += math.pow((a[i] - b[i]) / scale[i], 2);
    }
    return math.sqrt(s);
  }

  static double _shapeDev(List<double> a, List<double> b) {
    var s = 0.0;
    for (var f = 0; f < a.length; f++) {
      s += (a[f] - b[f]).abs();
    }
    return s / a.length;
  }
}

/// One take's summary numbers. Both mode: left then right glove, from the
/// readings that have a right partner.
class _Take {
  _Take(this.sessionId, this.takeId, this.rows, this.excluded, this.trimmed,
      {bool both = false})
      : label = rows.first.label,
        calibrationId = rows.first.calibrationId {
    final paired = [
      for (final r in rows)
        if (!both || r.partner != null) r,
    ];
    size = paired.length;
    unpaired = rows.length - paired.length;
    // shortcut: a take with no right readings at all is summed against a
    // flat, level right hand; it is flagged, fix by deleting it.
    final readings = paired.isEmpty ? rows : paired;
    final hands = [
      [for (final r in readings) r],
      if (both) [for (final r in readings) r.partner ?? _flat(r)],
    ];
    shape = [
      for (final h in hands)
        for (var f = 0; f < 5; f++) _median([for (final r in h) r.angles[f]]),
    ];
    up = [];
    var spread = 0.0;
    for (final h in hands) {
      final ups = [for (final r in h) _upOf(r)];
      up.add(_unit(_sum(ups)));
      for (final a in ups) {
        for (final b in ups) {
          spread = math.max(spread, _angleDeg(a, b));
        }
      }
    }
    upSpread = spread;
    var w = 0.0;
    for (final h in hands) {
      for (var f = 0; f < 5; f++) {
        final v = [for (final r in h) r.angles[f]];
        final m = v.reduce((a, b) => a + b) / v.length;
        w += math.sqrt(
            v.fold<double>(0, (s, x) => s + (x - m) * (x - m)) / v.length);
      }
    }
    wobble = w / shape.length;
    var g = 0;
    for (var i = 1; i < rows.length; i++) {
      if (rows[i].timestampMs - rows[i - 1].timestampMs > TakeReview.gapMs) {
        g++;
      }
    }
    gaps = g;
    // Wrist as the world-up direction in degrees-sized units (1 rad ~ 57),
    // so a turn weighs about like a finger bend.
    features = [
      ...shape,
      for (final u in up)
        for (final c in u) c * 180 / math.pi,
    ];
  }

  static ReviewRow _flat(ReviewRow r) => ReviewRow(
      label: r.label,
      takeId: r.takeId,
      timestampMs: r.timestampMs,
      calibrationId: r.calibrationId,
      angles: const [0, 0, 0, 0, 0],
      rollDeg: 0,
      pitchDeg: 0);

  final String sessionId;
  final int takeId;
  final List<ReviewRow> rows;
  final bool excluded;
  final bool trimmed;
  final String label;
  final int calibrationId;
  late final List<double> shape;

  /// World-up per glove (left, then right in Both mode).
  late final List<List<double>> up;

  /// Readings used (Both mode: those with a right partner).
  late final int size;
  late final int unpaired;
  late final double upSpread;
  late final double wobble;
  late final int gaps;
  late final List<double> features;
}

/// World-up in the hand frame (train.py _up_path): no wrap, no drift.
List<double> _upOf(ReviewRow r) {
  final roll = r.rollDeg * math.pi / 180;
  final pitch = r.pitchDeg * math.pi / 180;
  return [
    math.sin(pitch),
    math.cos(pitch) * math.sin(roll),
    math.cos(pitch) * math.cos(roll),
  ];
}

List<double> _sum(List<List<double>> vs) => [
      for (var i = 0; i < 3; i++) vs.fold<double>(0, (s, v) => s + v[i]),
    ];

List<double> _unit(List<double> v) {
  final n = math.sqrt(v.fold<double>(0, (s, x) => s + x * x));
  return n == 0 ? const [0, 0, 1] : [for (final x in v) x / n];
}

double _angleDeg(List<double> a, List<double> b) {
  var dot = 0.0;
  for (var i = 0; i < 3; i++) {
    dot += a[i] * b[i];
  }
  return math.acos(dot.clamp(-1.0, 1.0)) * 180 / math.pi;
}

double _median(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

int? _mode(List<int> v) {
  if (v.isEmpty) return null;
  final counts = <int, int>{};
  for (final x in v) {
    counts[x] = (counts[x] ?? 0) + 1;
  }
  return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
}
