import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/calibration_controller.dart';
import '../../application/providers.dart';
import '../../core/strings/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/motion.dart';
import '../../data/glove/glove_connection.dart';
import '../../domain/models/calibration_table.dart';
import '../../domain/models/telemetry_packet.dart';
import '../widgets/anim.dart';
import '../widgets/calibration_demo.dart';
import '../widgets/hand_view.dart';
import '../widgets/header_band.dart';

/// Firmware-driven 10-step calibration wizard (master §4). The step shown
/// is always the glove's STATUS.calibrationStep — the app never advances
/// locally. The glove is the authority; the summary renders the mirrored
/// CAL_INFO table only.
class CalibrationScreen extends ConsumerWidget {
  const CalibrationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(calibrationControllerProvider);
    final person = ref.watch(peopleControllerProvider.select((s) => s.active));
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.calibrationTitle)),
      body: Column(
        children: [
          HeaderBand(
            title: AppStrings.calibrationTitle,
            chipLabel: state.step > 0
                ? 'step ${state.step}/10'
                : person.isEmpty
                    ? null
                    : AppStrings.calibratingFor(person),
          ),
          Expanded(
            child: switch (state.phase) {
              CalibrationPhase.idle => _Idle(state: state),
              CalibrationPhase.running => _Running(state: state),
              CalibrationPhase.done => _Done(state: state),
            },
          ),
        ],
      ),
    );
  }
}

class _Idle extends ConsumerWidget {
  const _Idle({required this.state});

  final CalibrationState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final summary =
        state.calInfo == null ? null : CalibrationTable(state.calInfo!);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(AppStrings.calibrationPickHand,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        for (final hand in const [GloveHand.left, GloveHand.right])
          Builder(builder: (context) {
            Future<void> start() async {
              await ref
                  .read(calibrationControllerProvider.notifier)
                  .loadCached(hand);
              if (context.mounted) {
                await ref
                    .read(calibrationControllerProvider.notifier)
                    .start(hand);
              }
            }

            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
                leading: CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  // The left glove's icon is mirrored, like the hand.
                  child: Transform.flip(
                    flipX: hand == GloveHand.left,
                    child: const Icon(Icons.back_hand_outlined),
                  ),
                ),
                title: Text(hand == GloveHand.left
                    ? AppStrings.leftHandLabel
                    : AppStrings.rightHandLabel),
                subtitle: Text(
                    '${AppStrings.calibrationProfileSummary}: '
                    '${summary == null ? AppStrings.calibrationNoProfile : 'cal_id ${summary.calibrationId} · fw ${summary.firmwareVersion}'}'),
                trailing: FilledButton.tonal(
                  onPressed: start,
                  child: const Text(AppStrings.calibrationStartShort),
                ),
                onTap: start,
              ),
            );
          }),
        if (summary != null) ...[
          const SizedBox(height: 12),
          _SummaryTable(table: summary),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(AppStrings.calibrationNoProfile,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        const SizedBox(height: 24),
        Text(AppStrings.mountTitle,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(AppStrings.mountIntro,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 4),
        Text(AppStrings.mountRestartNote,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        for (final hand in const [GloveHand.left, GloveHand.right])
          _MountCard(hand: hand),
      ],
    );
  }
}

/// The pose the motion-sensor demo shows: the command being run, else the
/// next one after the last success, else the stillness check. The card has
/// no step state of its own, so this follows the same signals its ghost
/// already uses (pending command, success message).
@visibleForTesting
DemoAction mountDemoAction({AppCommand? pending, String? lastOk}) =>
    switch (pending) {
      AppCommand.calibrateGyro => DemoAction.still,
      AppCommand.captureMountPose1 => DemoAction.pose1,
      AppCommand.captureMountPose2 => DemoAction.pose2,
      _ => switch (lastOk) {
          AppStrings.mountPose1Ok => DemoAction.pose2,
          AppStrings.mountGyroOk => DemoAction.pose1,
          _ => DemoAction.still,
        },
    };

/// fw 1.3.0 motion sensor (IMU mount) setup for one glove: gyro check,
/// Pose 1, Pose 2. Hidden behind a note on fw 1.2.0 gloves (no mount id).
class _MountCard extends ConsumerWidget {
  const _MountCard({required this.hand});

  final GloveHand hand;

  static Key buttonKey(GloveHand hand, AppCommand command) =>
      Key('mount-${hand.name}-${command.name}');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
        liveControllerProvider.select((l) => l.forHand(hand).status));
    final mount = ref.watch(mountCalibrationControllerProvider);
    final mine = mount.hand == hand;
    final busy = mount.pending != null;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final guide = GuideText.of(ref.watch(
        settingsControllerProvider.select((s) => s.guideLanguage)));
    final demoAction = mountDemoAction(
      pending: mine ? mount.pending : null,
      lastOk: mine && mount.succeeded ? mount.message : null,
    );
    final tip = switch (demoAction) {
      DemoAction.pose1 => guide.tipPose1,
      DemoAction.pose2 => guide.tipPose2,
      _ => guide.tipStill,
    };

    Widget step(AppCommand command, String label, String hint) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(hint, style: text.bodyMedium),
          trailing: FilledButton.tonal(
            key: buttonKey(hand, command),
            onPressed: busy
                ? null
                : () => ref
                    .read(mountCalibrationControllerProvider.notifier)
                    .run(hand, command),
            child: Text(mine && mount.pending == command
                ? AppStrings.mountWorking
                : label),
          ),
        );

    final List<Widget> body;
    if (status == null) {
      body = [Text(AppStrings.mountConnectFirst, style: text.bodyMedium)];
    } else if (status.mountCalibrationId == null) {
      body = [Text(AppStrings.mountNeedsNewFirmware, style: text.bodyMedium)];
    } else {
      body = [
        Text(
            status.mountUncalibrated
                ? AppStrings.mountStatusDefault
                : AppStrings.mountStatusDone,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        GuidePair(
          compact: true,
          badge: guide.doThis,
          yourHandLabel: guide.yourHand,
          demo: (_) => CalibrationDemo(
            action: demoAction,
            hand: hand,
            compact: true,
            semanticsLabel: guide.demoSemantics(tip),
            replayLabel: guide.replay,
          ),
          caption: [
            const SizedBox(height: 4),
            Text(tip,
                style: text.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          live: (_) => _LiveGuideHand(
            hand: hand,
            compact: true,
            // Ghost of the next pose: Pose 2 once Pose 1 reported success
            // (the controller exposes that only through its message).
            ghost: (live) => HandPose(
              fingerDeg: const [0, 0, 0, 0, 0],
              pitchDeg: mine &&
                      mount.succeeded &&
                      mount.message == AppStrings.mountPose1Ok
                  ? 90
                  : 0,
              yawDeg: live.yawDeg,
              handedness: hand,
            ),
          ),
        ),
        step(AppCommand.calibrateGyro, AppStrings.mountGyroButton,
            AppStrings.mountGyroHint),
        step(AppCommand.captureMountPose1, AppStrings.mountPose1Button,
            AppStrings.mountPose1Hint),
        step(AppCommand.captureMountPose2, AppStrings.mountPose2Button,
            AppStrings.mountPose2Hint),
        if (mine && mount.message != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: mount.succeeded
                  ? scheme.secondaryContainer
                  : scheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(mount.message!,
                style: text.bodyMedium?.copyWith(
                    color: mount.succeeded
                        ? scheme.onSecondaryContainer
                        : scheme.onErrorContainer)),
          ),
      ];
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(hand == GloveHand.left
                ? AppStrings.leftHandTitle
                : AppStrings.rightHandTitle,
                style: text.titleSmall),
            ...body,
          ],
        ),
      ),
    );
  }
}

class _Running extends ConsumerWidget {
  const _Running({required this.state});

  final CalibrationState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(calibrationControllerProvider.notifier);
    final guide = GuideText.of(ref.watch(
        settingsControllerProvider.select((s) => s.guideLanguage)));
    final finger = fingerNames[state.fingerIndex];
    final prompt = state.step == 0
        ? AppStrings.calibrationFlatPrompt(fingerNames[0])
        : state.isFlatStep
            ? AppStrings.calibrationFlatPrompt(finger)
            : AppStrings.calibrationBendPrompt(finger);
    final bendMore = state.error == AppStrings.calibrationSpanReject;
    final action = state.step == 0
        ? DemoAction.start
        : state.isFlatStep
            ? DemoAction.flat
            : DemoAction.bend;
    final tip = switch (action) {
      DemoAction.start => guide.tipStart,
      DemoAction.flat => guide.tipFlat,
      _ => bendMore ? guide.tipBendMore : guide.tipBend,
    };
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final body = ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      children: [
        // Where we are: every finger, flat then bend (driven only by
        // STATUS.step — the glove decides).
        _StepDots(step: state.step),
        const SizedBox(height: 4),
        Text(
          state.step == 0
              ? AppStrings.calibrationStart
              : AppStrings.calibrationStepOf(state.step),
          textAlign: TextAlign.center,
          style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        // Demo ("do this", with the instruction inside) beside the live
        // hand from the glove (target ghost + highlighted finger).
        GuidePair(
          badge: guide.doThis,
          yourHandLabel: guide.yourHand,
          title: Text(prompt,
              style: text.titleMedium?.copyWith(
                  color: scheme.onSurface, fontWeight: FontWeight.w600)),
          demo: (size) => CalibrationDemo(
            action: action,
            hand: state.hand,
            finger: state.fingerIndex,
            emphasize: bendMore,
            size: size,
            semanticsLabel: guide.demoSemantics('$prompt. $tip'),
            replayLabel: guide.replay,
          ),
          live: (size) => _LiveGuideHand(
            hand: state.hand,
            size: size,
            highlightFinger: state.step == 0 ? null : state.fingerIndex,
            ghost: state.step == 0
                ? null
                : (live) => live.withFinger(
                    state.fingerIndex, state.isFlatStep ? 0 : 90),
          ),
          caption: [
            const SizedBox(height: 4),
            AnimatedSwitcher(
              duration: TalkhimikMotion.of(context).resolve(
                  context, TalkhimikMotion.values.quick),
              child: Text(tip,
                  key: ValueKey(tip),
                  style: text.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
        // Error 3: one quick horizontal shake per rejection (zeroed under
        // reduce-motion via the motion tokens).
        if (state.error == AppStrings.calibrationSpanReject) ...[
          const SizedBox(height: 12),
          KeyedOneShot(
            trigger: '${state.step}-${state.error}',
            builder: (t, context) => Transform.translate(
              offset: Offset(
                  math.sin(t.value * math.pi * 4) * 6 * (1 - t.value), 0),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(state.error!,
                    style: text.bodyMedium
                        ?.copyWith(color: scheme.onErrorContainer)),
              ),
            ),
          ),
        ] else if (state.error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(state.error!,
                style: text.bodyMedium
                    ?.copyWith(color: scheme.onErrorContainer)),
          ),
        ],
      ],
    );

    // Capture and Cancel live in a bar pinned to the bottom, so they are
    // always reachable however tall the guide above grows (large text).
    return Column(
      children: [
        Expanded(child: body),
        Material(
          color: scheme.surface,
          elevation: 3,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: PressScale(
                      onTap: (state.step == 0 || state.capturePending)
                          ? null
                          : () async {
                              await ref
                                  .read(calibrationControllerProvider.notifier)
                                  .capture();
                              // Accepted captures get a light haptic tick; a
                              // rejection (error 3) stays quiet.
                              final current =
                                  ref.read(calibrationControllerProvider);
                              if (current.error !=
                                  AppStrings.calibrationSpanReject) {
                                HapticFeedback.selectionClick();
                              }
                            },
                      child: _CaptureButton(state: state, guide: guide),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton(
                      onPressed: controller.cancel,
                      child: const Text(AppStrings.calibrationAbort),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Calibration progress: one column per finger (T P M R P), each with a
/// flat and a bend pill — done, current, or still to do.
class _StepDots extends StatelessWidget {
  const _StepDots({required this.step});

  /// STATUS step 1–10 (0 = waiting for the glove).
  final int step;

  static const _initials = ['T', 'P', 'M', 'R', 'P'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget pill(int s) {
      final done = step > s;
      final current = step == s;
      return AnimatedContainer(
        duration: TalkhimikMotion.of(context)
            .resolve(context, TalkhimikMotion.values.quick),
        width: 18,
        height: 10,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          color: done
              ? scheme.primary
              : current
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(5),
          border: current ? Border.all(color: scheme.primary, width: 2) : null,
        ),
      );
    }

    return Semantics(
      label: step == 0
          ? AppStrings.calibrationStart
          : AppStrings.calibrationStepOf(step),
      child: ExcludeSemantics(
        child: Row(
          key: const Key('calibration-step-dots'),
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (var f = 0; f < 5; f++)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_initials[f],
                      style: text.labelMedium?.copyWith(
                          fontWeight: step > 0 && (step - 1) ~/ 2 == f
                              ? FontWeight.w800
                              : FontWeight.w500)),
                  const SizedBox(height: 2),
                  // Odd steps are flat, even steps bend: steps 2f+1, 2f+2.
                  Row(children: [pill(2 * f + 1), pill(2 * f + 2)]),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Capture, drawn glowing blue when it is a good moment to capture: a step
/// is running, nothing is being captured, the glove sends fresh frames,
/// and the finger being calibrated is held steady (raw sensor reading
/// barely moving over the last half second). A hint only — tapping works
/// exactly as before either way (the glove still judges every capture).
class _CaptureButton extends ConsumerStatefulWidget {
  const _CaptureButton({required this.state, required this.guide});

  final CalibrationState state;
  final GuideText guide;

  static const buttonKey = Key('calibration-capture');

  @override
  ConsumerState<_CaptureButton> createState() => _CaptureButtonState();
}

class _CaptureButtonState extends ConsumerState<_CaptureButton> {
  final List<(DateTime, int)> _samples = [];
  Timer? _expiry;

  @override
  void didUpdateWidget(_CaptureButton old) {
    super.didUpdateWidget(old);
    // A new finger starts its steadiness window from scratch.
    if (old.state.fingerIndex != widget.state.fingerIndex) _samples.clear();
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  void _onFrame(TelemetryPacket? t) {
    if (t == null) return;
    final finger = widget.state.fingerIndex;
    if (finger >= t.rawAdc.length) return;
    final now = DateTime.now();
    _samples.add((now, t.rawAdc[finger]));
    _samples.removeWhere((s) => now.difference(s.$1) > steadyWindow);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    ref.listen(
        liveControllerProvider.select((l) => l.forHand(state.hand).telemetry),
        (_, next) => _onFrame(next));
    final live = ref.watch(
        liveControllerProvider.select((l) => l.forHand(state.hand)));
    final now = DateTime.now();
    final ready = state.step > 0 &&
        !state.capturePending &&
        !live.isStaleAt(now) &&
        isSteady(_samples, now);
    // Frames can stop without a rebuild: re-check once the newest sample
    // would make the button stale. One-shot, so screens still settle.
    _expiry?.cancel();
    if (ready) {
      _expiry = Timer(steadyWindow, () {
        if (mounted) setState(() {});
      });
    }
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      value: ready ? widget.guide.captureReady : widget.guide.captureNotReady,
      child: AnimatedContainer(
        key: _CaptureButton.buttonKey,
        duration: TalkhimikMotion.of(context)
            .resolve(context, TalkhimikMotion.values.quick),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: ready
              ? [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.55),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : const [],
        ),
        child: FilledButton.icon(
          icon: const Icon(Icons.check_circle_outline),
          // The tap is handled by the PressScale around this button (as
          // before); only the colors change with readiness.
          style: ready
              ? FilledButton.styleFrom(
                  disabledBackgroundColor: scheme.primary,
                  disabledForegroundColor: scheme.onPrimary,
                )
              : null,
          label: AnimatedSwitcher(
            duration: TalkhimikMotion.of(context).resolve(
                context, TalkhimikMotion.values.instant),
            child: Text(
              state.capturePending
                  ? AppStrings.calibrationCapturing
                  : AppStrings.calibrationCapture,
              key: ValueKey(state.capturePending),
            ),
          ),
          onPressed: null,
        ),
      ),
    );
  }
}

/// How long the finger must be steady before Capture glows.
const steadyWindow = Duration(milliseconds: 500);

/// Max raw ADC spread (counts of 4095) that still counts as steady.
// shortcut: 40 counts (~1 % of range) is a first guess, not measured on
// the gloves — tune it on real hardware if the glow feels too strict/loose.
const steadyMaxSpread = 40;

/// True when [samples] (time, raw ADC) cover the last [steadyWindow] with
/// at least 4 frames and their spread is within [steadyMaxSpread].
@visibleForTesting
bool isSteady(List<(DateTime, int)> samples, DateTime now) {
  final recent = [
    for (final s in samples)
      if (now.difference(s.$1) <= steadyWindow) s.$2
  ];
  if (recent.length < 4) return false;
  final spread = recent.reduce(math.max) - recent.reduce(math.min);
  return spread <= steadyMaxSpread;
}

/// Read-only 3D hand following one glove's live telemetry, with an
/// optional target ghost built from the live pose.
class _LiveGuideHand extends ConsumerWidget {
  const _LiveGuideHand({
    required this.hand,
    this.ghost,
    this.highlightFinger,
    this.compact = false,
    this.size,
  });

  final GloveHand hand;
  final HandPose Function(HandPose live)? ghost;
  final int? highlightFinger;
  final bool compact;
  final double? size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live =
        ref.watch(liveControllerProvider.select((l) => l.forHand(hand)));
    final raw = HandPose.fromTelemetry(live.telemetry, hand,
        weakMask: live.calInfo?.weakMask ?? 0);
    // Yaw is gyro-only and drifts; ignore it here so the side view stays
    // put while the hand rests on the table (roll/pitch still shown).
    final pose = HandPose(
      fingerDeg: raw.fingerDeg,
      rollDeg: raw.rollDeg,
      pitchDeg: raw.pitchDeg,
      handedness: raw.handedness,
      invalidMask: raw.invalidMask,
      weakMask: raw.weakMask,
    );
    final view = HandView(
      key: Key('guide-hand-${hand.name}'),
      preset: HandViewPreset.calibration,
      target: pose,
      ghost: ghost?.call(pose),
      highlightFinger: highlightFinger,
      compact: compact,
      size: size,
      stale: live.isStaleAt(DateTime.now()),
      uncalibrated: live.uncalibrated,
    );
    if (compact) return view;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        view,
        _AngleChips(
          hand: hand,
          degrees: live.telemetry == null ? null : pose.fingerDeg,
          invalidMask: pose.invalidMask,
          highlight: highlightFinger,
        ),
      ],
    );
  }
}

/// Every finger's live angle under the live hand: T P M R P chips, the
/// finger being calibrated filled and bigger. Readable at a glance and
/// never on top of the hand.
class _AngleChips extends StatelessWidget {
  const _AngleChips({
    required this.hand,
    required this.degrees,
    required this.invalidMask,
    required this.highlight,
  });

  final GloveHand hand;

  /// Null while no frames arrive (shown as "–").
  final List<double>? degrees;
  final int invalidMask;
  final int? highlight;

  static const _initials = ['T', 'P', 'M', 'R', 'P'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    String value(int i) {
      if (degrees == null) return '–';
      if (invalidMask & (1 << i) != 0) return '✗';
      return '${degrees![i].round()}°';
    }

    return Padding(
      key: Key('angle-chips-${hand.name}'),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      child: Row(
        children: [
          for (var i = 0; i < 5; i++)
            Expanded(
              flex: i == highlight ? 5 : 4,
              child: Semantics(
                label: '${fingerNames[i]} ${value(i)}',
                child: ExcludeSemantics(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color: i == highlight
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_initials[i],
                            style: text.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: i == highlight
                                    ? scheme.onPrimary
                                    : scheme.onSurfaceVariant)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(value(i),
                              style: (i == highlight
                                      ? text.titleSmall
                                      : text.labelMedium)
                                  ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: i == highlight
                                          ? scheme.onPrimary
                                          : scheme.onSurface)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Done extends ConsumerWidget {
  const _Done({required this.state});

  final CalibrationState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary =
        state.calInfo == null ? null : CalibrationTable(state.calInfo!);
    return HapticOnce(
      child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Success moment: checkmark draws in once with a springy pop
        // (zeroed under reduce-motion), and the calibration id counts up.
        KeyedOneShot(
          trigger: summary?.calibrationId,
          builder: (t, context) => Transform.scale(
            scale: Curves.elasticOut.transform(t.value).clamp(0.0, 1.0),
            child: Icon(Icons.check_circle,
                size: 48, color: Theme.of(context).colorScheme.primary),
          ),
        ),
        const SizedBox(height: 8),
        Text(AppStrings.calibrationSavedTitle,
            style: Theme.of(context).textTheme.titleLarge),
        if (summary != null) ...[
          const SizedBox(height: 12),
          TweenAnimationBuilder<int>(
            tween: IntTween(begin: 0, end: summary.calibrationId),
            duration: TalkhimikMotion.of(context).resolve(
                context, TalkhimikMotion.values.standard),
            builder: (context, value, _) => Text(
              'cal_id $value'
              ' · fw ${summary.firmwareVersion}'
              ' · R_DIV ${summary.packet.rDiv.map((v) => v.toStringAsFixed(0)).join(', ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 12),
          _SummaryTable(table: summary),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () =>
              ref.read(calibrationControllerProvider.notifier).resetToIdle(),
          child: const Text(AppStrings.calibrationDone),
        ),
      ],
      ),
    );
  }
}

/// Per-finger summary: valid ✓/✗, weak ⚠, flat Ω, 90° Ω, span counts
/// (master §4.4). Source: the mirrored CAL_INFO — nothing else.
class _SummaryTable extends StatelessWidget {
  const _SummaryTable({required this.table});

  final CalibrationTable table;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(1.4),
        1: FlexColumnWidth(1),
        2: FlexColumnWidth(1.2),
        3: FlexColumnWidth(1.2),
        4: FlexColumnWidth(1),
      },
      children: [
        TableRow(children: [
          for (final h in ['Finger', 'Valid', 'Flat Ω', '90° Ω', 'Span'])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(h, style: Theme.of(context).textTheme.labelMedium),
            ),
        ]),
        for (final f in table.fingers)
          TableRow(children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(f.name),
            ),
            Text(f.valid ? '✓' : '✗',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: f.valid ? AppColors.success : scheme.error)),
            Text(f.flatOhm.toStringAsFixed(0),
                style: TalkhimikText.of(context).metric),
            Text(f.bent90Ohm.toStringAsFixed(0),
                style: TalkhimikText.of(context).metric),
            Text(f.weak ? '⚠ ${f.spanCounts}' : '${f.spanCounts}',
                style: f.weak
                    ? TalkhimikText.of(context)
                        .metric
                        ?.copyWith(color: AppColors.warning)
                    : TalkhimikText.of(context).metric),
          ]),
      ],
    );
  }
}
