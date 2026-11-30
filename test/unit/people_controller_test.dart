import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/application/providers.dart';
import 'package:talkhimik_app/core/strings/app_strings.dart';
import 'package:talkhimik_app/data/model/model_asset_loader.dart';
import 'package:talkhimik_app/domain/classifier/model_bundle.dart';
import 'package:talkhimik_app/domain/models/cal_info_packet.dart';
import 'package:talkhimik_app/domain/models/telemetry_packet.dart';

import '../helpers/fake_glove_connection.dart';
import '../helpers/in_memory_calinfo_cache.dart';
import '../helpers/in_memory_settings_service.dart';

CalInfoPacket cal(int id, {double bent = 30000}) => CalInfoPacket(
      validMask: 0x1F,
      weakMask: 0,
      calibrationId: id,
      flatOhm: const [10000, 10000, 10000, 10000, 10000],
      bent90Ohm: [bent, bent, bent, bent, bent],
      flatAdc: const [500, 500, 500, 500, 500],
      bent90Adc: const [1500, 1500, 1500, 1500, 1500],
      rDiv: const [10000, 10000, 10000, 10000, 10000],
      spanCounts: const [1000, 1000, 1000, 1000, 1000],
      firmwareVersion: '1.3.1',
    );

/// raw 1365 on a 10 kΩ divider = 20 kΩ: 45° with flat 10 k / bent 30 k.
TelemetryPacket frame(int seq, int calId) => TelemetryPacket(
      hand: GloveHand.left,
      seq: seq,
      angles: const [7, 7, 7, 7, 7],
      rollDeg: 0,
      pitchDeg: 0,
      yawDeg: 0,
      rawAdc: const [1365, 1365, 1365, 1365, 1365],
      calibrationId: calId,
      quality: 0x1F,
      receivedAt: DateTime.now(),
    );

void main() {
  late FakeGloveConnection left;
  late InMemorySettingsService settings;
  late InMemoryCalInfoCache cache;

  Future<ProviderContainer> make({String participant = 'dewey'}) async {
    left = FakeGloveConnection();
    settings = InMemorySettingsService()..participant = participant;
    cache = InMemoryCalInfoCache()..saved[GloveHand.left] = cal(6);
    final c = ProviderContainer(overrides: [
      gloveConnectionProvider.overrideWithValue(left),
      rightGloveConnectionProvider.overrideWithValue(FakeGloveConnection()),
      settingsServiceProvider.overrideWithValue(settings),
      calInfoCacheProvider.overrideWithValue(cache),
    ]);
    addTearDown(c.dispose);
    c.read(liveControllerProvider);
    c.read(peopleControllerProvider);
    await pumpEventQueue();
    return c;
  }

  test('the existing participant becomes the first person and keeps the '
      'glove calibration this phone last saw', () async {
    final c = await make();
    final s = c.read(peopleControllerProvider);
    expect(s.names, ['dewey']);
    expect(s.active, 'dewey');
    expect(s.calFor(GloveHand.left)?.calibrationId, 6);
    expect(s.calFor(GloveHand.right), isNull);
  });

  test('add rejects bad and duplicate names and selects a new person',
      () async {
    final c = await make();
    final people = c.read(peopleControllerProvider.notifier);
    expect(await people.add('two words'), AppStrings.personInvalid);
    expect(await people.add('DEWEY'), AppStrings.personExists);
    expect(await people.add('maria'), isNull);
    final s = c.read(peopleControllerProvider);
    expect(s.names, ['dewey', 'maria']);
    expect(s.active, 'maria');
    expect(settings.participant, 'maria'); // recordings are tagged maria
    expect(s.calibrations, isEmpty);
  });

  test('a new glove calibration goes to the active person; switching back '
      "re-reads the raw sensors with the other person's calibration",
      () async {
    final c = await make();
    final people = c.read(peopleControllerProvider.notifier);
    await people.add('maria');

    left.emitCalInfo(cal(7, bent: 50000)); // maria calibrates the glove
    await pumpEventQueue();
    expect(c.read(peopleControllerProvider).calFor(GloveHand.left)
        ?.calibrationId, 7);

    await people.select('dewey');
    left.emitTelemetry(frame(1, 7));
    await pumpEventQueue();
    var t = c.read(liveControllerProvider).left.telemetry!;
    expect(t.calibrationId, 6);
    expect(t.angles, [45, 45, 45, 45, 45]);

    // The glove holds maria's own calibration: its angles are used as is.
    await people.select('maria');
    left.emitTelemetry(frame(2, 7));
    await pumpEventQueue();
    t = c.read(liveControllerProvider).left.telemetry!;
    expect(t.calibrationId, 7);
    expect(t.angles, [7, 7, 7, 7, 7]);
  });

  test('reconnecting with the same calibration does not reassign it',
      () async {
    final c = await make();
    await c.read(peopleControllerProvider.notifier).add('maria');
    left.emitCalInfo(cal(6)); // dewey's, already seen
    await pumpEventQueue();
    expect(c.read(peopleControllerProvider).calibrations, isEmpty);
  });

  test('delete removes the person and their calibration', () async {
    final c = await make();
    final people = c.read(peopleControllerProvider.notifier);
    await people.add('maria');
    await people.delete('dewey');
    final s = c.read(peopleControllerProvider);
    expect(s.names, ['maria']);
    expect(settings.personCals.keys.where((k) => k.endsWith('.dewey')),
        isEmpty);
  });

  test("a person's own model wins; others get the shared one", () async {
    String labels(String hash) => '''
{"version": 1, "hand": "L", "rest_class": "_rest",
 "input_spec": {"order": ["up_x", "up_y", "up_z"], "units": 3, "variant": "C"},
 "classes": [{"index": 0, "label": "A", "word_id": 1},
             {"index": 1, "label": "_rest", "word_id": 0}],
 "confidence_floor": 0.5, "floor_precision_95": true,
 "trained_on": {"dataset_hash": "$hash"}}''';
    const weights = '''
{"input_order": ["up_x", "up_y", "up_z"], "classes": ["A", "_rest"],
 "layers": [{"weights": [[0, 0], [5, 0], [0, 0]], "bias": [0, 0]}]}''';
    final loader = ModelAssetLoader(_MapBundle({
      'assets/models/labels.json': labels('shared01'),
      'assets/models/weights.json': weights,
      'assets/models/maria/labels.json': labels('maria001'),
      'assets/models/maria/weights.json': weights,
    }));
    Future<ModelBundle?> forPerson(String p) => loader.loadFor(
        p, ModelAssetLoader.labelsPath, ModelAssetLoader.weightsPath);
    expect((await forPerson('Maria'))!.labels.datasetHash,
        'maria001');
    expect((await forPerson('bob'))!.labels.datasetHash,
        'shared01');
    expect((await forPerson(''))!.labels.datasetHash, 'shared01');
  });
}

class _MapBundle extends CachingAssetBundle {
  _MapBundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final s = files[key];
    if (s == null) throw FlutterError('missing $key');
    return ByteData.sublistView(utf8.encode(s));
  }
}
