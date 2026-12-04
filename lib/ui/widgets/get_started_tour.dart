import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/strings/app_strings.dart';
import '../../core/theme/motion.dart';

/// The real widgets the Get started tour points at. Each is wrapped in a
/// KeyedSubtree with one of these keys where it is built (Home, the shell's
/// Calibrate tab); a key with no widget on screen falls back to a centered card.
abstract final class GuideTargets {
  static final connect = GlobalKey(debugLabel: 'guide-connect');
  static final status = GlobalKey(debugLabel: 'guide-status');
  static final settings = GlobalKey(debugLabel: 'guide-settings');
  static final more = GlobalKey(debugLabel: 'guide-more');
  static final transcript = GlobalKey(debugLabel: 'guide-transcript');
  static final help = GlobalKey(debugLabel: 'guide-help');
}

/// One stop: the widget to spotlight (null = centered card) and its text.
typedef TourStop = ({GlobalKey? target, TourText text});

List<TourStop> getStartedStops(GuideText t) => [
      (target: null, text: t.welcome),
      (target: null, text: t.charge),
      (target: GuideTargets.connect, text: t.connect),
      (target: GuideTargets.status, text: t.status),
      (target: GuideTargets.settings, text: t.settings),
      (target: GuideTargets.more, text: t.calibrate),
      (target: GuideTargets.transcript, text: t.transcript),
      (target: GuideTargets.help, text: t.help),
    ];

/// Shows the tour over the current screen and marks it seen when it
/// closes (Done, Skip, or the system back button).
Future<void> showGetStartedTour(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(settingsServiceProvider);
  // Read the stored value, not the controller: on first launch the tour
  // opens before the settings controller has finished loading.
  final text = GuideText.of(await settings.guideLanguage());
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      fullscreenDialog: true,
      transitionDuration: TalkhimikMotion.of(context)
          .resolve(context, TalkhimikMotion.values.quick),
      reverseTransitionDuration: TalkhimikMotion.of(context)
          .resolve(context, TalkhimikMotion.values.quick),
      pageBuilder: (_, _, _) =>
          GetStartedTour(stops: getStartedStops(text), text: text),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
  await settings.setGetStartedSeen(true);
}

/// Coach-mark overlay: dims the screen, cuts a glowing hole around the
/// current stop's real widget, and shows a speech bubble with Back / Next /
/// Skip. The screen underneath cannot be tapped while the tour is open, so
/// it never navigates away halfway.
class GetStartedTour extends StatefulWidget {
  const GetStartedTour({super.key, required this.stops, required this.text});

  final List<TourStop> stops;
  final GuideText text;

  static const nextKey = Key('tour-next');
  static const backKey = Key('tour-back');
  static const skipKey = Key('tour-skip');
  static const bubbleKey = Key('tour-bubble');
  static const spotlightKey = Key('tour-spotlight');

  @override
  State<GetStartedTour> createState() => _GetStartedTourState();
}

class _GetStartedTourState extends State<GetStartedTour>
    with SingleTickerProviderStateMixin {
  int _index = 0;

  // The ring grows in once per stop, then stays still (no endless pulse:
  // screens and tests settle).
  late final AnimationController _ring = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _showRing();
  }

  void _showRing() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _ring.value = 1;
    } else {
      _ring.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  void _go(int index) {
    setState(() => _index = index);
    _showRing();
  }

  /// The stop's widget rectangle in this overlay's coordinates, or null
  /// when it is not on screen.
  Rect? _targetRect() {
    final target = widget.stops[_index].target;
    final box = target?.currentContext?.findRenderObject();
    final self = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (self is! RenderBox || !self.hasSize) return null;
    final topLeft = box.localToGlobal(Offset.zero);
    final local = self.globalToLocal(topLeft);
    return (local & box.size).inflate(6);
  }

  @override
  Widget build(BuildContext context) {
    final stop = widget.stops[_index];
    final last = _index == widget.stops.length - 1;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final t = widget.text;

    return Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(builder: (context, constraints) {
          // Layout first, then measure: the target rect needs our own box.
          final rect = _targetRectOrNull();
          final size = constraints.biggest;

          final bubble = ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 480, maxHeight: size.height * 0.5),
            child: Card(
              key: GetStartedTour.bubbleKey,
              elevation: 8,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.stepOf(_index + 1, widget.stops.length),
                        style: text.labelMedium
                            ?.copyWith(color: scheme.primary)),
                    const SizedBox(height: 4),
                    Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(stop.text.title, style: text.titleLarge),
                          const SizedBox(height: 8),
                          Text(stop.text.body, style: text.bodyLarge),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!last)
                          TextButton(
                            key: GetStartedTour.skipKey,
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(t.skip),
                          ),
                        if (_index > 0)
                          OutlinedButton(
                            key: GetStartedTour.backKey,
                            onPressed: () => _go(_index - 1),
                            child: Text(t.back),
                          ),
                        FilledButton(
                          key: GetStartedTour.nextKey,
                          onPressed: last
                              ? () => Navigator.of(context).pop()
                              : () => _go(_index + 1),
                          child: Text(last ? t.done : t.next),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );

          // Bubble on the roomier side of the spotlight; centered if none.
          final Widget placed;
          if (rect == null) {
            placed = Center(
                child: Padding(
                    padding: const EdgeInsets.all(16), child: bubble));
          } else if (rect.center.dy > size.height / 2) {
            placed = Positioned(
              left: 16,
              right: 16,
              bottom: math.max(16, size.height - rect.top + 12),
              child: Center(child: bubble),
            );
          } else {
            placed = Positioned(
              left: 16,
              right: 16,
              top: math.min(rect.bottom + 12, size.height - 16),
              child: Center(child: bubble),
            );
          }

          return Stack(
            children: [
              // Swallows taps on the screen underneath.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: AnimatedBuilder(
                    animation: _ring,
                    builder: (context, _) => CustomPaint(
                      key: GetStartedTour.spotlightKey,
                      painter: SpotlightPainter(
                        hole: rect,
                        progress: _ring.value,
                        scrim: Colors.black.withValues(alpha: 0.6),
                        ring: scheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
              placed,
            ],
          );
        }),
    );
  }

  // The first build has no size yet; measure after layout and rebuild.
  Rect? _measured;
  int _measuredFor = -1;

  Rect? _targetRectOrNull() {
    if (_measuredFor != _index) {
      _measuredFor = _index;
      _measured = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final r = _targetRect();
        if (r != _measured) setState(() => _measured = r);
      });
    }
    return _measured;
  }
}

/// Dark scrim with a rounded hole and a glowing ring around [hole].
class SpotlightPainter extends CustomPainter {
  SpotlightPainter({
    required this.hole,
    required this.progress,
    required this.scrim,
    required this.ring,
  });

  final Rect? hole;
  final double progress;
  final Color scrim;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(full, Paint()..color = scrim);
      return;
    }
    final rr = RRect.fromRectAndRadius(h, const Radius.circular(14));
    canvas.drawPath(
      Path.combine(PathOperation.difference, full, Path()..addRRect(rr)),
      Paint()..color = scrim,
    );
    // Glow, then a crisp ring that grows in from slightly larger.
    final grow = rr.inflate(10 * (1 - progress));
    canvas.drawRRect(
      grow,
      Paint()
        ..color = ring.withValues(alpha: 0.45 * progress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRRect(
      grow,
      Paint()
        ..color = ring.withValues(alpha: progress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(SpotlightPainter old) =>
      old.hole != hole ||
      old.progress != progress ||
      old.scrim != scrim ||
      old.ring != ring;
}
