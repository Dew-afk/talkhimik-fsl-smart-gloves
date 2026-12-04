import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/strings/app_strings.dart';
import '../../domain/dataset/take_review.dart';
import '../../domain/models/telemetry_packet.dart';

String _keyOf(TakeReport t) => '${t.sessionId}#${t.takeId}';

/// Review recordings before training: every take graded, with fixes.
/// Long-press a take to select several and act on them at once.
class DatasetReviewScreen extends ConsumerStatefulWidget {
  const DatasetReviewScreen({super.key});

  static const minTakes = 10;

  @override
  ConsumerState<DatasetReviewScreen> createState() =>
      _DatasetReviewScreenState();
}

class _DatasetReviewScreenState extends ConsumerState<DatasetReviewScreen> {
  final Set<String> _selected = {};

  void _toggle(TakeReport t) => setState(() {
        if (!_selected.remove(_keyOf(t))) _selected.add(_keyOf(t));
      });

  List<TakeReport> _selectedTakes() => [
        for (final t in ref
            .read(datasetReviewControllerProvider)
            .review
            .words
            .expand((w) => w.takes))
          if (_selected.contains(_keyOf(t))) t,
      ];

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(datasetReviewControllerProvider);
    final ctrl = ref.read(datasetReviewControllerProvider.notifier);
    final review = state.review;
    final mean = review.meanConfidence;
    final text = Theme.of(context).textTheme;
    final selecting = _selected.isNotEmpty;

    return Scaffold(
      appBar: selecting
          ? AppBar(
              leading: IconButton(
                tooltip: AppStrings.reviewClearSelection,
                icon: const Icon(Icons.close),
                onPressed: () => setState(_selected.clear),
              ),
              title: Text(AppStrings.reviewSelected(_selected.length)),
              actions: [
                IconButton(
                  key: const Key('review-selected-exclude'),
                  tooltip: AppStrings.reviewExclude,
                  icon: const Icon(Icons.block),
                  onPressed: () => _bulk(() =>
                      ctrl.setExcluded(_selectedTakes(), true)),
                ),
                IconButton(
                  key: const Key('review-selected-include'),
                  tooltip: AppStrings.reviewInclude,
                  icon: const Icon(Icons.restore),
                  onPressed: () => _bulk(() =>
                      ctrl.setExcluded(_selectedTakes(), false)),
                ),
                IconButton(
                  key: const Key('review-selected-delete'),
                  tooltip: AppStrings.reviewDelete,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await _confirmDelete(context, _selected.length)) {
                      await _bulk(() => ctrl.deleteAll(_selectedTakes()));
                    }
                  },
                ),
              ],
            )
          : AppBar(title: const Text(AppStrings.reviewTitle)),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(AppStrings.reviewFor(state.person), style: text.titleMedium),
          const SizedBox(height: 4),
          Text('${AppStrings.reviewHelp} ${AppStrings.reviewSelectHint}',
              style: text.bodySmall),
          const SizedBox(height: 8),
          SegmentedButton<GloveHand?>(
            segments: const [
              ButtonSegment(
                  value: GloveHand.left, label: Text(AppStrings.recordHandLeft)),
              ButtonSegment(
                  value: GloveHand.right,
                  label: Text(AppStrings.recordHandRight)),
              ButtonSegment(
                  value: null,
                  label: Text(AppStrings.recordHandBoth)),
            ],
            selected: {state.hand},
            onSelectionChanged: (s) {
              setState(_selected.clear);
              ctrl.setHand(s.first);
            },
          ),
          const SizedBox(height: 12),
          if (state.loading)
            const Center(child: CircularProgressIndicator())
          else if (review.words.isEmpty)
            Text(AppStrings.reviewNoData, style: text.bodyMedium)
          else ...[
            Card(
              child: ListTile(
                title: Text(AppStrings.reviewSummary(
                    review.count(TakeGrade.good),
                    review.count(TakeGrade.check),
                    review.count(TakeGrade.bad))),
                subtitle: mean == null
                    ? null
                    : Text(AppStrings.reviewMeanConfidence(
                        (mean * 100).round())),
                trailing: FilledButton(
                  key: const Key('review-auto-clean'),
                  onPressed: () => _autoClean(context),
                  child: const Text(AppStrings.reviewAutoClean),
                ),
              ),
            ),
            for (final w in review.words)
              _WordTile(
                word: w,
                selected: _selected,
                onToggle: _toggle,
              ),
          ],
        ],
      ),
    );
  }

  /// Runs a bulk action, then ends selection mode.
  Future<void> _bulk(Future<void> Function() action) async {
    await action();
    if (mounted) setState(_selected.clear);
  }

  Future<void> _autoClean(BuildContext context) async {
    final ctrl = ref.read(datasetReviewControllerProvider.notifier);
    final before = ref.read(datasetReviewControllerProvider).review;
    final bad = before.count(TakeGrade.bad);
    if (bad == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.reviewAutoCleanNothing)));
      return;
    }
    final after = ctrl.previewClean();
    int pct(double? v) => ((v ?? 0) * 100).round();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.reviewAutoCleanTitle),
        content: Text(AppStrings.reviewAutoCleanBody(
            bad, pct(before.meanConfidence), pct(after.meanConfidence))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(AppStrings.reviewCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(AppStrings.reviewConfirm)),
        ],
      ),
    );
    if (ok == true) await ctrl.autoClean();
  }
}

Future<bool> _confirmDelete(BuildContext context, int n) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.reviewDeleteManyTitle(n)),
        content: const Text(AppStrings.reviewDeleteBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(AppStrings.reviewCancel)),
          FilledButton(
              key: const Key('review-delete-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text(AppStrings.reviewDeleteConfirm)),
        ],
      ),
    ) ??
    false;

class _WordTile extends StatelessWidget {
  const _WordTile({
    required this.word,
    required this.selected,
    required this.onToggle,
  });

  final WordReport word;
  final Set<String> selected;
  final void Function(TakeReport) onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final short = DatasetReviewScreen.minTakes - word.good;
    final notes = [
      AppStrings.reviewWordLine(word.good, word.used, word.takes.length),
      if (short > 0) AppStrings.reviewNeedMore(short),
      if (word.moving) AppStrings.reviewMoving,
      if (word.nearest != null)
        word.veryClose
            ? AppStrings.reviewVeryClose(word.nearest!)
            : AppStrings.reviewLooksLike(word.nearest!),
    ];
    final bad = word.takes.any((t) => !t.excluded && t.grade == TakeGrade.bad);
    return Card(
      child: ExpansionTile(
        key: PageStorageKey('review-word-${word.label}'),
        leading: Icon(
          bad || word.veryClose ? Icons.error_outline : Icons.check_circle,
          color: bad || word.veryClose ? scheme.error : scheme.primary,
        ),
        title: Text(word.label),
        subtitle: Text(notes.join('\n')),
        children: [
          for (final t in word.takes)
            _TakeTile(
              take: t,
              selecting: selected.isNotEmpty,
              selected: selected.contains(_keyOf(t)),
              onToggle: () => onToggle(t),
            ),
        ],
      ),
    );
  }
}

class _TakeTile extends ConsumerWidget {
  const _TakeTile({
    required this.take,
    required this.selecting,
    required this.selected,
    required this.onToggle,
  });

  final TakeReport take;
  final bool selecting;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(datasetReviewControllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final color = take.excluded
        ? scheme.outline
        : switch (take.grade) {
            TakeGrade.good => Colors.green,
            TakeGrade.check => Colors.amber,
            TakeGrade.bad => scheme.error,
          };
    final reasons = [
      if (take.confidence != null)
        AppStrings.reviewSure((take.confidence! * 100).round()),
      for (final i in take.issues) _issue(i),
      if (take.excluded) AppStrings.reviewLeftOut,
      if (take.trimmed) AppStrings.reviewTrimmed,
    ];
    return ListTile(
      key: Key('review-take-${take.sessionId}-${take.takeId}'),
      dense: true,
      selected: selected,
      onLongPress: onToggle,
      onTap: selecting ? onToggle : null,
      leading: selecting
          ? Icon(selected ? Icons.check_box : Icons.check_box_outline_blank)
          : Icon(Icons.circle, size: 14, color: color),
      title: Text(AppStrings.reviewTake(take.takeId, take.rows),
          style: take.excluded
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null),
      subtitle: Text(reasons.join(' · ')),
      trailing: selecting
          ? Icon(Icons.circle, size: 14, color: color)
          : PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'exclude':
                    await ctrl.toggleExcluded(take);
                  case 'trim':
                    await ctrl.trim(take);
                  case 'delete':
                    if (await _confirmDelete(context, 1)) {
                      await ctrl.delete(take);
                    }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'exclude',
                    child: Text(take.excluded
                        ? AppStrings.reviewInclude
                        : AppStrings.reviewExclude)),
                if (!take.trimmed && take.rows >= 5)
                  const PopupMenuItem(
                      value: 'trim', child: Text(AppStrings.reviewTrim)),
                const PopupMenuItem(
                    value: 'delete', child: Text(AppStrings.reviewDelete)),
              ],
            ),
    );
  }

  String _issue(TakeIssue i) => switch (i) {
        TakeIssue.looksLikeOther =>
          AppStrings.reviewLooksLikeOther(take.guess ?? ''),
        TakeIssue.unsure => AppStrings.reviewUnsure,
        TakeIssue.shapeOff => AppStrings.reviewShapeOff,
        TakeIssue.wristOff => AppStrings.reviewWristOff,
        TakeIssue.wobbly => AppStrings.reviewWobbly,
        TakeIssue.dropouts => AppStrings.reviewDropouts,
        TakeIssue.tooShort => AppStrings.reviewTooShort,
        TakeIssue.otherCalibration => AppStrings.reviewOtherCalibration,
        TakeIssue.otherGloveMissing => AppStrings.reviewOtherGloveMissing,
      };
}
