import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../application/coverage_controller.dart';
import '../../application/dataset_recorder_controller.dart';
import '../../application/providers.dart';
import '../../core/strings/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/dataset/coverage_index.dart';
import '../../data/dataset/zip_writer.dart';
import '../../data/model/model_trainer.dart' show TrainedModel;
import '../../domain/models/telemetry_packet.dart';
import '../../domain/vocab/custom_word.dart';
import '../../domain/vocab/vocab_entry.dart';
import '../widgets/add_word_dialog.dart';
import '../widgets/anim.dart';
import '../widgets/header_band.dart';

/// Dataset recorder screen (master §5): labeled takes at 5 Hz per glove,
/// calibration-aware sessions, and the finished-sessions list with
/// share / delete actions.
class CollectScreen extends ConsumerStatefulWidget {
  const CollectScreen({super.key});

  @override
  ConsumerState<CollectScreen> createState() => _CollectScreenState();
}

class _CollectScreenState extends ConsumerState<CollectScreen> {
  final ScrollController _scroll = ScrollController();

  /// The tapped bubble: what [DatasetRecorderController.startTake] records.
  String? _selectedLabel;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Back to the record button: the bubbles are a long scroll below it.
  void _selectLabel(String stored) {
    setState(() => _selectedLabel = stored);
    _scroll.animateTo(0,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _moveWord(VocabEntry e) async {
    final custom = e.wordId >= CustomWord.firstId;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(AppStrings.moveWordTitle(e.filipino, e.english)),
        content: Text(custom
            ? '${AppStrings.moveWordBody}\n\n${AppStrings.deleteWordNote}'
            : AppStrings.moveWordBody),
        actions: [
          if (custom)
            TextButton(
              onPressed: () => Navigator.pop(context, AppStrings.deleteWord),
              child: const Text(AppStrings.deleteWord),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, AppStrings.moveWordStill),
            child: const Text(AppStrings.moveWordStill),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, AppStrings.moveWordMovement),
            child: const Text(AppStrings.moveWordMovement),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == AppStrings.deleteWord) {
      setState(() => _selectedLabel = '');
      await ref.read(customWordsProvider.notifier).remove(e.wordId);
      return;
    }
    await ref
        .read(coverageControllerProvider.notifier)
        .setStill(e.filipino, choice == AppStrings.moveWordStill);
  }

  Future<void> _addWord() async {
    final words = ref.read(customWordsProvider.notifier);
    final word = await showDialog<NewWord>(
      context: context,
      builder: (context) => AddWordDialog(problemWith: words.problemWith),
    );
    if (word == null) return;
    final label = await words.add(word.filipino, word.english);
    if (!mounted) return;
    await ref
        .read(coverageControllerProvider.notifier)
        .setStill(label, word.still);
    if (mounted) _selectLabel(label);
  }

  /// One collapsible group of bubbles.
  Widget _section(String title,
          {required List<Widget> chips,
          String? hint,
          bool initiallyExpanded = false}) =>
      ExpansionTile(
        key: PageStorageKey(title),
        title: Text(title),
        initiallyExpanded: initiallyExpanded,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hint != null) ...[
            Text(hint, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      );

  Future<void> _shareAll() async {
    final recorder = ref.read(datasetRecorderControllerProvider.notifier);
    // Finalize a running recording so its sidecars exist and are shared.
    if (ref.read(datasetRecorderControllerProvider).phase ==
        RecordingPhase.recording) {
      await recorder.stop();
    }
    final files = <XFile>[];
    final signer = ref.read(coverageControllerProvider).signer;
    for (final s in ref.read(datasetRecorderControllerProvider).sessions) {
      if (signer != null && s.signerId != signer) continue;
      for (final p in await recorder.pathsFor(s)) {
        files.add(XFile(p));
      }
    }
    // The coverage index travels with the data so training can rebuild it.
    final dir = await ref.read(datasetDirectoryProvider);
    files.add(XFile('${dir.path}/${CoverageIndexStore.fileName}'));
    final words = await ref.read(customWordsProvider.notifier).writeExport(
        dir, ref.read(coverageControllerProvider).stillPhrases);
    files.add(XFile(words.path));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      // A file deleted since the list was built would fail the whole share.
      final existing = [
        for (final f in files)
          if (await File(f.path).exists()) File(f.path)
      ];
      // One zip holding one folder: chat apps rename loose files, which
      // broke the CSV/sidecar pairing the trainer needs.
      final t = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final name = 'talkhimik_dataset_${signer ?? 'all'}_'
          '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
      final zip = await writeZip(
          '${(await getTemporaryDirectory()).path}/$name.zip', name, existing);
      await SharePlus.instance.share(ShareParams(files: [XFile(zip.path)]));
    } catch (e) {
      // Before, a failure here was silent: the button looked dead.
      messenger.showSnackBar(
          SnackBar(content: Text(AppStrings.shareAllFailed(e))));
    }
  }

  static String _display(String label) {
    if (label == restLabel) return 'REST';
    if (label == randomMovesLabel) return AppStrings.randomMoves;
    final wrong = wrongLabelFor('');
    return label.startsWith(wrong)
        ? AppStrings.wrongMove(label.substring(wrong.length))
        : label;
  }

  Future<void> _confirmReset() async {
    final signer = ref.read(coverageControllerProvider).signer;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(signer == null
            ? AppStrings.datasetResetTitle
            : AppStrings.datasetResetOfTitle(signer)),
        content: Text(signer == null
            ? AppStrings.datasetResetBody
            : AppStrings.datasetResetOfBody(signer)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(AppStrings.datasetUndoKeep),
          ),
          FilledButton(
            key: const Key('reset-all-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text(AppStrings.datasetResetConfirm),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      final recorder = ref.read(datasetRecorderControllerProvider.notifier);
      await (signer == null
          ? recorder.resetAll()
          : recorder.deleteSessionsOf(signer));
    }
  }

  Future<void> _confirmUndo(String label) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.datasetUndoTitle),
        content: Text(AppStrings.datasetUndoBody(_display(label))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(AppStrings.datasetUndoKeep),
          ),
          FilledButton(
            key: const Key('undo-take-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text(AppStrings.datasetUndoConfirm),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await ref.read(datasetRecorderControllerProvider.notifier).undoLastTake();
    }
  }

  /// One coverage chip: label + take count + state icon. State is shown
  /// with an icon AND a number, never color alone (design system rule);
  /// the icon's meaning is in the Tooltip. Tapping selects the label, unless
  /// a take is running ([locked]): that take keeps its label. Holding a
  /// [phrase] moves it to another section.
  Widget _coverageChip(
      BuildContext context, CoverageState coverage, String label,
      {VocabEntry? phrase, required bool locked}) {
    final takes = coverage.shown?.labels[label]?.takes ?? 0;
    final cState = coverageLevelFor(label, takes);
    final (icon, stateName) = switch (cState) {
      CoverageLevel.needsData =>
        (Icons.hourglass_empty, AppStrings.coverageNeedsData),
      CoverageLevel.ok =>
        (Icons.check_circle_outline, AppStrings.coverageOk),
      CoverageLevel.good => (Icons.verified, AppStrings.coverageGood),
    };
    final display = _display(label);
    final chip = Tooltip(
      message: stateName,
      triggerMode: phrase == null ? null : TooltipTriggerMode.manual,
      child: ActionChip(
        avatar: Icon(icon, size: 18),
        label: Text('$display · $takes'),
        onPressed: locked ? null : () => _selectLabel(label),
      ),
    );
    return phrase == null || locked
        ? chip
        : GestureDetector(onLongPress: () => _moveWord(phrase), child: chip);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(datasetRecorderControllerProvider);
    final recorder = ref.read(datasetRecorderControllerProvider.notifier);
    final coverage = ref.watch(coverageControllerProvider);
    // Sessions of the person picked on the coverage card (all for Everyone).
    final shown = [
      for (final s in state.sessions)
        if (coverage.signer == null || s.signerId == coverage.signer) s,
    ];
    final letters = ref.read(vocabularyRepositoryProvider).letters;
    final recording = state.phase == RecordingPhase.recording;
    final phrases = ref.watch(vocabularyRepositoryProvider).phrases;
    final still = [
      for (final e in phrases)
        if (coverage.stillPhrases.contains(e.filipino)) e,
    ];
    final moving = [
      for (final e in phrases)
        if (!coverage.stillPhrases.contains(e.filipino)) e,
    ];
    final selected = _selectedLabel ?? state.label;
    final locked = state.takeActive;
    // No choice made: show the hand that will record (the only glove on).
    final live = ref.watch(liveControllerProvider);
    final on = [
      for (final h in GloveHand.values)
        if (live.forHand(h).telemetry != null) h.name,
    ];
    final hands = state.recordHands.isNotEmpty
        ? state.recordHands
        : on.length == 1
            ? on.single
            : '';

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.recordModeTitle)),
      body: Column(
        children: [
          HeaderBand(
            title: AppStrings.recordModeTitle,
            chipLabel: recording && state.active.isNotEmpty
                ? '${state.active.length} glove(s)'
                : null,
          ),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
          if (state.error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(state.error!),
            ),
            const SizedBox(height: 12),
          ],
          Semantics(
            liveRegion: true,
            child: Text(
              selected.isEmpty
                  ? AppStrings.datasetSelectedNone
                  : AppStrings.datasetSelected(_display(selected)),
              key: const Key('selected-label'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            key: const Key('record-hands'),
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(
                  value: 'right', label: Text(AppStrings.recordHandRight)),
              ButtonSegment(
                  value: 'left', label: Text(AppStrings.recordHandLeft)),
              ButtonSegment(
                  value: 'both', label: Text(AppStrings.recordHandBoth)),
            ],
            selected: {if (hands.isNotEmpty) hands},
            onSelectionChanged: recording
                ? null
                : (s) {
                    if (s.isNotEmpty) recorder.setRecordHands(s.first);
                  },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!recording)
                // Large record pill (step 4b).
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 32, vertical: 16),
                    textStyle: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.fiber_manual_record),
                  label: const Text(AppStrings.recordStart),
                  onPressed: () async {
                    await recorder.start();
                    if (!mounted) return;
                    if (ref.read(datasetRecorderControllerProvider).phase ==
                        RecordingPhase.recording) {
                      await recorder
                          .startTake(selected);
                      // Light haptic on recording start (motion pass).
                      HapticFeedback.selectionClick();
                    }
                  },
                )
              else
                OutlinedButton.icon(
                  icon: const Icon(Icons.stop),
                  label: const Text(AppStrings.recordAbort),
                  onPressed: () async {
                    HapticFeedback.selectionClick();
                    await recorder.stopTake();
                    await recorder.stop();
                  },
                ),
              if (recording && state.takeActive)
                OutlinedButton.icon(
                  icon: const Icon(Icons.pause_circle_outline),
                  label: const Text(AppStrings.datasetStopTake),
                  onPressed: recorder.stopTake,
                )
              else if (recording)
                OutlinedButton.icon(
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text(AppStrings.datasetStartTake),
                  onPressed: () => recorder.startTake(selected),
                ),
              if (!state.takeActive && state.undoLabel.isNotEmpty)
                TextButton.icon(
                  key: const Key('undo-take-button'),
                  icon: const Icon(Icons.undo),
                  label: Text(
                      AppStrings.datasetUndoTake(
                          _display(state.undoLabel), state.undoMore)),
                  onPressed: () => _confirmUndo(state.undoLabel),
                ),
            ],
          ),
          if (recording) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                // Pulsing recording dot (static under reduce-motion/tests).
                LoopPulse(
                  scale: 1.4,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: AppColors.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${AppStrings.datasetRecording}: '
                    '${state.active.values.map((s) => '${s.handTag} ${s.rows} '
                            '${AppStrings.datasetRows}').join(' · ')}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          // ---- Dataset coverage card (C2) ----
          Text(AppStrings.coverageTitle,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.coverageShowFor),
              DropdownButton<String?>(
                key: const Key('coverage-signer-picker'),
                isExpanded: true,
                value: coverage.signer,
                onChanged: (s) => ref
                    .read(coverageControllerProvider.notifier)
                    .showSigner(s),
                items: [
                  const DropdownMenuItem(
                      value: null,
                      child: Text(AppStrings.coverageEveryone,
                          overflow: TextOverflow.ellipsis)),
                  // People in Settings, anyone found in the recordings, and
                  // the pick itself (it stays after their files are deleted).
                  for (final s in {
                    ...ref.watch(peopleControllerProvider).names,
                    ...?coverage.index?.signers,
                    ?coverage.signer,
                  }.toList()
                    ..sort())
                    DropdownMenuItem(
                        value: s,
                        child: Text(s, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ],
          ),
          Text(
            AppStrings.coverageSummary(
              coverage.readyCount(letters),
              letters.length + 1,
              coverage.shown?.totalTakes ?? 0,
              coverage.shown?.restTakes ?? 0,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          _section(AppStrings.sectionLetters, initiallyExpanded: true, chips: [
            for (final label in coverage.targetLabels(letters))
              _coverageChip(context, coverage, label, locked: locked),
          ]),
          _section(
            AppStrings.sectionStill,
            hint: still.isEmpty ? AppStrings.sectionStillEmpty : null,
            chips: [
              for (final e in still)
                _coverageChip(context, coverage, e.filipino,
                    phrase: e, locked: locked),
            ],
          ),
          _section(
            AppStrings.sectionMovement,
            hint: AppStrings.sectionMovementHint,
            chips: [
              for (final e in moving)
                _coverageChip(context, coverage, e.filipino,
                    phrase: e, locked: locked),
            ],
          ),
          _section(
            AppStrings.sectionErrors,
            hint: AppStrings.sectionErrorsHint,
            chips: [
              for (final label in coverage.errorLabels(phrases))
                _coverageChip(context, coverage, label, locked: locked),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('add-word-button'),
            icon: const Icon(Icons.add),
            label: const Text(AppStrings.addWord),
            onPressed: locked ? null : _addWord,
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.coverageHint,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const Key('review-button'),
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text(AppStrings.reviewOpen),
            onPressed: state.sessions.isEmpty ||
                    state.phase == RecordingPhase.recording
                ? null
                : () => Navigator.of(context).pushNamed('/review'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('share-all-button'),
            icon: const Icon(Icons.ios_share),
            label: Text(coverage.signer == null
                ? AppStrings.shareAll
                : AppStrings.shareAllOf(coverage.signer!)),
            onPressed: shown.isEmpty && state.active.isEmpty
                ? null
                : _shareAll,
          ),
          if (shown.isEmpty && state.active.isEmpty) ...[
            const SizedBox(height: 4),
            Text(
              AppStrings.shareAllNoData,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          TextButton.icon(
            key: const Key('reset-all-button'),
            icon: const Icon(Icons.delete_forever_outlined),
            label: Text(coverage.signer == null
                ? AppStrings.datasetResetAll
                : AppStrings.datasetResetOf(coverage.signer!)),
            onPressed: state.phase == RecordingPhase.recording ||
                    shown.isEmpty
                ? null
                : _confirmReset,
          ),
          const SizedBox(height: 12),
          _TrainCard(recording: state.phase == RecordingPhase.recording),
          const SizedBox(height: 24),
          Text(AppStrings.datasetSessions,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final s in shown)
            FadeIn(
              key: ValueKey('session-${s.sessionId}'),
              child: Card(
              child: ListTile(
                title: Text(
                    '${s.handTag} · ${s.signerId} · cal_id ${s.calibrationId}'),
                subtitle: Text(
                    '${s.rows} ${AppStrings.datasetRows} · '
                    '${s.droppedFrames} ${AppStrings.datasetDropped} · '
                    '${(s.sizeBytes / 1024).toStringAsFixed(1)} kB'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: AppStrings.datasetShare,
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () async {
                        final paths = await recorder.pathsFor(s);
                        if (!mounted) return;
                        await SharePlus.instance.share(ShareParams(
                          files: [for (final p in paths) XFile(p)],
                        ));
                      },
                    ),
                    IconButton(
                      tooltip: AppStrings.datasetDelete,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => recorder.deleteSession(s),
                    ),
                  ],
                ),
              ),
              ),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Train the model on the phone from the recordings here (no computer).
class _TrainCard extends ConsumerWidget {
  const _TrainCard({required this.recording});

  final bool recording;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(modelTrainingControllerProvider);
    final trainer = ref.read(modelTrainingControllerProvider.notifier);
    final person = ref.watch(peopleControllerProvider.select((s) => s.active));
    final text = Theme.of(context).textTheme;
    String line(String what, TrainedModel m) => AppStrings.trainResult(
        what,
        m.classes.where((c) => c != restLabel).length,
        m.classes.where((c) => c != restLabel).join(', '),
        (m.accuracy * 100).round(),
        m.floor,
        m.optimistic);
    return Card(
      key: const Key('train-card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppStrings.trainTitle, style: text.titleMedium),
            const SizedBox(height: 4),
            Text(AppStrings.trainHint(person), style: text.bodySmall),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                key: const Key('train-button'),
                icon: t.running
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.model_training),
                label: Text(
                    t.running ? AppStrings.trainRunning : AppStrings.trainButton),
                onPressed: t.running || recording ? null : trainer.train,
              ),
              if (t.hasPhoneModel)
                TextButton(
                  key: const Key('train-use-built-in'),
                  onPressed: t.running ? null : trainer.useBuiltIn,
                  child: const Text(AppStrings.trainUseBuiltIn),
                ),
            ]),
            if (t.error != null) ...[
              const SizedBox(height: 8),
              Text(t.error!,
                  key: const Key('train-error'),
                  style: text.bodyMedium
                      ?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
            if (t.result?.oneHand case final m?) ...[
              const SizedBox(height: 8),
              Text(
                  line(
                      m.hand == 'R' ? AppStrings.trainRight : AppStrings.trainLeft,
                      m),
                  key: const Key('train-one')),
            ],
            if (t.result?.rightHand case final m?) ...[
              const SizedBox(height: 4),
              Text(line(AppStrings.trainRight, m),
                  key: const Key('train-right')),
            ],
            for (final h in t.result?.handsSkipped ?? const <String>{}) ...[
              const SizedBox(height: 4),
              Text(
                  AppStrings.trainHandSkipped(
                      h == 'R' ? AppStrings.trainRight : AppStrings.trainLeft),
                  key: Key('train-skipped-$h'),
                  style: text.bodySmall),
            ],
            if (t.result?.twoHand case final m?) ...[
              const SizedBox(height: 4),
              Text(line(AppStrings.trainTwoHand, m), key: const Key('train-two')),
            ],
            if (t.result?.twoHandSkipped case final found?) ...[
              const SizedBox(height: 4),
              Text(AppStrings.trainTwoHandSkipped(found),
                  key: const Key('train-two-skipped'), style: text.bodySmall),
            ],
            if (t.hasPhoneModel && t.result == null) ...[
              const SizedBox(height: 8),
              Text(AppStrings.trainUsingPhone, style: text.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
