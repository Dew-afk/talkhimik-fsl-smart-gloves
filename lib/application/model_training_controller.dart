import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/model/model_trainer.dart';
import 'providers.dart';

class ModelTrainingState {
  const ModelTrainingState({
    this.running = false,
    this.result,
    this.error,
    this.hasPhoneModel = false,
    this.revision = 0,
  });

  final bool running;
  final TrainingOutput? result;
  final String? error;

  /// A phone-trained model is in use for the active person.
  final bool hasPhoneModel;

  /// Bumped after training or removal so the model providers reload.
  final int revision;

  ModelTrainingState copyWith({
    bool? running,
    TrainingOutput? result,
    String? error,
    bool clearMessages = false,
    bool? hasPhoneModel,
    int? revision,
  }) =>
      ModelTrainingState(
        running: running ?? this.running,
        result: clearMessages ? null : result ?? this.result,
        error: clearMessages ? null : error ?? this.error,
        hasPhoneModel: hasPhoneModel ?? this.hasPhoneModel,
        revision: revision ?? this.revision,
      );
}

/// Trains the recognition model on the phone from the recordings in the
/// dataset folder (the active person's, or everyone's when none is
/// active) and puts it to use at once — no computer, no new APK.
class ModelTrainingController extends Notifier<ModelTrainingState> {
  @override
  ModelTrainingState build() {
    final person = ref.watch(peopleControllerProvider.select((s) => s.active));
    ref.read(trainedModelStoreProvider).exists(person).then((has) {
      if (ref.mounted) state = state.copyWith(hasPhoneModel: has);
    });
    return const ModelTrainingState();
  }

  Future<void> train() async {
    if (state.running) return;
    state = state.copyWith(running: true, clearMessages: true);
    try {
      final dir = await ref.read(datasetDirectoryProvider);
      final files = <DatasetFile>[];
      await for (final e in dir.list()) {
        if (e is! File || !e.path.endsWith('.csv')) continue;
        final sidecar =
            File('${e.path.substring(0, e.path.length - 4)}_sidecar.json');
        if (!await sidecar.exists()) continue; // still recording / unfinished
        files.add((csv: await e.readAsString(), sidecar: await sidecar.readAsString()));
      }
      final vocab = ref.read(vocabularyRepositoryProvider);
      final person = ref.read(peopleControllerProvider).active;
      final input = TrainingInput(
        files: files,
        wordIds: {
          for (final e in [...vocab.letters, ...vocab.phrases]) e.filipino: e.wordId
        },
        signer: person.isEmpty ? null : person,
        deletedLabels: {
          for (final w in ref.read(customWordsProvider))
            if (w.deleted) w.entry.filipino
        },
      );
      // Off the UI thread: a few seconds of number crunching.
      final out = await Isolate.run(() => trainModels(input));
      if (!ref.mounted) return;
      if (out.problem != null) {
        state = state.copyWith(running: false, error: out.problem);
        return;
      }
      await ref.read(trainedModelStoreProvider).save(person, out);
      if (!ref.mounted) return;
      state = state.copyWith(
          running: false,
          result: out,
          hasPhoneModel: true,
          revision: state.revision + 1);
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(running: false, error: 'Training failed: $e');
      }
    }
  }

  /// Back to the models that shipped with the app.
  Future<void> useBuiltIn() async {
    await ref
        .read(trainedModelStoreProvider)
        .delete(ref.read(peopleControllerProvider).active);
    if (!ref.mounted) return;
    state = state.copyWith(
        clearMessages: true, hasPhoneModel: false, revision: state.revision + 1);
  }
}
