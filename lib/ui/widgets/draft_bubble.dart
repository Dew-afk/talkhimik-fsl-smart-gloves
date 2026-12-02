import 'package:flutter/material.dart';

import '../../core/constants/confidence.dart';
import '../../core/strings/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/motion.dart';
import '../../domain/models/spelling_draft.dart';

/// The word being fingerspelled: letters pop in one by one inside a chat
/// bubble, a bar counts down to when it sends, and the hearing partner can
/// send now, delete the last letter, or discard it. Every animation is
/// finite (each letter pops once; the bar ends at send time).
class DraftBubble extends StatelessWidget {
  const DraftBubble({
    super.key,
    required this.draft,
    required this.largeText,
    required this.onSend,
    required this.onDelete,
    required this.onDiscard,
  });

  final SpellingDraft draft;
  final bool largeText;
  final VoidCallback onSend;
  final VoidCallback onDelete;
  final VoidCallback onDiscard;

  static const bubbleKey = Key('draft-bubble');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = TalkhimikMotion.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final style = TalkhimikText.of(context)
        .transcriptHero
        ?.copyWith(color: scheme.onSurface);
    final remaining = draft.commitAt.difference(DateTime.now());

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Semantics(
          liveRegion: true,
          label: AppStrings.draftSemantics(draft.word),
          child: Container(
            key: bubbleKey,
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              border: Border.all(color: scheme.primary, width: 1.5),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(14),
                topRight: Radius.circular(14),
                bottomLeft: Radius.circular(3),
                bottomRight: Radius.circular(14),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      for (final (i, letter) in draft.letters.indexed)
                        _PopIn(
                          key: ValueKey('draft-letter-$i-${letter.text}'),
                          duration: motion.resolve(
                              context, TalkhimikMotion.values.quick),
                          child: Text(
                            letter.text,
                            style: style?.copyWith(
                              // A doubtful letter is underlined in amber.
                              decoration: letter.level == ConfidenceLevel.high
                                  ? null
                                  : TextDecoration.underline,
                              decorationColor: AppColors.warning,
                              decorationThickness: 2,
                            ),
                          ),
                        ),
                      // Typing caret: the word is still open.
                      Text('▍',
                          style: style?.copyWith(
                              color: scheme.primary.withValues(alpha: 0.6))),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                // Countdown to send; restarts with every new letter.
                if (reduce)
                  Text(AppStrings.draftSending,
                      style: Theme.of(context).textTheme.labelSmall)
                else
                  TweenAnimationBuilder<double>(
                    key: ValueKey(draft.lastLetterAt),
                    tween: Tween(begin: 1, end: 0),
                    duration: remaining.isNegative ? Duration.zero : remaining,
                    builder: (context, v, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        key: const Key('draft-countdown'),
                        value: v,
                        minHeight: 3,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('draft-delete'),
                      tooltip: AppStrings.draftDelete,
                      icon: const Icon(Icons.backspace_outlined),
                      onPressed: onDelete,
                    ),
                    IconButton(
                      key: const Key('draft-discard'),
                      tooltip: AppStrings.draftDiscard,
                      icon: const Icon(Icons.close),
                      onPressed: onDiscard,
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonalIcon(
                      key: const Key('draft-send'),
                      onPressed: onSend,
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text(AppStrings.draftSend),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One letter popping in once (scale + fade); instant under reduce motion.
class _PopIn extends StatelessWidget {
  const _PopIn({super.key, required this.duration, required this.child});

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: duration,
        curve: Curves.easeOutBack,
        builder: (context, t, child) => Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
        ),
        child: child,
      );
}
