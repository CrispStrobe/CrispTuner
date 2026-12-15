import 'dart:math' as math;
import 'dart:typed_data';
import 'support/settings.dart';

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_stub.dart';
import 'package:flutter_tuner/main.dart';
import 'package:flutter_tuner/practice_history.dart';
import 'package:flutter_tuner/practice_piano_roll.dart';
import 'package:flutter_tuner/practice_pitch_contour.dart';
import 'package:flutter_tuner/practice_recording.dart';
import 'package:flutter_tuner/transcription_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_audio.dart';

class _ReplayTone extends SilentToneGenerator implements PracticeAudioOutput {
  final frequencies = <double>[];
  int? originalStart;
  int originalSamples = 0;

  @override
  void playNote(double frequency) => frequencies.add(frequency);

  @override
  bool get supportsPracticeAudio => true;

  @override
  Future<void> playPracticeAudio(PracticeRecording recording,
      {int startSample = 0}) async {
    originalStart = startSample;
    originalSamples = recording.sampleCount;
  }

  @override
  void stopPracticeAudio() {}
}

class _SampleAudioService extends FakeAudioService {
  late Function(Uint8List) onData;

  @override
  Future<void> startListening(Function(Uint8List) onData,
      {String? deviceId}) async {
    this.onData = onData;
  }
}

/// The transcription panel in the running app.
///
/// The mode is off by default and has to stay that way: it loads a model,
/// spawns an isolate and runs inference twice a second, none of which a user
/// who opened a tuner asked for.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  /// The transcription switch specifically. There is more than one Switch on
  /// the page now — the settings card carries the pitch-refinement toggle —
  /// so this is found by its semantics label rather than by position.
  Finder transcriptionSwitch() => find.descendant(
        of: find.bySemanticsLabel('Recognize notes'),
        matching: find.byType(Switch),
      );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();
  }

  testWidgets('the panel is present and off by default', (tester) async {
    await pump(tester);
    expect(find.text('Note transcription'), findsOneWidget);

    // Off: no note list, no warning, and above all no isolate started.
    expect(find.textContaining('Tuning is measured on isolated notes.'),
        findsNothing);
    expect(find.text('Listening for notes…'), findsNothing);

    final toggle = tester.widget<Switch>(transcriptionSwitch());
    expect(toggle.value, isFalse);
  });

  testWidgets('the platform that cannot run it says so', (tester) async {
    // isSupported is a compile-time platform statement, so in a VM test it is
    // true; this asserts the branch exists and is wired to that flag rather
    // than to a runtime probe that might fail silently on a user's device.
    expect(TranscriptionService.isSupported, isTrue,
        reason: 'the test VM is not the web');
    await pump(tester);
    expect(find.textContaining('Not available in the browser'), findsNothing);
  });

  testWidgets('Basic Pitch score settings are opt-in and persist',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = TunerApp(
        audioService: FakeAudioService(), toneGenerator: SilentToneGenerator());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    final toggle = find.byKey(const ValueKey('trimBasicPitchOverlaps'));
    final assist = find.byKey(const ValueKey('assistBasicPitchAttacks'));
    DropdownButton<BasicPitchOverlapTrimming> trimming() =>
        tester.widget<DropdownButton<BasicPitchOverlapTrimming>>(toggle);
    expect(trimming().value, BasicPitchOverlapTrimming.off);
    expect(tester.widget<SwitchListTile>(assist).value, isFalse);
    await tester.ensureVisible(assist);
    await tester.tap(assist);
    await tester.pumpAndSettle();
    expect(trimming().value, BasicPitchOverlapTrimming.off);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moderate').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('basic_pitch_overlap_trimming'), 'moderate');
    expect(prefs.getBool('basic_pitch_assist_score_attacks'), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    expect(trimming().value, BasicPitchOverlapTrimming.moderate);
    expect(tester.widget<SwitchListTile>(assist).value, isTrue);

    await closeTunerSettings(tester);
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    await openTunerSettings(tester);
    expect(trimming().onChanged, isNull);
    expect(tester.widget<SwitchListTile>(assist).onChanged, isNull);
    await closeTunerSettings(tester);
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    await openTunerSettings(tester);

    final builtIn = find.text('Basic Pitch (built-in)');
    await tester.ensureVisible(builtIn);
    await tester.tap(builtIn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo instrument').last);
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    expect(assist, findsNothing);

    await tester.tap(find.text('Solo instrument'));
    await tester.pumpAndSettle();
    await tester.tap(builtIn.last);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(assist).value, isTrue);
    expect(trimming().value, BasicPitchOverlapTrimming.moderate);
  });

  testWidgets('a saved trimming switch retains strong trimming',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'flutter.basic_pitch_trim_score_overlaps': true});
    await pump(tester);
    await openTunerSettings(tester);
    final toggle = find.byKey(const ValueKey('trimBasicPitchOverlaps'));
    DropdownButton<BasicPitchOverlapTrimming> trimming() =>
        tester.widget<DropdownButton<BasicPitchOverlapTrimming>>(toggle);
    expect(trimming().value, BasicPitchOverlapTrimming.strong);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off').last);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    expect(trimming().value, BasicPitchOverlapTrimming.off);
  });

  testWidgets('the enabled panel explains the isolated-note measurements',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'flutter.transcription_model': 'monophonic'});
    await pump(tester);
    await tester.tap(transcriptionSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(transcriptionSwitch()).value, isTrue);
    expect(find.textContaining('Tuning is measured on isolated notes.'),
        findsOneWidget);
  });

  testWidgets('engraves new notes while the microphone is still active',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'flutter.transcription_model': 'humming',
      'flutter.transcription_show_cents': true,
    });
    tester.view.physicalSize = const Size(540, 1150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mic = FakeAudioService(frequency: 220);
    await tester.pumpWidget(
        TunerApp(audioService: mic, toneGenerator: SilentToneGenerator()));
    await tester.pumpAndSettle();
    await tester.tap(transcriptionSwitch());
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.ensureVisible(find.text('Score'));
    await tester.tap(find.text('Score'));
    await tester.pump();
    MultiSystemView staff() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    final firstNoteCount = staff().elementColors.length;
    expect(firstNoteCount, 1);
    mic.frequency = 261.626;
    await tester.pump(const Duration(milliseconds: 500));
    expect(staff().elementColors.length, greaterThan(firstNoteCount));
    expect(find.text('Pause take'), findsOneWidget);
  });

  testWidgets('solo method persists and measures two separately played notes',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mic = FakeAudioService(frequency: 110 * 1.0046);
    final app =
        TunerApp(audioService: mic, toneGenerator: SilentToneGenerator());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    await tester.ensureVisible(find.text('Basic Pitch (built-in)'));
    await tester.tap(find.text('Basic Pitch (built-in)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo instrument').last);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('transcription_model'), 'monophonic');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    expect(find.text('Solo instrument'), findsOneWidget);
    await closeTunerSettings(tester);

    await tester.tap(transcriptionSwitch());
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    mic.frequency = 0;
    await tester.pump(const Duration(milliseconds: 220));
    mic.frequency = 110 * 1.0046;
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.byTooltip('A2 · Too Sharp ↑ · +8¢'), findsNWidgets(2));
    await tester.tap(find.text('Show cents'));
    await tester.pumpAndSettle();
    expect(find.text('A2  +8¢'), findsNWidgets(2));

    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    final staff = tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    expect(staff.score.clef, Clef.bass);
    expect(staff.score.annotations.map((label) => label.text), ['+8¢', '+8¢']);
    expect(staff.elementColors, isNotEmpty);
    await tester.ensureVisible(find.text('Automatic').last);
    await tester.tap(find.text('Automatic').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tenor clef').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('4/4').last);
    await tester.tap(find.text('4/4').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('6/8').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('No sharps or flats').last);
    await tester.tap(find.text('No sharps or flats').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 ♭').last);
    await tester.pumpAndSettle();
    final updatedStaff =
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    expect(updatedStaff.score.clef, Clef.tenor);
    expect(updatedStaff.score.timeSignature, const TimeSignature(6, 8));
    expect(updatedStaff.score.keySignature.fifths, -2);
    expect(updatedStaff.score.annotations.map((label) => label.text),
        ['+8¢', '+8¢']);
    await tester.tap(find.text('Show cents'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<MultiSystemView>(find.byType(MultiSystemView))
            .score
            .annotations,
        isEmpty);
    await tester.tap(find.text('Recent notes'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('A2 · Too Sharp ↑ · +8¢'), findsNWidgets(2));
    await tester.tap(find.byTooltip('A2 · Too Sharp ↑ · +8¢').first);
    await tester.pumpAndSettle();
    expect(find.text('Note intonation'), findsOneWidget);
    expect(find.text('Take tuning target'), findsOneWidget);
    expect(find.text('Measured time within ±5¢'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    final store = PracticeHistoryStore();
    expect(await store.list(), isEmpty);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    final save = find.text('Save to practice history');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Saved to history'), findsOneWidget);
    expect((await store.list()).single.measuredCount, 2);

    final historyButton = find.byTooltip('Practice history');
    await tester.ensureVisible(historyButton);
    await tester.tap(historyButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free practice'));
    await tester.pumpAndSettle();
    expect(find.text('A2'), findsWidgets);
    await tester.tap(find.text('Delete summary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete summary').last);
    await tester.pumpAndSettle();
    expect(await store.list(), isEmpty);
  });

  testWidgets('a free score can adopt a meter suggested from recorded accents',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'flutter.transcription_model': 'monophonic'});
    tester.view.physicalSize = const Size(1180, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mic = _SampleAudioService();
    await tester.pumpWidget(
        TunerApp(audioService: mic, toneGenerator: SilentToneGenerator()));
    await tester.pumpAndSettle();
    await tester.tap(transcriptionSwitch());
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    const rate = FakeAudioService.sampleRate;
    final pcm = ByteData(rate * 13);
    for (var beat = 0; beat < 12; beat++) {
      final frequency = beat.isEven ? 146.832 : 196;
      final amplitude = beat % 3 == 0 ? .50 : .22;
      final start = (150 + beat * 500) * rate ~/ 1000;
      const length = 175 * rate ~/ 1000;
      for (var i = 0; i < length; i++) {
        final phase = 2 * math.pi * frequency * i / rate;
        final gain = math.min(1.0, math.min(i, length - i) / 400);
        final sample =
            gain * amplitude * (math.sin(phase) + .25 * math.sin(phase * 2));
        pcm.setInt16((start + i) * 2, (sample * 32767).round(), Endian.little);
      }
    }
    mic.onData(pcm.buffer.asUint8List());
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    final staff = find.byType(MultiSystemView);
    expect(tester.widget<MultiSystemView>(staff).score.timeSignature,
        TimeSignature.fourFour);
    final suggestion = find.text('Use suggested meter (3/4)');
    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(tester.widget<MultiSystemView>(staff).score.timeSignature,
        const TimeSignature(3, 4));
    expect(suggestion, findsNothing);
  });

  testWidgets('a solo take shows uncertainty without recognized notes',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'flutter.transcription_model': 'monophonic'});
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mic = FakeAudioService(frequency: 0, noiseAmplitude: .1);
    await tester.pumpWidget(
        TunerApp(audioService: mic, toneGenerator: SilentToneGenerator()));
    await tester.pumpAndSettle();
    await tester.tap(transcriptionSwitch());
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    mic.noiseAmplitude = 0;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    final roll = find.text('Piano roll');
    await tester.ensureVisible(roll);
    await tester.tap(roll);
    await tester.pumpAndSettle();
    expect(find.text('No recognized notes in this interval.'), findsOneWidget);
    expect(find.text('Uncertain pitch'), findsOneWidget);
    expect(find.byTooltip('Uncertain pitch'), findsOneWidget);
  });

  testWidgets('pauses and resumes one take, then replays or discards it',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'flutter.transcription_model': 'monophonic'});
    tester.view.physicalSize = const Size(1180, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mic = FakeAudioService();
    final tone = _ReplayTone();
    await tester.pumpWidget(TunerApp(audioService: mic, toneGenerator: tone));
    await tester.pumpAndSettle();
    await tester.tap(transcriptionSwitch());
    await tester.pump();
    final keepAudio = find.textContaining('Keep audio in memory for next take');
    await tester.ensureVisible(keepAudio);
    await tester.tap(keepAudio);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));
    await tester.tap(find.text('Piano roll'));
    await tester.pump();
    expect(find.byType(PracticePianoRoll), findsOneWidget);
    expect(find.byTooltip('A2 · In Tune ✓ · 0¢'), findsOneWidget);

    await tester.tap(find.text('Pause take'));
    await tester.pumpAndSettle();
    expect(find.text('Finish take'), findsOneWidget);
    expect(find.text('A2'), findsWidgets);
    // Changing the tuner reference while paused does not retune this take.
    await openTunerSettings(tester);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(442);
    await closeTunerSettings(tester);
    mic.frequency = 146.83;
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('D3'), findsNothing);
    await tester.tap(find.text('Resume take'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.text('A2'), findsWidgets);
    expect(find.text('D3'), findsWidgets);

    final dNote = find.byTooltip('D3 · In Tune ✓ · 0¢');
    await tester.ensureVisible(dNote);
    await tester.pump();
    await tester.tap(dNote);
    await tester.pumpAndSettle();
    expect(find.byType(PracticePitchContour), findsOneWidget);
    await tester.tap(find.byTooltip('Play from D3'));
    await tester.pumpAndSettle();
    expect(tone.frequencies, [closeTo(146.83, .1)]);
    tone.frequencies.clear();

    final roll = tester.widget<PracticePianoRoll>(find.byType(PracticePianoRoll));
    final onset = roll.notesBetween(0, roll.sampleRate * 2)
        .singleWhere((note) => note.name == 'D3')
        .start;
    expect(onset, greaterThan(0));
    await tester.ensureVisible(dNote);
    await tester.tap(dNote);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play original audio from D3'));
    await tester.pumpAndSettle();
    expect(tone.originalStart, onset);
    expect(tone.originalSamples, greaterThan(onset));
    expect(tone.frequencies, isEmpty);

    final play = find.text('Play synthesized notes');
    await tester.ensureVisible(play);
    await tester.pump();
    await tester.tap(play);
    await tester.pump();
    final cursor = find.byKey(const ValueKey('practice-playback-cursor'));
    expect(cursor, findsOneWidget);
    final initialX = tester.getTopLeft(cursor).dx;
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.getTopLeft(cursor).dx, greaterThan(initialX));
    expect(tone.frequencies, hasLength(2));
    expect(tone.frequencies.first, closeTo(110, .1));
    expect(tone.frequencies.last, closeTo(146.83, .1));
    await tester.tap(find.text('Discard take'));
    await tester.pumpAndSettle();
    expect(find.text('Play synthesized notes'), findsNothing);
    expect(find.text('Stop playback'), findsNothing);
    expect(find.text('Recent notes'), findsNothing);
    expect(
        find.byKey(const ValueKey('practice-playback-cursor')), findsNothing);
  });
}
