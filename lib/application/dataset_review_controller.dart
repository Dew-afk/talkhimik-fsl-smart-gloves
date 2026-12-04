import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/dataset/take_review.dart';
import '../domain/models/telemetry_packet.dart';
import 'providers.dart';

class DatasetReviewState {
  const DatasetReviewState({
    this.loading = true,
    this.hand = GloveHand.left,
    this.sessions = const [],
    this.review = const DatasetReview([]),
    this.person = '',
  });

  final bool loading;

  /// Null = Both mode (two-hand takes, left and right files together).
  final GloveHand? hand;

  /// The active person's sessions for [hand] (Both: left halves, each
  /// carrying its right half).
  final List<ReviewSession> sessions;
  final DatasetReview review;
  final String person;

  DatasetReviewState copyWith({
    bool? loading,
    GloveHand? Function()? hand,
    List<ReviewSession>? sessions,
    DatasetReview? review,
    String? person,
  }) =>
      DatasetReviewState(
        loading: loading ?? this.loading,
        hand: hand == null ? this.hand : hand(),
        sessions: sessions ?? this.sessions,
        review: review ?? this.review,
        person: person ?? this.person,
      );
}

/// Review screen: grades the active person's recorded takes and applies
/// fixes (leave out, trim, delete) to the files training reads.
class DatasetReviewController extends Notifier<DatasetReviewState> {
  @override
  DatasetReviewState build() {
    // After build returns: load() reads the state.
    unawaited(Future.microtask(load));
    return const DatasetReviewState();
  }

  Future<void> load() async {
    state = state.copyWith(loading: true);
    final person = ref.read(peopleControllerProvider).active;
    // Sessions still being recorded are left out: their sidecar is
    // rewritten on Stop.
    final open = {
      for (final s in ref.read(datasetRecorderControllerProvider).active.values)
        s.sessionId,
    };
    final all = await ref.read(datasetWriterProvider).readReviewSessions();
    if (!ref.mounted) return;
    final both = state.hand == null;
    final picked = [
      for (final s in all)
        if (s.twoHand == both &&
            (both || s.hand == state.hand) &&
            !open.contains(s.sessionId) &&
            (person.isEmpty || s.signerId == person))
          s,
    ];
    final mine = both ? TakeReview.pairBoth(picked) : picked;
    state = state.copyWith(
        loading: false,
        sessions: mine,
        review: TakeReview.review(mine),
        person: person);
  }

  /// [hand] null = Both mode.
  Future<void> setHand(GloveHand? hand) async {
    state = state.copyWith(hand: () => hand);
    await load();
  }

  /// Leaves a take out of training, or puts it back.
  Future<void> toggleExcluded(TakeReport take) async {
    final s = _session(take.sessionId);
    await _exclude(s, {take.takeId}, !s.excludedTakes.contains(take.takeId));
    await load();
  }

  Future<void> trim(TakeReport take) async {
    final s = _session(take.sessionId);
    for (final half in [s, ?s.right]) {
      await ref.read(datasetWriterProvider).trimTake(half, take.takeId);
    }
    await ref.read(datasetRecorderControllerProvider.notifier).filesEdited();
    await load();
  }

  /// Deletes a take's rows for good.
  Future<void> delete(TakeReport take) => deleteAll([take]);

  /// Deletes several takes' rows for good (one rewrite per session).
  Future<void> deleteAll(Iterable<TakeReport> takes) async {
    final writer = ref.read(datasetWriterProvider);
    for (final e in _bySession(takes).entries) {
      final s = _session(e.key);
      for (final half in [s, ?s.right]) {
        await writer.deleteTakeRows(half, e.value);
      }
    }
    await ref.read(datasetRecorderControllerProvider.notifier).filesEdited();
    await load();
  }

  /// Leaves several takes out of training ([exclude]) or puts them back.
  Future<void> setExcluded(Iterable<TakeReport> takes, bool exclude) async {
    for (final e in _bySession(takes).entries) {
      await _exclude(_session(e.key), e.value, exclude);
    }
    await load();
  }

  /// Marks [takes] left out (or back in) in the session's sidecar, and in
  /// its right half's in Both mode so the two files stay in step.
  Future<void> _exclude(ReviewSession s, Set<int> takes, bool exclude) async {
    for (final half in [s, ?s.right]) {
      await ref.read(datasetWriterProvider).setExcludedTakes(
          half.sidecarName,
          exclude
              ? half.excludedTakes.union(takes)
              : half.excludedTakes.difference(takes));
    }
  }

  static Map<String, Set<int>> _bySession(Iterable<TakeReport> takes) {
    final out = <String, Set<int>>{};
    for (final t in takes) {
      out.putIfAbsent(t.sessionId, () => {}).add(t.takeId);
    }
    return out;
  }

  /// What Auto-clean would change, for the confirm dialog.
  DatasetReview previewClean() =>
      TakeReview.review(TakeReview.withoutBad(state.sessions, state.review));

  /// Leaves out every bad take (undoable from each take's menu).
  Future<void> autoClean() async {
    final cleaned = TakeReview.withoutBad(state.sessions, state.review);
    for (var i = 0; i < cleaned.length; i++) {
      final added = cleaned[i]
          .excludedTakes
          .difference(state.sessions[i].excludedTakes);
      if (added.isNotEmpty) await _exclude(state.sessions[i], added, true);
    }
    await load();
  }

  ReviewSession _session(String id) =>
      state.sessions.firstWhere((s) => s.sessionId == id);
}
