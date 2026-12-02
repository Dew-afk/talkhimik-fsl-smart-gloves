import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/application/providers.dart';
import 'package:talkhimik_app/data/model/trained_model_store.dart';

import '../helpers/fake_glove_connection.dart';
import '../helpers/in_memory_settings_service.dart';

/// One finished recording session (CSV + sidecar) in [dir].
void _writeSession(Directory dir, String id, Map<String, double> labels,
    math.Random rng) {
  final lines = [
    'timestamp_ms,session_id,signer_id,hand,calibration_id,label,take_id,'
        'ang_thumb,ang_pointer,ang_middle,ang_ring,ang_pinky,roll,pitch,yaw,'
        'quality_flag'
  ];
  var ts = 0;
  for (final e in labels.entries) {
    for (var t = 0; t < 5; t++) {
      for (var i = 0; i < 8; i++) {
        final a = [
          for (var f = 0; f < 5; f++)
            (e.value + rng.nextDouble() * 4 - 2).clamp(0, 90).toStringAsFixed(2)
        ];
        lines.add('${ts += 200},$id,anon-1,R,3,${e.key},$t,${a.join(',')},'
            '0.0,0.0,0.0,31');
      }
    }
  }
  File('${dir.path}/talkhimik_R_${id}_cal3.csv')
      .writeAsStringSync(lines.join('\r\n'));
  File('${dir.path}/talkhimik_R_${id}_cal3_sidecar.json')
      .writeAsStringSync(jsonEncode({
    'calibration_id': 3,
    'two_hand': false,
    'fingers': {
      for (final f in ['thumb', 'pointer', 'middle', 'ring', 'pinky'])
        f: {'valid': true},
    },
  }));
}

void main() {
  test('train → saved → the app runs the phone model; built-in restores',
      () async {
    final tmp = Directory.systemTemp.createTempSync('talkhimik_train');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final data = Directory('${tmp.path}/dataset')..createSync();
    final models = Directory('${tmp.path}/models');
    final rng = math.Random(2);
    for (var s = 0; s < 6; s++) {
      _writeSession(data, 'S$s', {'A': 85, 'B': 5, '_rest': 40}, rng);
    }
    final c = ProviderContainer(overrides: [
      gloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
      rightGloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
      settingsServiceProvider.overrideWithValue(InMemorySettingsService()),
      datasetDirectoryProvider.overrideWithValue(Future.value(data)),
      trainedModelStoreProvider
          .overrideWithValue(TrainedModelStore(() async => models)),
    ]);
    addTearDown(c.dispose);
    c.listen(modelBundleProvider, (_, _) {});

    await c.read(modelTrainingControllerProvider.notifier).train();
    final s = c.read(modelTrainingControllerProvider);
    expect(s.error, isNull);
    expect(s.hasPhoneModel, isTrue);
    expect(s.result!.oneHand!.classes, ['A', 'B', '_rest']);
    expect(File('${models.path}/_shared/labels.json').existsSync(), isTrue);

    final bundle = await c.read(modelBundleProvider.future);
    expect(bundle!.labels.datasetHash, startsWith('phone-'));
    expect(bundle.labels.classes.map((e) => e.wordId), [1, 2, 0]);

    await c.read(modelTrainingControllerProvider.notifier).useBuiltIn();
    expect(c.read(modelTrainingControllerProvider).hasPhoneModel, isFalse);
    expect(models.existsSync() && Directory('${models.path}/_shared').existsSync(),
        isFalse);
    final after = await c.read(modelBundleProvider.future);
    expect(after?.labels.datasetHash ?? '', isNot(startsWith('phone-')));
  });

  test('too little data: a clear message, nothing saved', () async {
    final tmp = Directory.systemTemp.createTempSync('talkhimik_train');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final data = Directory('${tmp.path}/dataset')..createSync();
    _writeSession(data, 'S0', {'A': 85}, math.Random(1)); // one sign only
    final c = ProviderContainer(overrides: [
      gloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
      rightGloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
      settingsServiceProvider.overrideWithValue(InMemorySettingsService()),
      datasetDirectoryProvider.overrideWithValue(Future.value(data)),
      trainedModelStoreProvider.overrideWithValue(
          TrainedModelStore(() async => Directory('${tmp.path}/models'))),
    ]);
    addTearDown(c.dispose);

    await c.read(modelTrainingControllerProvider.notifier).train();
    final s = c.read(modelTrainingControllerProvider);
    expect(s.error, contains('at least two signs'));
    expect(s.hasPhoneModel, isFalse);
    expect(Directory('${tmp.path}/models').existsSync(), isFalse);
  });
}
