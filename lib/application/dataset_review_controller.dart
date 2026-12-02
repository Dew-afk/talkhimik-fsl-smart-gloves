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
  final GloveHand hand;

  /// The active person's one-hand sessions for [hand].
  final List<ReviewSession> sessions;
  final DatasetReview review;
  final String person;

  DatasetReviewState copyWith({
    bool? loading,
    GloveHand? hand,
    List<ReviewSession>? sessions,
    DatasetReview? review,
    String? person,
  }) =>
      DatasetReviewState(
        loading: loading ?? this.loading,
        hand: hand ?? this.hand,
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
    final mine = [
      for (final s in all)
        if (!s.twoHand &&
            s.hand == state.hand &&
            !open.contains(s.sessionId) &&
            (person.isEmpty || s.signerId == person))
          s,
    ];
    state = state.copyWith(
        loading: false,
        sessions: mine,
        review: TakeReview.review(mine),
        person: person);
  }

  Future<void> setHand(GloveHand hand) async {
    state = state.copyWith(hand: hand);
    await load();
  }

  /// Leaves a take out of training, or puts it back.
  Future<void> toggleExcluded(TakeReport take) async {
    final s = _session(take.sessionId);
    final excluded = {...s.excludedTakes};
    if (!excluded.remove(take.takeId)) excluded.add(take.takeId);
    await ref
        .read(datasetWriterProvider)
        .setExcludedTakes(s.sidecarName, excluded);
    await load();
  }

  Future<void> trim(TakeReport take) async {
    await ref
        .read(datasetWriterProvider)
        .trimTake(_session(take.sessionId), take.takeId);
    await ref.read(datasetRecorderControllerProvider.notifier).filesEdited();
    await load();
  }

  /// Deletes a take's rows for good.
  Future<void> delete(TakeReport take) async {
    final s = _session(take.sessionId);
    await ref.read(datasetWriterProvider).deleteTakeRows(s, take.takeId);
    await ref.read(datasetRecorderControllerProvider.notifier).filesEdited();
    await load();
  }

  /// What Auto-clean would change, for the confirm dialog.
  DatasetReview previewClean() =>
      TakeReview.review(TakeReview.withoutBad(state.sessions, state.review));

  /// Leaves out every bad take (undoable from each take's menu).
  Future<void> autoClean() async {
    final writer = ref.read(datasetWriterProvider);
    final cleaned = TakeReview.withoutBad(state.sessions, state.review);
    for (var i = 0; i < cleaned.length; i++) {
      if (cleaned[i].excludedTakes.length !=
          state.sessions[i].excludedTakes.length) {
        await writer.setExcludedTakes(
            cleaned[i].sidecarName, cleaned[i].excludedTakes);
      }
    }
    await load();
  }

  ReviewSession _session(String id) =>
      state.sessions.firstWhere((s) => s.sessionId == id);
}
