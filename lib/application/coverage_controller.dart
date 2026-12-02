import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/dataset/coverage_index.dart';
import '../domain/vocab/vocab_entry.dart';
import 'providers.dart';

/// What the "Dataset coverage" card renders (C2).
class CoverageState {
  const CoverageState({
    this.index,
    this.loaded = false,
    this.stillPhrases = const {},
    this.signer,
  });

  /// Everyone's takes; the card shows [shown].
  final CoverageIndex? index;
  final bool loaded;

  /// The person picked on the card, or null for everyone.
  final String? signer;

  /// What the card counts: everyone, or only [signer]'s takes.
  CoverageIndex? get shown =>
      signer == null ? index : index?.forSigner(signer!);

  /// Phrases the user moved to the "still" section; the rest move.
  final Set<String> stillPhrases;

  /// 28 letters + REST, in picker order (REST last).
  List<String> targetLabels(List<VocabEntry> letters) => [
        for (final e in letters) e.filipino,
        restLabel,
      ];

  /// "X of Y letters ready": targets at ok takes or more.
  int readyCount(List<VocabEntry> letters) =>
      shown?.readyCount(targetLabels(letters)) ?? 0;

  /// Error-section labels: the wrong version of every moving phrase (and of
  /// any other phrase that already has wrong takes), then random moves.
  List<String> errorLabels(List<VocabEntry> phrases) => [
        for (final e in phrases)
          if (!stillPhrases.contains(e.filipino) ||
              (shown?.labels.containsKey(wrongLabelFor(e.filipino)) ?? false))
            wrongLabelFor(e.filipino),
        randomMovesLabel,
      ];

  CoverageState copyWith({
    CoverageIndex? index,
    bool? loaded,
    Set<String>? stillPhrases,
    String? Function()? signer,
  }) =>
      CoverageState(
        index: index ?? this.index,
        loaded: loaded ?? this.loaded,
        stillPhrases: stillPhrases ?? this.stillPhrases,
        signer: signer == null ? this.signer : signer(),
      );
}

/// Owns the coverage index lifecycle: loads it at startup and rebuilds it
/// when the recorder's data changes (take stops, sessions added/deleted).
/// The recorder never touches the index directly.
class CoverageController extends Notifier<CoverageState> {
  @override
  CoverageState build() {
    ref.listen(datasetRecorderControllerProvider, (prev, next) {
      final takeStopped = (prev?.takeActive ?? false) && !next.takeActive;
      final sessionsChanged =
          prev?.sessions.length != next.sessions.length;
      final rowsRemoved = prev?.revision != next.revision;
      if (takeStopped || sessionsChanged || rowsRemoved) {
        unawaited(_rebuild());
      }
    });
    _load();
    _loadStillPhrases();
    return const CoverageState();
  }

  Future<void> _loadStillPhrases() async {
    final still = await ref.read(settingsServiceProvider).stillPhrases();
    if (!ref.mounted) return;
    state = state.copyWith(stillPhrases: still);
  }

  /// Counts only [signer]'s takes on the card (null = everyone).
  void showSigner(String? signer) =>
      state = state.copyWith(signer: () => signer);

  /// Moves [phrase] between the "still" and "movement" sections.
  Future<void> setStill(String phrase, bool still) async {
    final next = {...state.stillPhrases};
    still ? next.add(phrase) : next.remove(phrase);
    state = state.copyWith(stillPhrases: next);
    await ref.read(settingsServiceProvider).setStillPhrases(next);
  }

  Future<void> _load() async {
    try {
      final index = await ref.read(coverageIndexStoreProvider).load();
      if (!ref.mounted) return;
      state = state.copyWith(index: index, loaded: true);
    } catch (_) {
      // Directory unavailable (web): the card renders empty — never crash.
    }
  }

  Future<void> _rebuild() async {
    try {
      final index = await ref.read(coverageIndexStoreProvider).rebuild();
      if (!ref.mounted) return;
      state = state.copyWith(index: index, loaded: true);
    } catch (_) {
      // Same graceful degradation as _load.
    }
  }
}
