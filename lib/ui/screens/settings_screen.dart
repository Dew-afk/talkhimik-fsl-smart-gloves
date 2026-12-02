import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/strings/app_strings.dart';
import '../../data/glove/mock_glove_connection.dart';
import '../../domain/models/telemetry_packet.dart';
import '../widgets/ble_diagnostics_panel.dart';
import '../widgets/header_band.dart';
import '../widgets/recognition_debug_panel.dart';

/// FR-15 (language, voice, rate, large text), FR-13 (anonymized participant
/// profile with consent), and dev demo options.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _participantController = TextEditingController();
  String? _addError;

  @override
  void dispose() {
    _participantController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final transcript = ref.watch(transcriptControllerProvider);
    final tts = ref.watch(ttsControllerProvider);
    final participant = ref.watch(settingsControllerProvider);
    final transcriptController = ref.read(transcriptControllerProvider.notifier);
    final ttsController = ref.read(ttsControllerProvider.notifier);
    final settingsController = ref.read(settingsControllerProvider.notifier);
    final people = ref.watch(peopleControllerProvider);
    final peopleController = ref.read(peopleControllerProvider.notifier);

    Future<void> addPerson() async {
      final error = await peopleController.add(_participantController.text);
      if (!mounted) return;
      setState(() => _addError = error);
      if (error == null) _participantController.clear();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Column(
        children: [
          const HeaderBand(title: 'Settings'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
          _section(context, 'Output language'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fil', label: Text('Filipino')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {transcript.language},
            onSelectionChanged: (selection) =>
                transcriptController.setLanguage(selection.first),
          ),
          const SizedBox(height: 16),
          _section(context, 'Speech'),
          SwitchListTile(
            title: const Text('Mute speech'),
            subtitle: const Text('Quiet settings (FR-2)'),
            value: tts.muted,
            onChanged: (v) => ttsController.setMuted(v),
          ),
          ListTile(
            title: const Text('Speech rate'),
            subtitle: Text('${tts.rate.toStringAsFixed(1)}×'),
            trailing: SizedBox(
              width: 160,
              child: Slider(
                value: tts.rate.clamp(0.5, 1.5),
                min: 0.5,
                max: 1.5,
                divisions: 10,
                onChanged: (v) => ttsController.setRate(v),
              ),
            ),
          ),
          if (tts.voices.isNotEmpty)
            ListTile(
              title: const Text('Voice'),
              trailing: DropdownButton<String>(
                value: tts.voice ?? tts.voices.first.id,
                items: [
                  for (final v in tts.voices)
                    DropdownMenuItem(value: v.id, child: Text(v.name)),
                ],
                onChanged: (v) {
                  if (v != null) ttsController.setVoice(v);
                },
              ),
            ),
          const SizedBox(height: 16),
          _section(context, 'Accessibility'),
          SwitchListTile(
            title: const Text('Large signer-facing text'),
            subtitle: const Text(
                'Deaf and non-speaking users read replies at large size '
                '(NFR-7)'),
            value: transcript.largeText,
            onChanged: (v) => transcriptController.setLargeText(v),
          ),
          const SizedBox(height: 16),
          _section(context, AppStrings.guideLanguageSection),
          Text(AppStrings.guideLanguageHelp,
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            key: const Key('guide-language'),
            segments: const [
              ButtonSegment(
                  value: 'en', label: Text(AppStrings.guideLanguageEnglish)),
              ButtonSegment(
                  value: 'fil', label: Text(AppStrings.guideLanguageFilipino)),
            ],
            selected: {participant.guideLanguage},
            onSelectionChanged: (selection) =>
                settingsController.setGuideLanguage(selection.first),
          ),
          const SizedBox(height: 16),
          _section(context, AppStrings.spellSection),
          SwitchListTile(
            key: const Key('spell-words-toggle'),
            title: const Text(AppStrings.spellToggle),
            subtitle: const Text(AppStrings.spellToggleSubtitle),
            value: transcript.spellWords,
            onChanged: (v) => transcriptController.setSpellWords(v),
          ),
          ListTile(
            enabled: transcript.spellWords,
            title: Text(AppStrings.spellDelayLabel(transcript.spellDelayMs)),
            subtitle: Slider(
              key: const Key('spell-delay-slider'),
              min: 1500,
              max: 5000,
              divisions: 7,
              value: transcript.spellDelayMs.toDouble().clamp(1500, 5000),
              label: '${(transcript.spellDelayMs / 1000).toStringAsFixed(1)} s',
              onChanged: transcript.spellWords
                  ? (v) => transcriptController.setSpellDelayMs(v.round())
                  : null,
            ),
          ),
          const SizedBox(height: 16),
          _section(context, AppStrings.recognitionSection),
          ListTile(
            title: const Text(AppStrings.recognitionSigningHand),
            subtitle: const Text(AppStrings.recognitionSigningHandSubtitle),
          ),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'auto', label: Text(AppStrings.signingHandAuto)),
              ButtonSegment(
                  value: 'left', label: Text(AppStrings.signingHandLeft)),
              ButtonSegment(
                  value: 'right', label: Text(AppStrings.signingHandRight)),
            ],
            selected: {participant.signingHand},
            onSelectionChanged: (selection) =>
                settingsController.setSigningHand(selection.first),
          ),
          const SizedBox(height: 16),
          _section(context, AppStrings.personSection),
          const Text(AppStrings.personHelp),
          const SizedBox(height: 8),
          if (people.loaded && people.names.isEmpty)
            const Text(AppStrings.personNone),
          for (final name in people.names)
            ListTile(
              key: Key('person-$name'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(name == people.active
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: Text(name),
              subtitle: name == people.active
                  ? Text([
                      for (final (hand, glove) in const [
                        (GloveHand.left, 'Left'),
                        (GloveHand.right, 'Right'),
                      ])
                        AppStrings.personGloveStatus(
                            glove, people.calibrations[hand]?.savedAt),
                    ].join('\n'))
                  : null,
              onTap: () => peopleController.select(name),
              trailing: IconButton(
                tooltip: AppStrings.personDelete,
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(AppStrings.personDeleteTitle(name)),
                      content: const Text(AppStrings.personDeleteBody),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text(AppStrings.personCancel),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text(AppStrings.personDelete),
                        ),
                      ],
                    ),
                  );
                  if (ok ?? false) await peopleController.delete(name);
                },
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('participant-id-field'),
                  controller: _participantController,
                  decoration: InputDecoration(
                    labelText: AppStrings.personAddLabel,
                    errorText: _addError,
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => addPerson(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('person-add-button'),
                onPressed: addPerson,
                child: const Text(AppStrings.personAddButton),
              ),
            ],
          ),
          SwitchListTile(
            key: const Key('consent-switch'),
            title: const Text('Informed consent recorded'),
            subtitle: Text(
              participant.consentDate == null
                  ? 'Required before data collection (M4)'
                  : 'Recorded ${_date(participant.consentDate!)}',
            ),
            value: participant.consentGiven,
            onChanged: (v) => settingsController.setConsentGiven(v),
          ),
          SwitchListTile(
            title: const Text('Participant is a minor'),
            subtitle: const Text('Minors require parental consent (M4)'),
            value: participant.isMinor,
            onChanged: (v) => settingsController.setIsMinor(v),
          ),
          const SizedBox(height: 16),
          // Dev flags are tucked away so a signer/researcher never sees
          // them unless they go looking (simplify pass).
          ExpansionTile(
            title: Text('Developer',
                style: Theme.of(context).textTheme.titleSmall),
            tilePadding: EdgeInsets.zero,
            children: [
              SwitchListTile(
                title: const Text('Force mock glove'),
                subtitle: const Text('Swaps the connection live; '
                    'field-testing aid'),
                value: participant.forceMock,
                onChanged: (v) => settingsController.setForceMock(v),
              ),
              ListTile(
                title: const Text('Startup demo scenario'),
                trailing: DropdownButton<String?>(
                  value: participant.demoScenario,
                  hint: const Text('None'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('None')),
                    for (final s in MockScenario.values)
                      DropdownMenuItem(value: s.name, child: Text(s.label)),
                  ],
                  onChanged: (v) => settingsController.setDemoScenario(v),
                ),
              ),
              SwitchListTile(
                title: const Text(AppStrings.phoneRecognitionToggle),
                subtitle:
                    const Text(AppStrings.phoneRecognitionToggleSubtitle),
                value: participant.phoneRecognitionEnabled,
                onChanged: (v) =>
                    settingsController.setPhoneRecognitionEnabled(v),
              ),
              const RecognitionDebugPanel(),
              // Live link diagnostics (fix B1) — works with mock values too.
              const BleDiagnosticsPanel(),
            ],
          ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _section(BuildContext context, String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall,
        ),
      );

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
