import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/ui/widgets/hand3d/hand_mesh.dart';
import 'package:talkhimik_app/ui/widgets/hand3d/hand_orientation.dart';
import 'package:talkhimik_app/ui/widgets/hand3d/hand_renderer.dart';

void main() {
  const flat = [0.0, 0.0, 0.0, 0.0, 0.0];

  test('triangle budget: full and compact stay light enough for 60 fps', () {
    final full = HandMesh.build(flat, left: false);
    final compact = HandMesh.build(flat, left: false, compact: true);
    // Measured: full 2764, compact 1132 (was 2420 / 1100 before).
    expect(full.triangleCount, lessThanOrEqualTo(3200));
    expect(compact.triangleCount, lessThanOrEqualTo(1400));
    expect(compact.triangleCount, lessThan(full.triangleCount));
  });

  test('per-vertex data lines up with the vertices', () {
    final m = HandMesh.build(flat, left: false);
    expect(m.normals, hasLength(m.vertices.length));
    expect(m.nail, hasLength(m.vertices.length));
    expect(m.nail.where((n) => n), isNotEmpty); // fingernails exist
    for (final n in m.normals) {
      expect(n.length, anyOf(closeTo(1, 1e-6), 0)); // unit (or a pole)
    }
  });

  test('a 90° bend curls the fingertip toward the palm side', () {
    for (var f = 1; f < 5; f++) {
      final straight = HandMesh.build(flat, left: false).tips[f];
      final bent = HandMesh.build(
              [for (var i = 0; i < 5; i++) i == f ? 90.0 : 0.0],
              left: false)
          .tips[f];
      // −Z is the palm side (a full curl tucks the tip just under the
      // palm); the tip also comes back toward the wrist.
      expect(bent.z, lessThan(straight.z - 0.1), reason: 'finger $f');
      expect(bent.x, lessThan(straight.x - 0.3), reason: 'finger $f');
    }
  });

  test('the left hand mirrors the right across Y', () {
    final r = HandMesh.build([10, 20, 30, 40, 50], left: false);
    final l = HandMesh.build([10, 20, 30, 40, 50], left: true);
    for (var i = 0; i < 5; i++) {
      expect(l.tips[i].x, closeTo(r.tips[i].x, 1e-9));
      expect(l.tips[i].y, closeTo(-r.tips[i].y, 1e-9));
      expect(l.tips[i].z, closeTo(r.tips[i].z, 1e-9));
    }
  });

  test('zoom enlarges the projected hand', () {
    final tip = HandMesh.build(flat, left: false).tips[2];
    const size = Size(200, 200);
    Offset proj(double zoom) {
      final p = HandProjector(size, Quat.identity, zoom: zoom);
      return p.project(p.toView(tip));
    }

    const c = Offset(100, 100);
    expect((proj(1.6) - c).distance,
        closeTo((proj(1) - c).distance * 1.6, 1e-6));
  });
}
