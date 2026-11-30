import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings/app_strings.dart';
import '../domain/models/cal_info_packet.dart';
import '../domain/models/person_calibration.dart';
import '../domain/models/telemetry_packet.dart';
import '../domain/sensing/sensor_math.dart';
import 'providers.dart';

/// The people list, who is active, and the active person's own glove
/// calibrations.
class PeopleState {
  const PeopleState({
    this.names = const [],
    this.active = '',
    this.calibrations = const {},
    this.loaded = false,
  });

  final List<String> names;

  /// Active person ('' = none) — mirrored into the participant id, so
  /// recordings and logs are tagged with them.
  final String active;

  /// The active person's saved calibration per glove.
  final Map<GloveHand, PersonCalibration> calibrations;

  final bool loaded;

  CalInfoPacket? calFor(GloveHand hand) => calibrations[hand]?.packet;

  /// [t] as the active person's calibration reads it. Unchanged when they
  /// have none for this glove, or the glove already holds theirs.
  TelemetryPacket personal(GloveHand hand, TelemetryPacket t) {
    final own = calFor(hand);
    return own == null || own.calibrationId == t.calibrationId
        ? t
        : withCalibration(t, own);
  }
}

class PeopleController extends Notifier<PeopleState> {
  static final _validName = RegExp(r'^[A-Za-z0-9_-]{1,24}$');

  late Future<void> _ready;

  @override
  PeopleState build() {
    _ready = _load();
    return const PeopleState();
  }

  static String _tag(GloveHand hand) => hand == GloveHand.left ? 'L' : 'R';

  Future<void> _load() async {
    final settings = ref.read(settingsServiceProvider);
    final names = [...await settings.people()];
    final active = (await settings.participantId()).trim();
    if (active.isNotEmpty && !names.contains(active)) {
      // First run with people: the existing participant becomes the first
      // person and keeps the glove calibrations this phone last saw.
      final firstRun = names.isEmpty;
      names.add(active);
      await settings.setPeople(names);
      if (firstRun) {
        for (final hand in GloveHand.values) {
          final cached = await ref.read(calInfoCacheProvider).load(hand);
          if (cached != null) {
            await settings.setPersonCalibration(active, _tag(hand),
                PersonCalibration(cached, DateTime.now()).encode());
          }
        }
      }
    }
    if (!ref.mounted) return;
    state = PeopleState(
      names: names,
      active: active,
      calibrations: await _calibrationsOf(active),
      loaded: true,
    );
  }

  Future<Map<GloveHand, PersonCalibration>> _calibrationsOf(
      String person) async {
    if (person.isEmpty) return const {};
    final settings = ref.read(settingsServiceProvider);
    return {
      for (final hand in GloveHand.values)
        hand: ?PersonCalibration.decode(
            await settings.personCalibration(person, _tag(hand))),
    };
  }

  /// Adds and selects a person; returns an error message, or null.
  Future<String?> add(String name) async {
    await _ready;
    final id = name.trim();
    if (!_validName.hasMatch(id)) return AppStrings.personInvalid;
    if (state.names.any((n) => n.toLowerCase() == id.toLowerCase())) {
      return AppStrings.personExists;
    }
    final names = [...state.names, id];
    await ref.read(settingsServiceProvider).setPeople(names);
    state = PeopleState(
        names: names,
        active: state.active,
        calibrations: state.calibrations,
        loaded: true);
    await select(id);
    return null;
  }

  Future<void> select(String name) async {
    await _ready;
    await ref.read(settingsServiceProvider).setParticipantId(name);
    state = PeopleState(
      names: state.names,
      active: name,
      calibrations: await _calibrationsOf(name),
      loaded: true,
    );
  }

  /// Removes the person and their saved calibrations (recordings stay).
  Future<void> delete(String name) async {
    await _ready;
    final settings = ref.read(settingsServiceProvider);
    for (final hand in GloveHand.values) {
      await settings.setPersonCalibration(name, _tag(hand), null);
    }
    final names = [...state.names]..remove(name);
    await settings.setPeople(names);
    state = PeopleState(
        names: names,
        active: state.active,
        calibrations: state.calibrations,
        loaded: true);
    if (state.active == name) await select(names.firstOrNull ?? '');
  }

  /// A new calibration arrived from [hand]'s glove: it belongs to whoever
  /// is active (no-op without an active person).
  Future<void> adoptGloveCalibration(GloveHand hand, CalInfoPacket c) async {
    await _ready;
    if (state.active.isEmpty) return;
    final cal = PersonCalibration(c, DateTime.now());
    await ref
        .read(settingsServiceProvider)
        .setPersonCalibration(state.active, _tag(hand), cal.encode());
    state = PeopleState(
      names: state.names,
      active: state.active,
      calibrations: {...state.calibrations, hand: cal},
      loaded: true,
    );
  }
}
