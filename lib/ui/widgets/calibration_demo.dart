import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/models/telemetry_packet.dart';
import 'hand_view.dart';

/// What the calibration demo hand shows.
enum DemoAction {
  /// Wizard waiting for step 1: relax onto the table.
  start,

  /// Odd wizard step: the finger lifts a little, then rests straight.
  flat,

  /// Even wizard step: the finger bends down to 90° and holds.
  bend,

  /// Motion sensor: stillness check (glove resting still on a table).
  still,

  /// Motion sensor Pose 1: palm down, fingers forward, level.
  pose1,

  /// Motion sensor Pose 2: fingers pointing straight up.
  pose2,
}

/// The demo's pose at cycle time [t] (0..1). Pure, so tests can check
/// every step without pumping frames.
HandPose demoPoseAt(DemoAction action, double t, GloveHand hand,
    {int finger = 0, bool emphasize = false}) {
  double ease(double from, double to, double a, double b) {
    if (t <= a) return from;
    if (t >= b) return to;
    final x = Curves.easeInOut.transform((t - a) / (b - a));
    return from + (to - from) * x;
  }

  List<double> fingers(double deg) =>
      [for (var i = 0; i < 5; i++) i == finger ? deg : 0.0];

  switch (action) {
    case DemoAction.start:
      final relax = t < 0.5 ? ease(25, 0, 0.1, 0.5) : 0.0;
      return HandPose(
          fingerDeg: List.filled(5, relax), handedness: hand);
    case DemoAction.flat:
      // Lift a little so the eye finds the finger, then lay it straight.
      final deg = t < 0.25 ? ease(0, 35, 0, 0.25) : ease(35, 0, 0.25, 0.5);
      return HandPose(fingerDeg: fingers(deg), handedness: hand);
    case DemoAction.bend:
      // Rest → bend → hold (longer when the glove asked to bend further).
      final release = emphasize ? 0.95 : 0.85;
      final deg = t < release ? ease(0, 90, 0.15, 0.45) : ease(90, 0, release, 1);
      return HandPose(fingerDeg: fingers(deg), handedness: hand);
    case DemoAction.still:
      return HandPose(fingerDeg: List.filled(5, 0), handedness: hand);
    case DemoAction.pose1:
      return HandPose(
          fingerDeg: List.filled(5, 0),
          pitchDeg: ease(35, 0, 0, 0.5),
          handedness: hand);
    case DemoAction.pose2:
      final pitch = t < 0.9 ? ease(0, 90, 0.2, 0.6) : ease(90, 0, 0.9, 1);
      return HandPose(
          fingerDeg: List.filled(5, 0), pitchDeg: pitch, handedness: hand);
  }
}

/// The pose to hold once the loops end, and the only pose under reduce
/// motion: the instruction's target.
HandPose demoHoldPose(DemoAction action, GloveHand hand, {int finger = 0}) =>
    switch (action) {
      DemoAction.bend => demoPoseAt(action, 0.6, hand, finger: finger),
      DemoAction.pose2 => demoPoseAt(action, 0.7, hand, finger: finger),
      _ => demoPoseAt(action, 1, hand, finger: finger),
    };

/// Looping "do this" hand: plays [loops] cycles, then holds the target
/// pose with a Replay button. Finite on purpose — like [HandView], it
/// stops animating so screens (and tests) settle and no battery is
/// spent. Restarts whenever the instruction changes. Never reads the glove.
class CalibrationDemo extends StatefulWidget {
  const CalibrationDemo({
    super.key,
    required this.action,
    required this.hand,
    this.finger = 0,
    this.emphasize = false,
    this.size,
    this.compact = false,
    required this.semanticsLabel,
    required this.replayLabel,
  });

  final DemoAction action;
  final GloveHand hand;
  final int finger;
  final bool emphasize;
  final double? size;
  final bool compact;
  final String semanticsLabel;
  final String replayLabel;

  static const cycle = Duration(milliseconds: 2600);
  static const loops = 3;

  @override
  State<CalibrationDemo> createState() => _CalibrationDemoState();
}

class _CalibrationDemoState extends State<CalibrationDemo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: CalibrationDemo.cycle);
  bool _finished = false;
  bool _started = false;

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _play();
    }
  }

  @override
  void didUpdateWidget(CalibrationDemo old) {
    super.didUpdateWidget(old);
    if (old.action != widget.action ||
        old.finger != widget.finger ||
        old.emphasize != widget.emphasize ||
        old.hand != widget.hand) {
      _play();
    }
  }

  void _play() {
    _controller.stop();
    _controller.value = 0;
    if (_reduceMotion) {
      _finished = true;
      return;
    }
    _finished = false;
    _controller
        .repeat(count: CalibrationDemo.loops)
        .orCancel
        .then((_) {
          if (mounted) setState(() => _finished = true);
        }, onError: (_) {}); // cancelled by a restart or dispose
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _showsFinger =>
      widget.action == DemoAction.flat || widget.action == DemoAction.bend;

  @override
  Widget build(BuildContext context) {
    final hold =
        demoHoldPose(widget.action, widget.hand, finger: widget.finger);
    return Semantics(
      container: true,
      label: widget.semanticsLabel,
      child: Stack(
        children: [
          // The demo's own label replaces HandView's live-angle readout.
          ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => HandView(
                key: Key('demo-hand-${widget.hand.name}'),
                target: _finished
                    ? hold
                    : demoPoseAt(widget.action, _controller.value, widget.hand,
                        finger: widget.finger, emphasize: widget.emphasize),
                highlightFinger: _showsFinger ? widget.finger : null,
                compact: widget.compact,
                size: widget.size,
                preset: HandViewPreset.calibration,
              ),
            ),
          ),
          // In the corner, so it never adds height (Capture stays put).
          if (_finished && !_reduceMotion)
            Positioned(
              top: 0,
              right: 0,
              child: IconButton.filledTonal(
                key: Key('demo-replay-${widget.hand.name}'),
                tooltip: widget.replayLabel,
                onPressed: () => setState(_play),
                icon: const Icon(Icons.replay, size: 20),
              ),
            ),
        ],
      ),
    );
  }
}

/// Demo card (left) and live "your hand" card (right), side by side; they
/// stack (demo on top) when the halves would be too small to read.
class GuidePair extends StatelessWidget {
  const GuidePair({
    super.key,
    required this.demo,
    required this.live,
    required this.badge,
    required this.yourHandLabel,
    this.title,
    this.caption = const [],
    this.compact = false,
  });

  /// Builds a hand at the given stage size (ignored when [compact]).
  final Widget Function(double? handSize) demo;
  final Widget Function(double? handSize) live;

  /// Demo card badge ("Do this").
  final String badge;
  final String yourHandLabel;

  /// The instruction, shown as the demo card's title next to the badge.
  final Widget? title;

  /// Short tip lines inside the demo card, under the hand.
  final List<Widget> caption;
  final bool compact;

  /// Below this hand size the pair stacks instead of shrinking further.
  static const minSideBySideHand = 110.0;

  /// Cap for wide screens; phones are limited by their width.
  static const maxHand = 220.0;
  static const _gap = 8.0;

  // The hand stage runs edge to edge inside the card: only the border.
  static const _chrome = 4.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bigText = MediaQuery.textScalerOf(context).scale(1) > 1.6;

    final badgeChip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(badge,
          style: text.labelSmall?.copyWith(
              color: scheme.onPrimary, fontWeight: FontWeight.bold)),
    );

    Widget demoCard(double? size) => Card(
          key: const Key('guide-demo-card'),
          margin: EdgeInsets.zero,
          color: scheme.primaryContainer.withValues(alpha: 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.primary, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [badgeChip, ?title],
                ),
              ),
              Center(child: demo(size)),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: caption,
                ),
              ),
            ],
          ),
        );

    Widget liveCard(double? size) => Card(
          key: const Key('guide-live-card'),
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Text(yourHandLabel, style: text.labelLarge),
              ),
              Center(child: live(size)),
            ],
          ),
        );

    return LayoutBuilder(builder: (context, constraints) {
      final half = (constraints.maxWidth - _gap) / 2;
      final hand = compact ? null : math.min(half - _chrome, maxHand);
      final sideBySide = compact
          ? half >= 100 + 2 * _chrome && !bigText
          : hand! >= minSideBySideHand && !bigText;
      if (sideBySide) {
        return Row(
          key: const Key('guide-pair-row'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: demoCard(hand)),
            const SizedBox(width: _gap),
            Expanded(child: liveCard(hand)),
          ],
        );
      }
      final stacked = compact
          ? null
          : math.min(constraints.maxWidth - _chrome, maxHand);
      return Column(
        key: const Key('guide-pair-column'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          demoCard(stacked),
          const SizedBox(height: _gap),
          liveCard(stacked),
        ],
      );
    });
  }
}
