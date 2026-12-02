import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/data/glove/glove_connection.dart';
import 'package:talkhimik_app/domain/models/telemetry_packet.dart';
import 'package:talkhimik_app/ui/screens/calibration_screen.dart';
import 'package:talkhimik_app/ui/widgets/calibration_demo.dart';

void main() {
  group('demo pose per wizard step', () {
    // Same mapping as CalibrationState: finger (step-1)~/2, odd = flat.
    for (var step = 1; step <= 10; step++) {
      final finger = (step - 1) ~/ 2;
      final flat = step.isOdd;
      test('step $step holds finger $finger ${flat ? 'flat' : 'at 90°'}', () {
        final pose = demoHoldPose(
            flat ? DemoAction.flat : DemoAction.bend, GloveHand.left,
            finger: finger);
        for (var i = 0; i < 5; i++) {
          final expected = (!flat && i == finger) ? 90.0 : 0.0;
          expect(pose.fingerDeg[i], closeTo(expected, 0.01),
              reason: 'finger $i');
        }
      });
    }
  });

  test('the demo follows the glove being calibrated (mirrored per hand)', () {
    expect(demoHoldPose(DemoAction.flat, GloveHand.left).handedness,
        GloveHand.left);
    expect(demoPoseAt(DemoAction.bend, 0.3, GloveHand.right).handedness,
        GloveHand.right);
  });

  test('flat lifts the finger to draw the eye, then lays it straight', () {
    expect(demoPoseAt(DemoAction.flat, 0.25, GloveHand.left, finger: 2)
        .fingerDeg[2], closeTo(35, 0.01));
    expect(demoPoseAt(DemoAction.flat, 0.7, GloveHand.left, finger: 2)
        .fingerDeg[2], 0);
  });

  test('"bend further" holds the full bend longer', () {
    final normal = demoPoseAt(DemoAction.bend, 0.9, GloveHand.left);
    final more =
        demoPoseAt(DemoAction.bend, 0.9, GloveHand.left, emphasize: true);
    expect(normal.fingerDeg[0], lessThan(90));
    expect(more.fingerDeg[0], 90);
  });

  test('motion sensor poses: level for Pose 1, fingers up for Pose 2', () {
    expect(demoHoldPose(DemoAction.pose1, GloveHand.left).pitchDeg, 0);
    expect(demoHoldPose(DemoAction.pose2, GloveHand.left).pitchDeg, 90);
    expect(demoHoldPose(DemoAction.still, GloveHand.left).pitchDeg, 0);
  });

  test('mount demo follows the pose the card asks for', () {
    expect(mountDemoAction(), DemoAction.still);
    expect(mountDemoAction(pending: AppCommand.calibrateGyro),
        DemoAction.still);
    expect(mountDemoAction(pending: AppCommand.captureMountPose1),
        DemoAction.pose1);
    expect(mountDemoAction(pending: AppCommand.captureMountPose2),
        DemoAction.pose2);
    expect(mountDemoAction(lastOk: AppStrings.mountGyroOk), DemoAction.pose1);
    expect(mountDemoAction(lastOk: AppStrings.mountPose1Ok), DemoAction.pose2);
    expect(mountDemoAction(lastOk: AppStrings.mountSaved), DemoAction.still);
  });

  group('capture steadiness', () {
    final now = DateTime(2026, 12, 2, 10);
    List<(DateTime, int)> frames(List<int> adc) => [
          for (final (i, v) in adc.indexed)
            (now.subtract(Duration(milliseconds: 50 * (adc.length - 1 - i))), v),
        ];

    test('steady when the finger barely moves over half a second', () {
      expect(isSteady(frames([2000, 2010, 2005, 2015, 2008]), now), isTrue);
    });
    test('not steady while the finger moves', () {
      expect(isSteady(frames([2000, 2100, 1950, 2200, 2050]), now), isFalse);
    });
    test('not steady with too few frames', () {
      expect(isSteady(frames([2000, 2001, 2002]), now), isFalse);
    });
    test('old frames do not count', () {
      final old = [
        for (var i = 0; i < 6; i++)
          (now.subtract(Duration(milliseconds: 600 + i * 50)), 2000),
      ];
      expect(isSteady(old, now), isFalse);
    });
  });
}
