import 'dart:io';

import '../../domain/classifier/model_bundle.dart';
import 'model_trainer.dart';

/// Models trained on the phone, kept in the app-support directory under
/// `talkhimik_models/<person>/` (`_shared` when no person is active), in
/// the same labels/weights JSON files the shipped assets use. They win over
/// the shipped models until removed.
class TrainedModelStore {
  TrainedModelStore(this._dirProvider);

  final Future<Directory> Function() _dirProvider;

  static const oneHand = ('labels.json', 'weights.json');
  static const twoHand = ('labels_two.json', 'weights_two.json');
  static const rightHand = ('labels_right.json', 'weights_right.json');

  Future<Directory> _dirFor(String person) async => Directory(
      '${(await _dirProvider()).path}/${person.isEmpty ? '_shared' : person.toLowerCase()}');

  /// Replaces [person]'s phone-trained models with [out]'s (a model that
  /// was not trained this time is removed, so the two never disagree).
  Future<void> save(String person, TrainingOutput out) async {
    final dir = await _dirFor(person);
    await dir.create(recursive: true);
    for (final (names, model) in [
      (oneHand, out.oneHand),
      (rightHand, out.rightHand),
      (twoHand, out.twoHand),
    ]) {
      final labels = File('${dir.path}/${names.$1}');
      final weights = File('${dir.path}/${names.$2}');
      if (model == null) {
        if (await labels.exists()) await labels.delete();
        if (await weights.exists()) await weights.delete();
      } else {
        await weights.writeAsString(model.weightsJson);
        await labels.writeAsString(model.labelsJson);
      }
    }
  }

  /// Removes [person]'s phone-trained models (back to the shipped ones).
  Future<void> delete(String person) async {
    final dir = await _dirFor(person);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<bool> exists(String person) async {
    try {
      final dir = (await _dirFor(person)).path;
      for (final names in [oneHand, rightHand, twoHand]) {
        if (await File('$dir/${names.$1}').exists()) return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// [person]'s phone-trained model, or null (none, unreadable, or no
  /// file system, as in widget tests).
  Future<ModelBundle?> load(String person, (String, String) names) async {
    try {
      final dir = await _dirFor(person);
      final labels = File('${dir.path}/${names.$1}');
      final weights = File('${dir.path}/${names.$2}');
      if (!await labels.exists() || !await weights.exists()) return null;
      return ModelBundle.assemble(
          await labels.readAsString(), await weights.readAsString());
    } catch (_) {
      return null;
    }
  }
}
