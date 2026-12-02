import 'dart:math' as math;

import 'hand_orientation.dart';

const _deg = math.pi / 180;

/// How one flex reading (0–90°) spreads over a finger's three joints
/// (MCP, PIP, DIP). PIP leads and DIP lags in a natural curl; the glove has
/// one sensor per finger, so the split is fixed.
const fingerJointRatios = [1.0, 1.1, 0.7];

/// Anatomical joint limits (degrees) for MCP / PIP / DIP.
const fingerJointLimits = [90.0, 100.0, 70.0];

/// Thumb: CMC barely moves, MCP and IP do most of the curl.
const thumbJointRatios = [0.3, 0.6, 0.8];
const thumbJointLimits = [30.0, 60.0, 80.0];

/// Rig for one digit in the RIGHT-hand body frame (palm center = origin,
/// units ≈ palm length).
class _Digit {
  const _Digit(this.base, this.frame, this.lengths, this.radii);

  final Vec3 base;
  final Quat frame;
  final List<double> lengths; // 3 segments, base → tip
  final List<double> radii; // 4 joint radii, base → tip
}

final _digits = <_Digit>[
  // Thumb: anchored at the CMC on the radial side, turned forward-out and
  // rolled so its flexion axis curls it across the palm toward the pinky.
  _Digit(
    const Vec3(-0.18, 0.36, -0.06),
    Quat.axisAngle(Vec3.unitZ, 45 * _deg) *
        Quat.axisAngle(Vec3.unitY, 8 * _deg) *
        Quat.axisAngle(Vec3.unitX, -40 * _deg),
    const [0.36, 0.30, 0.25],
    const [0.13, 0.11, 0.095, 0.08],
  ),
  // Pointer, middle, ring, pinky: slight splay about Z.
  _Digit(const Vec3(0.50, 0.30, 0), Quat.axisAngle(Vec3.unitZ, 8 * _deg),
      const [0.44, 0.26, 0.19], const [0.095, 0.085, 0.075, 0.065]),
  _Digit(const Vec3(0.54, 0.10, 0), Quat.identity, const [0.49, 0.30, 0.21],
      const [0.10, 0.088, 0.078, 0.067]),
  _Digit(const Vec3(0.51, -0.10, 0), Quat.axisAngle(Vec3.unitZ, -6 * _deg),
      const [0.46, 0.28, 0.20], const [0.095, 0.083, 0.073, 0.063]),
  _Digit(const Vec3(0.44, -0.29, 0), Quat.axisAngle(Vec3.unitZ, -14 * _deg),
      const [0.36, 0.21, 0.18], const [0.08, 0.07, 0.062, 0.055]),
];

/// Palm + wrist profile along X: (x, half-width, half-thickness). Wider
/// at the knuckles, narrowing to the wrist.
const _palmStations = [
  (-0.98, 0.0, 0.0),
  (-0.96, 0.16, 0.08),
  (-0.91, 0.24, 0.13),
  (-0.80, 0.27, 0.145),
  (-0.62, 0.30, 0.15),
  (-0.45, 0.36, 0.155),
  (-0.28, 0.41, 0.16),
  (-0.08, 0.44, 0.16),
  (0.12, 0.455, 0.155),
  (0.30, 0.46, 0.15),
  (0.44, 0.455, 0.14),
  (0.53, 0.43, 0.13), // knuckle ridge
  (0.59, 0.38, 0.11),
  (0.63, 0.29, 0.085),
  (0.655, 0.16, 0.05),
  (0.665, 0.0, 0.0),
];

/// Thenar pad (the muscle at the thumb's base, palm side): a soft ellipsoid
/// in the palm frame. (x along the pad, half-width, half-thickness).
const _thenarStations = [
  (-0.26, 0.0, 0.0),
  (-0.22, 0.10, 0.06),
  (-0.12, 0.16, 0.09),
  (0.0, 0.18, 0.10),
  (0.12, 0.15, 0.085),
  (0.21, 0.08, 0.05),
  (0.24, 0.0, 0.0),
];
final _thenarOrigin = const Vec3(-0.18, 0.22, -0.07);
final _thenarFrame = Quat.axisAngle(Vec3.unitZ, 35 * _deg);

/// Finger cross-section: a little wider than thick, like a real finger.
const _fingerWidth = 1.2;
const _fingerThickness = 0.98;

/// Knuckle rings are this much fatter than the finger around them.
const _knuckleBulge = 1.07;

/// Every vertex stays within this distance of the origin (fit-to-canvas).
const handBoundingRadius = 1.65;

/// Triangle part ids: [palmPart] for palm/wrist, 0..4 for the fingers.
const palmPart = -1;

/// A posed hand in the BODY frame. Triangles wind counter-clockwise seen
/// from outside, so the renderer can cull back faces. Each finger is ONE
/// continuous tube (rings at the joints are angled halfway between the two
/// bones, like skin), so bends read as smooth curls; [normals] are
/// per-vertex for smooth shading.
class HandMesh {
  HandMesh._(this.vertices, this.normals, this.nail, this.indices, this.parts,
      this.tips, this.bases);

  final List<Vec3> vertices;

  /// Unit outward normal per vertex (area-weighted average of its faces).
  final List<Vec3> normals;

  /// Per vertex: true on the fingernail (back of the fingertip).
  final List<bool> nail;

  /// Three vertex indices per triangle.
  final List<int> indices;

  /// Part id per triangle ([palmPart] or a finger index).
  final List<int> parts;

  /// Fingertip and finger-base (MCP) points, thumb..pinky.
  final List<Vec3> tips;
  final List<Vec3> bases;

  int get triangleCount => parts.length;

  /// Poses the rig from flex angles (thumb..pinky, 0–90°). The left hand is
  /// the right hand mirrored across Y — the rotation math is shared.
  static HandMesh build(List<double> fingerDeg,
      {required bool left, bool compact = false}) {
    final b = _Builder(compact ? 7 : 14, compact ? 12 : 22);
    b.lathe(Vec3.zero, Quat.identity, _palmStations, palmPart, b.palmSides,
        0.7);
    b.lathe(_thenarOrigin, _thenarFrame, _thenarStations, palmPart,
        compact ? 6 : 12, 1);

    final tips = <Vec3>[];
    final bases = <Vec3>[];
    for (var i = 0; i < 5; i++) {
      final d = _digits[i];
      final ratios = i == 0 ? thumbJointRatios : fingerJointRatios;
      final limits = i == 0 ? thumbJointLimits : fingerJointLimits;
      final flex = fingerDeg[i].clamp(0.0, 90.0);
      // Bone frames: frames[j] orients bone j; joints[j] is where it starts.
      final frames = <Quat>[];
      final joints = <Vec3>[d.base];
      var frame = d.frame;
      for (var j = 0; j < 3; j++) {
        final joint = math.min(flex * ratios[j], limits[j]) * _deg;
        // +rotation about local Y swings the tip toward −Z (the palm).
        frame = frame * Quat.axisAngle(Vec3.unitY, joint);
        frames.add(frame);
        joints.add(joints.last + frame.rotate(Vec3.unitX) * d.lengths[j]);
      }
      bases.add(d.base);
      tips.add(joints[3] + frames[2].rotate(Vec3.unitX) * d.radii[3]);
      b.finger(joints, frames, d.lengths, d.radii, i, compact: compact);
    }

    final normals = b.normals();
    if (!left) {
      return HandMesh._(b.vertices, normals, b.nail, b.indices, b.parts, tips,
          bases);
    }
    Vec3 m(Vec3 v) => Vec3(v.x, -v.y, v.z);
    final idx = List<int>.of(b.indices);
    for (var t = 0; t < idx.length; t += 3) {
      // A mirror flips handedness: swap two corners to keep outward winding.
      final s = idx[t + 1];
      idx[t + 1] = idx[t + 2];
      idx[t + 2] = s;
    }
    return HandMesh._(
        [for (final v in b.vertices) m(v)],
        [for (final n in normals) m(n)],
        b.nail,
        idx,
        b.parts,
        [for (final v in tips) m(v)],
        [for (final v in bases) m(v)]);
  }
}

class _Builder {
  _Builder(this.sides, this.palmSides);

  final int sides;
  final int palmSides;

  final vertices = <Vec3>[];
  final nail = <bool>[];
  final indices = <int>[];
  final parts = <int>[];

  /// Adds one ring of [n] vertices around [center] in the plane of the
  /// frame's local Y/Z (superellipse exponent [e]); returns its first index.
  int _ring(Vec3 center, Quat frame, double ry, double rz, int n, double e,
      {bool Function(double phi)? nailAt}) {
    final ay = frame.rotate(Vec3.unitY);
    final az = frame.rotate(Vec3.unitZ);
    double se(double v) => v.sign * math.pow(v.abs(), e).toDouble();
    final start = vertices.length;
    for (var k = 0; k < n; k++) {
      final phi = 2 * math.pi * k / n;
      vertices.add(
          center + ay * (se(math.cos(phi)) * ry) + az * (se(math.sin(phi)) * rz));
      nail.add(nailAt?.call(phi) ?? false);
    }
    return start;
  }

  /// Quads between consecutive rings (same vertex count, same phase).
  void _stitch(List<int> rings, int n, int part) {
    for (var i = 0; i < rings.length - 1; i++) {
      for (var k = 0; k < n; k++) {
        final a = rings[i] + k;
        final b = rings[i] + (k + 1) % n;
        final c = rings[i + 1] + k;
        final d = rings[i + 1] + (k + 1) % n;
        // Ring tangent × axis points outward (see hand_orientation axes).
        indices.addAll([a, b, c, b, d, c]);
        parts..add(part)..add(part);
      }
    }
  }

  /// Rings of elliptic (superellipse [e]) cross-section at each station
  /// along local X, stitched into quads.
  void lathe(Vec3 origin, Quat frame, List<(double, double, double)> stations,
      int part, int n, double e) {
    final ax = frame.rotate(Vec3.unitX);
    _stitch([
      for (final (x, ry, rz) in stations) _ring(origin + ax * x, frame, ry, rz, n, e)
    ], n, part);
  }

  /// One continuous finger: a rounded base, two rings per bone, a fatter
  /// ring at each joint angled halfway between its two bones, and a
  /// rounded tip whose back carries the nail.
  void finger(List<Vec3> joints, List<Quat> frames, List<double> lengths,
      List<double> radii, int part, {required bool compact}) {
    final n = sides;
    final rings = <int>[];
    void ring(Vec3 c, Quat f, double r, {bool nailed = false}) =>
        rings.add(_ring(c, f, r * _fingerWidth, r * _fingerThickness, n, 1,
            // Back of the finger is +Z (the palm is −Z).
            nailAt: nailed ? (phi) => math.sin(phi) > 0.6 : null));

    // Rounded base, inside the palm.
    final x0 = frames[0].rotate(Vec3.unitX);
    for (final a in const [0.0, 50.0]) {
      final r = radii[0] * math.sin(a * _deg);
      ring(joints[0] - x0 * (radii[0] * math.cos(a * _deg)), frames[0],
          math.max(r, 1e-4));
    }
    for (var j = 0; j < 3; j++) {
      final x = frames[j].rotate(Vec3.unitX);
      double r(double t) => radii[j] + (radii[j + 1] - radii[j]) * t;
      if (j > 0) {
        // Knuckle: halfway orientation, slightly fatter.
        ring(joints[j], frames[j - 1].slerpTo(frames[j], 0.5),
            radii[j] * _knuckleBulge);
      } else {
        ring(joints[0], frames[0], radii[0]);
      }
      final inner = compact ? const [0.5] : const [0.2, 0.8];
      for (final t in inner) {
        ring(joints[j] + x * (lengths[j] * t), frames[j], r(t),
            nailed: j == 2 && t >= 0.75);
      }
    }
    // Fingertip: slightly flattened dome; the nail covers its back.
    final xt = frames[2].rotate(Vec3.unitX);
    final rt = radii[3];
    ring(joints[3], frames[2], rt, nailed: true);
    for (final a in compact ? const [55.0, 90.0] : const [35.0, 62.0, 90.0]) {
      final r = rt * math.cos(a * _deg);
      ring(joints[3] + xt * (rt * 0.9 * math.sin(a * _deg)), frames[2],
          math.max(r, 1e-4),
          nailed: a < 70);
    }
    _stitch(rings, n, part);
  }

  /// Area-weighted vertex normals from the (outward-wound) faces.
  List<Vec3> normals() {
    final acc = List<Vec3>.filled(vertices.length, Vec3.zero);
    for (var t = 0; t < indices.length; t += 3) {
      final ia = indices[t], ib = indices[t + 1], ic = indices[t + 2];
      final n = (vertices[ib] - vertices[ia]).cross(vertices[ic] - vertices[ia]);
      acc[ia] = acc[ia] + n;
      acc[ib] = acc[ib] + n;
      acc[ic] = acc[ic] + n;
    }
    return [for (final n in acc) n.normalized];
  }
}
