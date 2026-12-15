import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'support/settings.dart';

import 'package:crisp_notation/crisp_notation.dart'
    show Clef, Measure, MultiSystemView, NoteDuration, NoteElement, Pitch, Score, TimeSignature;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_stub.dart';
import 'package:flutter_tuner/intonation_history.dart' show PracticedNote;
import 'package:flutter_tuner/l10n/app_localizations.dart';
import 'package:flutter_tuner/main.dart';
import 'package:flutter_tuner/practice_alignment.dart';
import 'package:flutter_tuner/practice_import.dart';
import 'package:flutter_tuner/practice_pitch_contour.dart';
import 'package:flutter_tuner/practice_recording.dart';
import 'package:flutter_tuner/practice_reference.dart';
import 'package:flutter_tuner/practice_reference_view.dart';
import 'package:flutter_tuner/theme.dart';
import 'package:flutter_tuner/transcription.dart';
import 'package:flutter_tuner/transcription_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_audio.dart';

class _Microphone implements AudioService {
  Completer<bool>? permission;
  Completer<void>? opening;
  final callbacks = <Function(Uint8List)>[];
  int stops = 0;
  bool disposed = false;

  @override
  Future<void> init() async {}
  @override
  Future<bool> hasPermission() =>
      permission?.future ?? Future<bool>.value(true);
  @override
  Future<List<AudioInputDevice>> listInputDevices() async => const [];
  @override
  Future<void> startListening(Function(Uint8List) onData,
      {String? deviceId}) async {
    callbacks.add(onData);
    await opening?.future;
  }

  @override
  Future<void> stopListening() async => stops++;
  @override
  void dispose() => disposed = true;

  void play(
      {int samples = BasicPitchGeometry.windowSamples * 2,
      double frequency = 196}) {
    final pcm = ByteData(samples * 2);
    for (var i = 0; i < samples; i++) {
      pcm.setInt16(
          i * 2,
          (12000 * math.sin(2 * math.pi * frequency * i / 44100)).round(),
          Endian.little);
    }
    callbacks.last(pcm.buffer.asUint8List());
  }
}

class _Backend implements TranscriptionBackend {
  Completer<void>? opening;
  final requests = <Completer<TranscriptionResult>>[];
  int starts = 0;
  int stops = 0;
  @override
  bool isRunning = false;
  @override
  String get id => 'deferred-test';
  @override
  String get displayName => 'Deferred test backend';
  @override
  bool get isAvailable => true;
  @override
  int get inputSampleRate => BasicPitchGeometry.sampleRate;
  @override
  int get windowSamples => BasicPitchGeometry.windowSamples;
  @override
  Future<void> start() async {
    starts++;
    await opening?.future;
    isRunning = true;
  }

  @override
  Future<void> stop() async {
    stops++;
    isRunning = false;
  }

  @override
  Future<TranscriptionResult>? transcribe(Float64List window) {
    final pending = Completer<TranscriptionResult>();
    requests.add(pending);
    return pending.future;
  }
}

class _TraceBackend extends _Backend implements BasicPitchTraceBackend {
  final traceRequests = <bool>[];
  final noteHeadRequests = <bool>[];

  @override
  Future<TranscriptionResult>? transcribe(Float64List window,
      {bool includeActivations = false, bool includeNoteHeads = false}) {
    traceRequests.add(includeActivations);
    noteHeadRequests.add(includeNoteHeads);
    return super.transcribe(window);
  }
}

class _RecordingOutput extends SilentToneGenerator
    implements PracticeAudioOutput {
  final frequencies = <double>[];
  List<int>? played;
  Completer<void>? completion;

  @override
  void playNote(double frequency) => frequencies.add(frequency);

  @override
  bool get supportsPracticeAudio => true;

  @override
  Future<void> playPracticeAudio(PracticeRecording recording,
      {int startSample = 0}) {
    played = recording.chunksFrom(startSample).expand((block) => block).toList();
    completion = Completer<void>();
    return completion!.future;
  }

  @override
  void stopPracticeAudio() {
    final pending = completion;
    if (pending != null && !pending.isCompleted) pending.complete();
  }
}

class _ScoreReplayOutput extends SilentToneGenerator
    implements PracticeChordOutput {
  final voices = <List<double>>[];
  final attacks = <Set<double>?>[];
  int stops = 0;

  @override
  void playNote(double frequency) => voices.add([frequency]);

  @override
  void playChord(List<double> frequencies, {Set<double>? attacks}) {
    voices.add(frequencies);
    this.attacks.add(attacks);
  }

  @override
  void stopNote() => stops++;
}

class _PracticeFilePicker extends FilePicker {
  String? savedName;
  Uint8List? savedBytes;
  PlatformFile? pickedFile;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final file = pickedFile;
    return file == null ? null : FilePickerResult([file]);
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    savedName = fileName;
    savedBytes = bytes;
    return fileName;
  }
}

Finder _transcriptionSwitch() => find.descendant(
      of: find.bySemanticsLabel('Recognize notes'),
      matching: find.byType(Switch),
    );

const _oldAnswer = TranscriptionResult(
    [TranscribedNote(84, 0.9, 0.8)], Duration(milliseconds: 1));
const _newAnswer = TranscriptionResult(
    [TranscribedNote(87, 0.9, 0.8)], Duration(milliseconds: 1));

void main() {
  Future<void> mount(
      WidgetTester tester, _Microphone microphone, _Backend backend,
      {Stream<(String, Uint8List)>? practiceDocuments,
      ToneGeneratorService? toneGenerator,
      bool showCents = false}) async {
    SharedPreferences.setMockInitialValues({
      if (showCents) 'transcription_show_cents': true,
    });
    tester.view.physicalSize = const Size(412, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(TunerApp(
      audioService: microphone,
      toneGenerator: toneGenerator ?? SilentToneGenerator(),
      transcriptionBackend: backend,
      practiceDocuments: practiceDocuments,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapMicrophone(WidgetTester tester) async {
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  Future<void> waitForWorker(WidgetTester tester, Finder target) async {
    for (var attempt = 0;
        target.evaluate().isEmpty && attempt < 100;
        attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(target, findsOneWidget);
  }

  Future<void> importReference(WidgetTester tester, List<String> steps) async {
    const title = 'Cello reference.musicxml';
    final bytes = utf8.encode('''
      <score-partwise>
        <part-list><score-part id="P1"><part-name>Cello</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
          <attributes><divisions>1</divisions></attributes>
          ${steps.map((step) => '<note><pitch><step>$step</step><octave>3</octave></pitch>'
            '<duration>1</duration><type>quarter</type></note>').join()}
        </measure></part>
      </score-partwise>
    ''');
    FilePicker.platform = _PracticeFilePicker()
      ..pickedFile = PlatformFile(
        name: title,
        size: bytes.length,
        readStream: Stream.value(bytes),
      );
    final import = find.byTooltip('Import reference score');
    await tester.ensureVisible(import);
    await tester.tap(import);
    await waitForWorker(tester, find.text(title));
  }

  Future<void> compare(WidgetTester tester, String summary) async {
    if (find.byType(PracticeReferenceView).evaluate().isEmpty) {
      final reference = find.byTooltip('View reference');
      await tester.ensureVisible(reference);
      await tester.tap(reference);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Compare with take'));
    await waitForWorker(tester, find.text(summary));
  }

  testWidgets('opted-in audio replays across pauses and can be deleted',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    final output = _RecordingOutput();
    await mount(tester, microphone, backend, toneGenerator: output);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tapMicrophone(tester);
    microphone.callbacks.last(Uint8List.fromList([81, 82]));
    await tapMicrophone(tester);
    Future<void> finishInference() async {
      for (final request in backend.requests) {
        if (!request.isCompleted) request.complete(TranscriptionResult.empty);
      }
      await tester.pumpAndSettle();
    }

    await finishInference();
    expect(find.text('Play original audio'), findsNothing);
    final optIn = find.textContaining('Keep audio in memory for next take');
    await tester.ensureVisible(optIn);
    await tester.tap(optIn);
    await tester.pumpAndSettle();
    await tapMicrophone(tester);
    final first = microphone.callbacks.last;
    first(Uint8List.fromList([1, 2, 3, 4]));
    await tester.pump();
    final pause = find.text('Pause take');
    await tester.ensureVisible(pause);
    await tester.tap(pause);
    await tester.pump();
    first(Uint8List.fromList([99, 99]));
    await finishInference();
    await tester.tap(find.text('Resume take'));
    await tester.pumpAndSettle();
    microphone.callbacks.last(Uint8List.fromList([5, 6]));
    await tapMicrophone(tester);
    await finishInference();
    final replay = find.text('Play original audio');
    await tester.ensureVisible(replay);
    await tester.tap(replay);
    await tester.pumpAndSettle();
    expect(output.played, [1, 2, 3, 4, 5, 6]);
    expect(output.completion?.isCompleted, isFalse);
    await tester.tap(find.byTooltip('Delete take audio'));
    await tester.pumpAndSettle();
    expect(output.completion?.isCompleted, isTrue);
    expect(replay, findsNothing);
    expect(
        tester
            .widget<FilterChip>(
                find.ancestor(of: optIn, matching: find.byType(FilterChip)))
            .selected,
        isFalse);
    await dispose(tester);
  });

  testWidgets('the pitch trace exports voiced and silent frames across a pause',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tapMicrophone(tester);
    microphone.play(samples: 6144, frequency: 196);
    await tester.pump();
    final pause = find.text('Pause take');
    await tester.ensureVisible(pause);
    await tester.tap(pause);
    await tester.pump();
    backend.requests.single.complete(TranscriptionResult.empty);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Resume take'));
    await tester.pumpAndSettle();
    microphone.play(samples: 6144, frequency: 0);
    await tapMicrophone(tester);
    backend.requests.last.complete(TranscriptionResult.empty);
    await tester.pumpAndSettle();

    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.tap(find.byTooltip('Export take'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pitch trace (CSV)'));
    await tester.pumpAndSettle();
    expect(picker.savedName, 'crisptuner-take-1-pitch-trace.csv');
    final rows = const LineSplitter()
        .convert(utf8.decode(picker.savedBytes!))
        .map((row) => row.split(','))
        .toList();
    expect(rows, hasLength(7));
    expect(rows.first, [
      'start_sample',
      'end_sample',
      'segment_start_sample',
      'sample_rate_hz',
      'detector',
      'raw_hz',
      'refined_hz',
      'voiced',
      'confidence',
      'rms',
      'accepted_for_tuning',
    ]);
    expect(rows[1].take(5), ['0', '4096', '0', '44100', 'yin']);
    expect(double.parse(rows[1][5]), closeTo(196, 1));
    expect(double.parse(rows[1][6]), closeTo(196, 1));
    expect(rows[1].last, 'true');
    expect(rows[4], [
      '6144',
      '10240',
      '6144',
      '44100',
      'yin',
      '',
      '',
      'false',
      '0.0',
      '0.0',
      'false',
    ]);
    expect(rows.last.take(3), ['8192', '12288', '6144']);
    await dispose(tester);
  });

  for (final fixture in [
    ('C2', 36, 65.406, 2048, 'shortPitchObservations'),
    ('E1', 28, 41.2034446, 3072, 'lowBassPitchObservations'),
  ]) {
    final (name, midi, frequency, window, observationKey) = fixture;
    testWidgets(
        'short $name review uses the fallback without changing the trace',
        (tester) async {
      final microphone = _Microphone();
      final backend = _Backend();
      await mount(tester, microphone, backend);
      await tester.tap(_transcriptionSwitch());
      await tester.pumpAndSettle();
      if (midi == 28) {
        await tester.tap(find.byTooltip('Exercises'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cello').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Double bass').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open strings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Start exercise'));
        await tester.pumpAndSettle();
      } else {
        await tapMicrophone(tester);
      }
      microphone.play(
          samples: 8820, frequency: frequency * math.pow(2, -12 / 1200));
      await tapMicrophone(tester);
      const end = BasicPitchGeometry.windowSamples *
          1000 /
          BasicPitchGeometry.sampleRate;
      backend.requests.single.complete(TranscriptionResult(
        const [],
        const Duration(milliseconds: 1),
        events: [NoteEvent(end - 200, end - 50, midi, 96)],
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Score'));
      await tester.pumpAndSettle();
      tester
          .widget<MultiSystemView>(find.byType(MultiSystemView))
          .onElementTap!('note-0');
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<PracticePitchContour>(find.byType(PracticePitchContour))
              .windowSamples,
          window);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      final picker = _PracticeFilePicker();
      FilePicker.platform = picker;
      final menu = find.byTooltip('Export take');
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('JSON'));
      await tester.pumpAndSettle();
      final take = jsonDecode(utf8.decode(picker.savedBytes!));
      final note = (take['events'] as List).single;
      expect(note['cents'], closeTo(-12, 1));
      expect(note['measurementWindowSamples'], window);
      expect(take[observationKey], isNotEmpty);

      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pitch trace (CSV)'));
      await tester.pumpAndSettle();
      final firstFrame = const LineSplitter()
          .convert(utf8.decode(picker.savedBytes!))[1]
          .split(',');
      expect(firstFrame.take(2), ['0', '4096']);
      await dispose(tester);
    });
  }

  testWidgets('a pending permission request can be stopped from the UI',
      (tester) async {
    final microphone = _Microphone()..permission = Completer<bool>();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    expect(find.byTooltip('Stop tuning'), findsOneWidget);
    await tapMicrophone(tester);
    microphone.permission!.complete(true);
    await tester.pumpAndSettle();
    expect(microphone.callbacks, isEmpty);
    expect(find.byTooltip('Start tuning'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('an incoming score opens and a later handoff replaces its sheet',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    final documents = StreamController<(String, Uint8List)>();
    addTearDown(documents.close);
    await mount(tester, microphone, backend,
        practiceDocuments: documents.stream);
    final score = Uint8List.fromList(utf8.encode('''
      <score-partwise>
        <part-list><score-part id="P1"><part-name>Cello</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
          <attributes>
            <divisions>2</divisions><key><fifths>-2</fifths></key>
            <time><beats>6</beats><beat-type>8</beat-type></time>
            <clef><sign>C</sign><line>4</line></clef>
          </attributes>
          <note><pitch><step>D</step><octave>3</octave></pitch>
            <duration>6</duration><type>half</type><dot/></note>
        </measure></part>
      </score-partwise>
    '''));
    Future<void> send(String title) async {
      documents.add(('$title.musicxml', score));
      final heading = find.text('$title.musicxml');
      for (var attempt = 0;
          heading.evaluate().isEmpty && attempt < 100;
          attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(heading, findsOneWidget);
    }

    await send('First composition');
    await send('Second composition');
    expect(find.text('First composition.musicxml'), findsNothing);
    expect(microphone.callbacks, isEmpty);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PracticeReferenceView), findsNothing);
    await tester.tap(find.byTooltip('View reference'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();
    microphone.play(samples: 13230, frequency: 146.832);
    await tester.pump();
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 270, end - 20, 50, 96)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    final staff = tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    expect(staff.score.clef, Clef.tenor);
    expect(staff.score.timeSignature, const TimeSignature(6, 8));
    expect(staff.score.keySignature.fifths, -2);
    await dispose(tester);
  });

  testWidgets('timing issues filter uses onset and duration independently',
      (tester) async {
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const pitches = [50, 52, 53, 55, 57];
    final score = Score(clef: Clef.bass, measures: [
      Measure([
        for (final midi in pitches.take(4))
          NoteElement(
              pitches: [Pitch.fromMidi(midi)], duration: NoteDuration.quarter),
      ]),
      Measure([
        NoteElement(
            pitches: [Pitch.fromMidi(pitches.last)],
            duration: NoteDuration.quarter),
      ]),
    ]);
    final melody = referenceMelody(score)!;
    final rows = <ComparisonRow>[
      for (final (index, note) in melody.indexed)
        (
          kind: index == 4 ? ComparisonKind.unassessed : ComparisonKind.matched,
          expected: note,
          played: index == 4
              ? null
              : PracticedNote(note.midi, 0, index * 500, (index + 1) * 500,
                  index == 3 ? 16.0 : 0.0, 3),
          onsetErrorSeconds: const [null, .12, -.049, .05, null][index],
          durationErrorSeconds: const [null, .05, -.06, 0.0, null][index],
        ),
    ];
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: PracticeReferenceView(
          reference: PracticeReference('Timing fixture', [score]),
          palette: TunerPalette.light,
          initialStaffIndex: 0,
          onStaffChanged: (_) {},
          compare: (_, expandRepeats, range) async => rows,
          initialTranspose: 0,
          onTransposeChanged: (_) {},
          canTranspose: false,
          toleranceCents: 5,
          onRemove: () {},
        ),
      ),
    ));
    await tester.tap(find.text('Compare with take'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('G3'));
    await tester.pumpAndSettle();
    final g3Focus = find.text('Reference attack 4 of 5 · G3');
    expect(g3Focus, findsOneWidget);

    final timing = find.text('Timing issues only');
    await tester.tap(timing);
    await tester.pumpAndSettle();
    expect(find.text('Reference attack 2 of 5 · E3'), findsOneWidget);
    expect(find.textContaining('120 ms late'), findsOneWidget);
    expect(find.textContaining('Held 60 ms shorter'), findsOneWidget);
    expect(find.text('G3'), findsNothing);
    expect(find.text('Unassessed A3'), findsNothing);
    expect(
        find.text('4 matched · 0 different · 0 missed · 0 added · 1 unassessed'),
        findsOneWidget);

    await tester.tap(timing);
    await tester.pumpAndSettle();
    expect(g3Focus, findsOneWidget);
    await tester.tap(timing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pitch issues only'));
    await tester.pumpAndSettle();
    expect(g3Focus, findsOneWidget);
    expect(find.text('E3'), findsNothing);
  });

  testWidgets('imports a reference, compares a finished take and removes it',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    final output = _RecordingOutput();
    await mount(tester, microphone, backend, toneGenerator: output);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    final bytes = utf8.encode('''
      <score-partwise>
        <part-list><score-part id="P1"><part-name>Cello</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
          <attributes><divisions>1</divisions><staves>2</staves></attributes>
          <note><pitch><step>D</step><octave>3</octave></pitch>
            <duration>1</duration><type>quarter</type><staff>1</staff></note>
          <backup><duration>1</duration></backup>
          <note><pitch><step>G</step><octave>2</octave></pitch>
            <duration>1</duration><type>quarter</type><staff>2</staff></note>
          <barline location="right"><repeat direction="backward"/></barline>
        </measure></part>
      </score-partwise>
    ''');
    FilePicker.platform = _PracticeFilePicker()
      ..pickedFile = PlatformFile(
        name: 'Cello.musicxml',
        size: bytes.length,
        readStream: Stream.value(bytes),
      );

    await tester.tap(find.byTooltip('Import reference score'));
    final title = find.text('Cello.musicxml');
    await waitForWorker(tester, title);
    expect(microphone.callbacks, isEmpty);
    await tester.tap(find.text('Staff 1 Cello'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff 2 Cello').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('View reference'));
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<int>>(
                find.widgetWithText(DropdownButton<int>, 'Staff 2 Cello'))
            .value,
        1);
    expect(find.text('Compare with take'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    final keepAudio = find.textContaining('Keep audio in memory for next take');
    await tester.ensureVisible(keepAudio);
    await tester.tap(keepAudio);
    await tester.pumpAndSettle();
    await tapMicrophone(tester);
    microphone.play(samples: 13230, frequency: 97);
    await tester.pump();
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 270, end - 20, 43, 96)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('View reference'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare with take'));
    await waitForWorker(
        tester,
        find.text(
            '1 matched · 0 different · 0 missed · 0 added · 1 unassessed'));
    final measure = find.byKey(const ValueKey('comparisonMeasure'));
    expect(find.text('Reference attack 1 of 2 · G2'), findsOneWidget);
    expect(find.byTooltip('Play from G2'), findsOneWidget);
    expect(find.byTooltip('Play original audio from G2'), findsOneWidget);
    final matchedInk =
        tester.widget<MultiSystemView>(measure).elementColors.values.single;
    await tester.tap(find.text('Unassessed G2'));
    await tester.pumpAndSettle();
    expect(
        find.text('Reference attack 2 of 2 · Unassessed G2'), findsOneWidget);
    expect(tester.widget<MultiSystemView>(measure).elementColors.values.single,
        isNot(matchedInk));
    final pitchIssues = find.text('Pitch issues only');
    await tester.tap(pitchIssues);
    await tester.pumpAndSettle();
    expect(find.text('Unassessed G2'), findsNothing);
    expect(find.text('Reference attack 1 of 2 · G2'), findsOneWidget);
    expect(find.byTooltip('Play from G2'), findsOneWidget);
    await tester.tap(pitchIssues);
    await tester.pumpAndSettle();
    expect(
        find.text('Reference attack 2 of 2 · Unassessed G2'), findsOneWidget);
    final timing = find.text('Timing issues only');
    await tester.tap(timing);
    await tester.pumpAndSettle();
    expect(find.text('A timing estimate needs a matched note before and after.'),
        findsOneWidget);
    await tester.tap(timing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Follow repeats'));
    await waitForWorker(
        tester,
        find.text(
            '1 matched · 0 different · 0 missed · 0 added · 0 unassessed'));
    expect(find.text('Reference attack 1 of 1 · G2'), findsOneWidget);

    await tester.tap(find.byTooltip('Play from G2'));
    await tester.pumpAndSettle();
    expect(output.frequencies, [closeTo(98, .01)]);
    expect(output.played, isNull);
    expect(find.byType(PracticeReferenceView), findsNothing);
    const repeatedComparison =
        '1 matched · 0 different · 0 missed · 0 added · 1 unassessed';
    await compare(tester, repeatedComparison);
    await tester.tap(find.byTooltip('Play original audio from G2'));
    await tester.pumpAndSettle();
    expect(output.played, isNotEmpty);
    expect(output.played!.length, lessThan(13230 * 2));
    expect(output.frequencies, hasLength(1));
    final stop = find.text('Stop playback');
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(output.completion?.isCompleted, isTrue);

    await compare(tester, repeatedComparison);
    await tester.tap(find.byTooltip('Remove reference'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('View reference'), findsNothing);
    await dispose(tester);
  });

  testWidgets('a violin scale uses treble clef and violin fingering live',
      (tester) async {
    final microphone = _Microphone();
    await mount(tester, microphone, _Backend());
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cello').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Violin').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('G major scale'));
    await tester.pumpAndSettle();
    final view = tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    expect(view.score.clef, Clef.treble);
    expect(view.score.annotations.map((annotation) => annotation.text),
        contains('G3:1'));
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();
    expect(find.text('Open G3 string'), findsOneWidget);
    await tester.tap(find.byTooltip('Next target note'));
    await tester.pumpAndSettle();
    expect(find.text('G3 string · finger 1 on A3'), findsOneWidget);
    microphone.play(samples: 13230, frequency: 220);
    await tester.pump();
    expect(find.textContaining('In Tune'), findsWidgets);
    await dispose(tester);
  });

  testWidgets('a double bass exercise shows written notes and hears low E',
      (tester) async {
    final microphone = _Microphone();
    await mount(tester, microphone, _Backend());
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cello').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Double bass').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open strings'));
    await tester.pumpAndSettle();
    final written =
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    expect(written.score.clef, Clef.bass);
    expect(
        (written.score.measures.first.elements.first as NoteElement)
            .pitches
            .single
            .midiNumber,
        40);
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();
    expect(find.text('Target E1 · 1/7'), findsOneWidget);
    expect(find.text('Open E1 string'), findsOneWidget);
    expect(find.text('Play E1'), findsOneWidget);
    final noise = math.Random(271);
    final attack = ByteData(8820 * 2);
    for (var index = 0; index < 8820; index++) {
      attack.setInt16(index * 2, noise.nextInt(2400) - 1200, Endian.little);
    }
    microphone.callbacks.last(attack.buffer.asUint8List());
    await tester.pump();
    expect(
        find.text('Sound heard · waiting for a stable pitch'), findsOneWidget);
    expect(find.text('Target E1 · 1/7'), findsOneWidget);
    microphone.play(samples: 22050, frequency: 41.2034446);
    await tester.pump();
    expect(find.text('In Tune ✓ · 0¢'), findsOneWidget);
    microphone.play(samples: 8820, frequency: 0);
    await tester.pump();
    expect(find.text('Play E1'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('a live score notehead selects the pitch to practice',
      (tester) async {
    final microphone = _Microphone();
    await mount(tester, microphone, _Backend(), showCents: true);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('D major scale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();
    expect(find.text('Target D3 · 1/15'), findsOneWidget);

    MultiSystemView staff() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    staff().onElementTap!('note2');
    await tester.pumpAndSettle();
    expect(staff().elementColors.keys, ['note2']);
    expect(find.text('Target F#3 · 3/15'), findsOneWidget);
    expect(find.text('D3 string · finger 3 on F#3'), findsOneWidget);

    microphone.play(samples: 13230, frequency: 164.8138);
    await tester.pump();
    expect(find.textContaining('Heard E3'), findsOneWidget);
    final wrongInk = staff().elementColors.values.single;
    microphone.play(samples: 13230, frequency: 184.9972);
    await tester.pump();
    expect(find.text('In Tune ✓ · 0¢'), findsOneWidget);
    expect(staff().elementColors.values.single, isNot(wrongInk));

    microphone.play(
        samples: 13230, frequency: 184.9972 * math.pow(2, 14 / 1200));
    await tester.pump();
    final sharpInk = staff().elementColors['note2'];
    microphone.play(samples: 13230, frequency: 195.9977);
    await tester.pump();
    expect(find.text('Target G3 · 4/15'), findsOneWidget);
    expect(find.text('In Tune ✓ · 0¢'), findsOneWidget);
    expect(staff().elementColors.keys, unorderedEquals(['note2', 'note3']));
    expect(staff().elementColors['note2'], sharpInk);
    expect(staff().elementColors['note3'], isNot(sharpInk));
    expect(staff().score.annotations.single.text, '+14¢');
    await dispose(tester);
  });

  testWidgets('holding a guide target leaves manual selection and tuning live',
      (tester) async {
    final microphone = _Microphone();
    await mount(tester, microphone, _Backend());
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('D major scale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();

    final holdChip = find.widgetWithText(FilterChip, 'Hold target');
    bool holding() => tester.widget<FilterChip>(holdChip).selected;
    expect(holding(), isFalse);
    await tester.ensureVisible(holdChip);
    await tester.tap(holdChip);
    await tester.pumpAndSettle();
    expect(holding(), isTrue);
    microphone.play(samples: 13230, frequency: 146.832);
    microphone.play(samples: 13230, frequency: 164.8138);
    await tester.pump();
    expect(find.text('Target D3 · 1/15'), findsOneWidget);
    expect(find.textContaining('Heard E3'), findsOneWidget);

    tester
        .widget<MultiSystemView>(find.byType(MultiSystemView))
        .onElementTap!('note2');
    await tester.pumpAndSettle();
    expect(holding(), isTrue);
    expect(find.text('Target F#3 · 3/15'), findsOneWidget);
    microphone.play(samples: 13230, frequency: 184.9972);
    await tester.pump();
    expect(find.text('In Tune ✓ · 0¢'), findsOneWidget);

    await tester.tap(holdChip);
    await tester.pumpAndSettle();
    expect(holding(), isFalse);
    microphone.play(samples: 13230, frequency: 195.9977);
    await tester.pump();
    expect(find.text('Target G3 · 4/15'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('a new bowed attack advances the guide without a silent gap',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repeated bows'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();

    const first = 13230;
    const dip = 4096;
    final signal = ByteData((first * 2 + dip) * 2);
    for (var index = 0; index < signal.lengthInBytes ~/ 2; index++) {
      final amplitude = index >= first && index < first + dip ? 1800 : 12000;
      final phase = 2 * math.pi * 146.832 * index / 44100;
      signal.setInt16(
          index * 2, (amplitude * math.sin(phase)).round(), Endian.little);
    }
    final pcm = signal.buffer.asUint8List();
    microphone.callbacks.last(Uint8List.sublistView(pcm, 0, first * 2));
    await tester.pump();
    expect(find.text('Target D3 · 1/32'), findsOneWidget);
    microphone.callbacks.last(Uint8List.sublistView(pcm, first * 2));
    await tester.pump();
    expect(find.text('Target D3 · 2/32'), findsOneWidget);
    expect(find.text('In Tune ✓ · 0¢'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('slower reference playback scales notes, rests and highlights',
      (tester) async {
    final microphone = _Microphone();
    final output = _ScoreReplayOutput();
    await mount(tester, microphone, _Backend(), toneGenerator: output);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sustained notes'));
    await tester.pumpAndSettle();
    final speed = find.descendant(
      of: find.byTooltip('Reference playback speed'),
      matching: find.byType(DropdownButton<int>),
    );
    expect(tester.widget<DropdownButton<int>>(speed).value, 100);
    await tester.tap(speed);
    await tester.pumpAndSettle();
    expect(find.text('75%'), findsOneWidget);
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    final play = find.text('Play reference melody');
    await tester.tap(play);
    await tester.pump();
    expect(find.text('Playing D3 · 1/4'), findsOneWidget);
    expect(tester.widget<DropdownButton<int>>(speed).onChanged, isNull);
    await tester.pump(const Duration(milliseconds: 7999));
    expect(find.text('Playing D3 · 1/4'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Rest'), findsOneWidget);
    final staff = find.byType(MultiSystemView);
    expect(tester.widget<MultiSystemView>(staff).elementColors, isEmpty);
    expect(output.voices, hasLength(1));

    await tester.pump(const Duration(milliseconds: 7999));
    expect(find.text('Rest'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Playing A3 · 2/4'), findsOneWidget);
    expect(tester.widget<MultiSystemView>(staff).elementColors.keys, ['note0']);
    await tester.tap(find.text('Stop playback'));
    await tester.pumpAndSettle();
    expect(play, findsOneWidget);
    final score = tester.widget<MultiSystemView>(staff).score;
    expect(score.measures, hasLength(7));
    expect(score.tempo?.quarterBpm, 60);
    expect(tester.widget<DropdownButton<int>>(speed).value, 50);
    expect(microphone.callbacks, isEmpty);
    await dispose(tester);
  });

  testWidgets('a selected exercise range previews, guides and compares both endpoints',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    final output = _ScoreReplayOutput();
    await mount(tester, microphone, backend, toneGenerator: output);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open strings'));
    await tester.pumpAndSettle();
    MultiSystemView staff() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    staff().onElementTap!('exercise-2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set end note'));
    await tester.pumpAndSettle();
    staff().onElementTap!('exercise-1');
    await tester.pumpAndSettle();
    expect(find.text('Tap an end note at or after the start.'), findsOneWidget);
    staff().onElementTap!('exercise-3');
    await tester.pumpAndSettle();
    expect(find.text('End at A3'), findsOneWidget);
    expect(
        staff().elementColors.keys, unorderedEquals(['exercise-2', 'exercise-3']));

    final preview = find.text('Play from D3');
    await tester.tap(preview);
    await tester.pump();
    expect(find.text('Playing D3 · 3/7'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Playing A3 · 4/7'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(output.voices, hasLength(2));
    expect(preview, findsOneWidget);

    await tester.tap(find.text('Start exercise from D3'));
    await tester.pumpAndSettle();
    expect(find.text('Target D3 · 1/2'), findsOneWidget);
    final previous = find.ancestor(
      of: find.byTooltip('Previous target note'),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(previous).onPressed, isNull);

    microphone.play(samples: 13230, frequency: 146.832);
    await tester.pump();
    expect(find.text('In Tune ✓ · 0¢'), findsOneWidget);
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 270, end - 20, 50, 96)],
    ));
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(442);
    await closeTunerSettings(tester);
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    final export = find.byTooltip('Export take');
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final saved = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(saved['schemaVersion'], 1);
    expect(saved['referenceA4Hz'], 440);
    expect(saved['referencePassage'], {
      'title': 'Open strings',
      'exerciseId': 'cello/openStrings',
      'staffIndex': 0,
      'transpositionSemitones': 0,
      'startAttackIndex': 2,
      'endAttackIndex': 3,
    });
    final saveSummary = find.text('Save to practice history');
    await tester.ensureVisible(saveSummary);
    await tester.tap(saveSummary);
    await tester.pumpAndSettle();
    final history = find.byTooltip('Practice history');
    await tester.ensureVisible(history);
    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(find.textContaining('Reference notes 3–4'), findsOneWidget);
    await tester.tap(find.text('Open strings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open saved passage'));
    await tester.pumpAndSettle();
    expect(find.text('Play from D3'), findsOneWidget);
    expect(find.text('End at A3'), findsOneWidget);
    expect(staff().elementColors.keys, unorderedEquals(['exercise-2', 'exercise-3']));
    expect(microphone.callbacks, hasLength(1));
    await compare(
        tester, '1 matched · 0 different · 0 missed · 0 added · 1 unassessed');
    expect(find.text('Comparing D3 through A3'), findsOneWidget);
    expect(find.text('Reference attack 3 of 7 · D3'), findsOneWidget);
    await tester.tap(find.text('Unassessed A3'));
    await tester.pumpAndSettle();
    final selected = find.text('Reference attack 4 of 7 · Unassessed A3');
    expect(selected, findsOneWidget);

    await tester.tap(find.text('Hear reference passage'));
    await tester.pump();
    expect(find.text('Playing D3 · 3/7'), findsOneWidget);
    expect(output.voices.last.single, closeTo(146.832, .01));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Playing A3 · 4/7'), findsOneWidget);
    expect(output.voices.last.single, closeTo(220, .01));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(output.voices, hasLength(4));
    expect(microphone.callbacks, hasLength(1));
    expect(selected, findsOneWidget);

    await tester.tap(find.text('Start another take of this passage'));
    await tester.pumpAndSettle();
    expect(find.byType(PracticeReferenceView), findsNothing);
    expect(microphone.callbacks, hasLength(2));
    expect(find.text('Target D3 · 1/2'), findsOneWidget);
    expect(find.text('Play D3'), findsOneWidget);
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    final next = find.byTooltip('Next target note');
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Target A3 · 2/2'), findsOneWidget);
    expect(tester.widget<IconButton>(find.ancestor(
        of: next, matching: find.byType(IconButton))).onPressed, isNull);
    await dispose(tester);
  });

  testWidgets('a built-in cello exercise starts and compares its own take',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    final output = _ScoreReplayOutput();
    await mount(tester, microphone, backend, toneGenerator: output);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open strings'));
    await tester.pumpAndSettle();
    expect(find.text('Open strings'), findsOneWidget);
    expect(find.text('Compare with take'), findsNothing);
    await tester.tap(find.byTooltip('Transpose up a semitone'));
    await tester.pumpAndSettle();
    expect(find.text('+1 semitones'), findsOneWidget);
    final preview = find.text('Play reference melody');
    await tester.tap(preview);
    await tester.pump();
    expect(output.voices.single.single, closeTo(69.296, .01));
    expect(microphone.callbacks, isEmpty);
    expect(find.text('Stop playback'), findsOneWidget);
    MultiSystemView previewStaff() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));
    expect(find.text('Playing C#2 · 1/7'), findsOneWidget);
    expect(previewStaff().elementColors.keys, ['note0']);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(output.voices, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(output.voices.last.single, closeTo(103.826, .01));
    expect(find.text('Playing G#2 · 2/7'), findsOneWidget);
    expect(previewStaff().elementColors.keys, ['note1']);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Playing D#3 · 3/7'), findsOneWidget);
    expect(previewStaff().elementColors.keys, ['note0']);
    await tester.tap(find.byTooltip('Transpose down a semitone'));
    await tester.pumpAndSettle();
    expect(preview, findsOneWidget);
    expect(previewStaff().score.measures, hasLength(4));
    expect(previewStaff().elementColors, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(output.voices, hasLength(3));
    previewStaff().onElementTap!('exercise-2');
    await tester.pumpAndSettle();
    expect(previewStaff().elementColors.keys, ['exercise-2']);
    final loop = find.text('Loop preview');
    await tester.tap(loop);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play from D3'));
    await tester.pump();
    expect(find.text('Playing D3 · 3/7'), findsOneWidget);
    expect(output.voices.last.single, closeTo(146.832, .01));
    await tester.pump(const Duration(seconds: 10));
    expect(output.voices, hasLength(8));
    expect(find.text('Rest'), findsOneWidget);
    expect(previewStaff().elementColors, isEmpty);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(find.text('Rest'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(output.voices, hasLength(9));
    expect(find.text('Playing D3 · 3/7'), findsOneWidget);
    await tester.tap(find.text('Stop playback'));
    await tester.pumpAndSettle();
    expect(previewStaff().elementColors.keys, ['exercise-2']);
    await tester.tap(find.byTooltip('Clear preview start note'));
    await tester.tap(loop);
    await tester.pumpAndSettle();
    expect(previewStaff().elementColors, isEmpty);
    await tester.tap(preview);
    await tester.pump();
    expect(output.voices.last.single, closeTo(65.406, .01));
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(output.voices, hasLength(10));
    expect(microphone.callbacks, hasLength(1));
    expect(find.byTooltip('Stop tuning'), findsOneWidget);
    expect(find.text('Target C2 · 1/7'), findsOneWidget);
    final score = find.byType(MultiSystemView);
    Color activeInk() =>
        tester.widget<MultiSystemView>(score).elementColors.values.single;
    final waitingInk = activeInk();

    microphone.play(
        samples: 13230, frequency: 65.4064 * math.pow(2, 15 / 1200));
    await tester.pump();
    expect(find.textContaining('+15¢'), findsWidgets);
    final sharpInk = activeInk();
    expect(sharpInk, isNot(waitingInk));
    microphone.play(samples: 13230, frequency: 65.4064);
    await tester.pump();
    expect(activeInk(), isNot(anyOf(waitingInk, sharpInk)));
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 270, end - 20, 36, 96)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('View reference'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare with take'));
    final summary = find
        .text('1 matched · 0 different · 0 missed · 0 added · 6 unassessed');
    for (var attempt = 0;
        summary.evaluate().isEmpty && attempt < 100;
        attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(summary, findsOneWidget);
    final measure = tester.widget<MultiSystemView>(
        find.byKey(const ValueKey('comparisonMeasure')));
    expect(measure.elementColors.keys, unorderedEquals(['note0', 'note1']));
    expect(
        measure.elementColors['note0'], isNot(measure.elementColors['note1']));
    measure.onElementTap!('note1');
    await tester.pumpAndSettle();
    expect(
        find.text('Reference attack 2 of 7 · Unassessed G2'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('D major scale'));
    await tester.pumpAndSettle();
    expect(find.text('D major scale'), findsOneWidget);
    expect(find.text('Compare with take'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open strings'));
    await tester.pumpAndSettle();
    expect(find.text('Compare with take'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('pause cancels opening capture and resume starts a fresh stream',
      (tester) async {
    final microphone = _Microphone()..opening = Completer<void>();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    expect(microphone.callbacks, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    microphone.opening!.complete();
    await tester.pumpAndSettle();
    expect(microphone.stops, 1);
    expect(find.byTooltip('Start tuning'), findsOneWidget);
    microphone.opening = null;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(microphone.callbacks, hasLength(2));
    expect(find.byTooltip('Stop tuning'), findsOneWidget);
    await dispose(tester);
  });

  for (final failOld in [false, true]) {
    testWidgets(
        'late transcription ${failOld ? 'error' : 'success'} cannot change a new capture',
        (tester) async {
      final microphone = _Microphone();
      final backend = _Backend();
      await mount(tester, microphone, backend);
      await tester.tap(_transcriptionSwitch());
      await tester.pump();
      // Enabling the mode alone does not start a worker with no microphone.
      expect(backend.starts, 0);
      await tapMicrophone(tester);
      microphone.play();
      await tester.pump();
      expect(backend.requests, hasLength(1));

      await tapMicrophone(tester);
      expect(find.text('C6'), findsNothing);
      await tapMicrophone(tester);
      microphone.play();
      await tester.pump();
      expect(backend.requests, hasLength(2));
      backend.requests[1].complete(_newAnswer);
      await tester.pump();
      expect(find.text('D#6'), findsOneWidget);

      if (failOld) {
        backend.requests[0].completeError(StateError('old capture failed'));
      } else {
        backend.requests[0].complete(_oldAnswer);
      }
      await tester.pump();
      expect(find.text('D#6'), findsOneWidget);
      expect(find.text('C6'), findsNothing);
      expect(tester.widget<Switch>(_transcriptionSwitch()).value, isTrue);
      expect(tester.takeException(), isNull);
      await dispose(tester);
      expect(backend.isRunning, isFalse);
      expect(microphone.disposed, isTrue);
    });
  }

  testWidgets('turning the mode off during startup keeps it off',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend()..opening = Completer<void>();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    expect(backend.starts, 1);
    expect(tester.widget<Switch>(_transcriptionSwitch()).value, isTrue);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    backend.opening!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(_transcriptionSwitch()).value, isFalse);
    expect(backend.isRunning, isFalse);
    await dispose(tester);
  });

  testWidgets('a slow model recovers older audio before the final window',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);

    microphone.play(samples: 26460);
    await tester.pump();
    expect(backend.requests, hasLength(1));
    // Let more than two full windows arrive in one callback while busy.
    microphone.play(samples: 202860);
    await tester.pump();
    expect(backend.requests, hasLength(1));

    backend.requests.first.complete(_oldAnswer);
    await tester.pump();
    expect(backend.requests, hasLength(2));
    expect(find.text('C6'), findsNothing);
    const recovered = TranscriptionResult(
      [TranscribedNote(87, 0.9, 0.8)],
      Duration(milliseconds: 1),
      events: [NoteEvent(300, 600, 55, 96)],
    );
    backend.requests.last.complete(recovered);
    await tester.pump();
    expect(backend.requests, hasLength(3));
    expect(find.text('D#6'), findsNothing);

    await tapMicrophone(tester);
    expect(backend.requests, hasLength(3));
    backend.requests.last.complete(TranscriptionResult.empty);
    await tester.pump();
    expect(backend.requests, hasLength(4));
    backend.requests.last.complete(TranscriptionResult.empty);
    await tester.pumpAndSettle();
    expect(find.text('Model analyzed 100% of this take.'), findsOneWidget);
    expect(find.text('G3'), findsOneWidget);
    expect(backend.isRunning, isFalse);

    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.tap(find.byTooltip('Export take'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final saved = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(saved['modelCoverage'], [
      {'startSample': 0, 'endSample': 229320}
    ]);
    expect(saved['events'].single['startSample'], 28666);
    await dispose(tester);
  });

  testWidgets('model coverage leaves a gap when recovery capacity is exceeded',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);

    microphone.play(samples: 26460);
    await tester.pump();
    microphone.play(samples: 326340);
    await tester.pump();
    await tapMicrophone(tester);
    // The drain runs the pending preview, two retained windows and the tail.
    for (var index = 0; index < 4; index++) {
      expect(backend.requests, hasLength(index + 1));
      backend.requests[index].complete(TranscriptionResult.empty);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(backend.requests, hasLength(4));
    expect(find.text('Model analyzed 75% of this take.'), findsOneWidget);
    expect(backend.isRunning, isFalse);
    await dispose(tester);
  });

  testWidgets('the take note list scrolls past the former recent-note limit',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 35280);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.first.complete(TranscriptionResult(
      [],
      const Duration(milliseconds: 1),
      events: [
        for (var i = 0; i < 32; i++)
          NoteEvent(end - 790 + 24 * i, end - 768 + 24 * i, 48 + i, 96),
      ],
    ));
    await tester.pump();
    final list = find.byType(ListView);
    await tester.ensureVisible(list);
    final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)));
    expect(scrollable.position.pixels, 0);
    expect(tester.widget<ListView>(list).childrenDelegate.estimatedChildCount, 32);
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pump();
    final oldest = find.descendant(
        of: list, matching: find.byWidgetPredicate((widget) =>
            widget is Tooltip && (widget.message ?? '').startsWith('C3 ·')));
    expect(oldest.hitTestable(), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('a free take can adopt its suggested key signature',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 17640);
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(TranscriptionResult(
      [],
      const Duration(milliseconds: 1),
      events: [
        for (final (i, midi) in [50, 52, 54, 55, 57, 59, 61].indexed)
          NoteEvent(end - 395 + i * 55, end - 350 + i * 55, midi, 96),
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    Score score() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView)).score;
    expect(score().keySignature.fifths, 0);
    final suggestion = find.text('Use suggested key signature (2 ♯)');
    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(score().keySignature.fifths, 2);
    expect(suggestion, findsNothing);
    await dispose(tester);
  });

  testWidgets('score notes can be removed and restored during review',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 13230);
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 270, end - 20, 55, 96)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    final score = find.byType(MultiSystemView);
    tester.widget<MultiSystemView>(score).onElementTap!('note-0');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove G3 from score'));
    await tester.pumpAndSettle();
    expect(find.text('No notes in the score.'), findsOneWidget);
    expect(score, findsNothing);

    final export = find.byTooltip('Export take');
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(find.text('MusicXML'), findsNothing);
    expect(find.text('MIDI'), findsNothing);
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final data = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(data['events'].single['midi'], 55);
    expect(data['events'].single['excludedFromScore'], isTrue);

    final undo = find.text('Undo score edit');
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(score, findsOneWidget);
    expect(undo, findsNothing);
    await dispose(tester);
  });

  testWidgets(
      'tail cleanup exports revised endings alongside the original score',
      (tester) async {
    final microphone = _Microphone();
    final backend = _TraceBackend();
    final output = _ScoreReplayOutput();
    await mount(tester, microphone, backend, toneGenerator: output);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);

    microphone.play(frequency: 146.832);
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration.zero,
      events: [NoteEvent(140, 1000, 50, 93)],
    ));
    await tester.pumpAndSettle();
    microphone.play(samples: 22050);
    backend.requests.last.complete(const TranscriptionResult(
      [],
      Duration.zero,
      events: [NoteEvent(30, 1100, 55, 96)],
    ));
    await tester.pumpAndSettle();
    await tapMicrophone(tester);
    await tester.pumpAndSettle();
    expect(backend.requests, hasLength(2));

    final score = find.text('Score');
    await tester.ensureVisible(score);
    await tester.tap(score);
    await tester.pumpAndSettle();
    final play = find.text('Play synthesized notes');
    await tester.ensureVisible(play);
    await tester.tap(play);
    await tester.pump(const Duration(milliseconds: 410));
    expect(output.voices.last, [closeTo(146.83, .1), closeTo(196, .1)]);
    expect(output.attacks.last, unorderedMatches([closeTo(196, .1)]));
    final stops = output.stops;
    final trim = find.widgetWithText(FilterChip, 'Trim stale tails');
    await tester.ensureVisible(trim);
    await tester.tap(trim);
    await tester.pump();
    final changed = find.text('1 note ending shortened');
    await waitForWorker(tester, changed);
    expect(output.stops, greaterThan(stops));
    expect(play, findsOneWidget);

    await tester.ensureVisible(play);
    await tester.tap(play);
    await tester.pump(const Duration(milliseconds: 410));
    expect(output.voices.last, [closeTo(196, .1)]);
    expect(output.attacks.last, isEmpty);
    final stop = find.text('Stop playback');
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();

    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    final export = find.byTooltip('Export take');
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final data = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(data['scoreSource'], 'trimmedTails');
    expect(data['events'].first['endSample'], 44100);
    expect(data['scoreEvents'].first['endSample'], 24064);
    expect(data['scoreEvents'].first['startSample'],
        data['events'].first['startSample']);

    await tester.ensureVisible(trim);
    await tester.tap(trim);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(trim).selected, isFalse);
    expect(changed, findsNothing);
    await dispose(tester);
  });

  testWidgets('a solo model score is optional and exports its own events',
      (tester) async {
    final microphone = _Microphone();
    final backend = _TraceBackend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    final optIn = find.text('Prepare solo model score for next take');
    final tile =
        find.ancestor(of: optIn, matching: find.byType(SwitchListTile));
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.ensureVisible(optIn);
    await tester.tap(optIn);
    await closeTunerSettings(tester);
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);
    microphone.play(samples: 19844, frequency: 146.832);
    await tapMicrophone(tester);

    expect(backend.noteHeadRequests, [true]);
    expect(backend.traceRequests, [false]);
    const bins = BasicPitchGeometry.noteBins;
    const lowest = BasicPitchGeometry.lowestMidi;
    final note = Float32List(BasicPitchGeometry.frames * bins);
    for (var frame = 138; frame < 165; frame++) {
      note[frame * bins + 50 - lowest] = .86;
      note[frame * bins + 55 - lowest] = .6;
    }
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(TranscriptionResult(
      const [],
      Duration.zero,
      events: const [
        NoteEvent(end - 380, end - 80, 50, 96),
        NoteEvent(end - 380, end - 80, 55, 96),
      ],
      basicPitchScoreSettings: const (
        overlapTrimming: BasicPitchOverlapTrimming.moderate,
        assistAttacks: true,
      ),
      noteHeads: (note: note, onset: Float32List(note.length)),
    ));
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await closeTunerSettings(tester);
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();

    Set<int> pitches() {
      final score =
          tester.widget<MultiSystemView>(find.byType(MultiSystemView)).score;
      return {
        for (final measure in score.measures)
          for (final element in measure.elements.whereType<NoteElement>())
            for (final pitch in element.pitches) pitch.midiNumber,
      };
    }

    expect(pitches(), {50, 55});
    final settings = find.text(
        'Basic Pitch · Overlap trimming Moderate · Weak attack recovery on');
    expect(settings, findsOneWidget);
    final solo = find.widgetWithText(FilterChip, 'Solo model score');
    expect(tester.widget<FilterChip>(solo).selected, isFalse);
    await tester.ensureVisible(solo);
    await tester.tap(solo);
    await tester.pump();
    await waitForWorker(tester, solo);
    expect(tester.widget<FilterChip>(solo).selected, isTrue);
    expect(pitches(), {50});
    expect(settings, findsNothing);

    final export = find.byTooltip('Export take');
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final data = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(data['scoreSource'], 'soloModel');
    expect(data['basicPitchScoreSettings'], {
      'overlapTrimming': 'moderate',
      'recoverWeakNoteAttacks': true,
    });
    expect(data['events'], hasLength(2));
    expect(data['scoreEvents'].single['midi'], 50);
    expect(data['scoreEvents'].single['cents'], closeTo(0, 1));

    await tester.ensureVisible(solo);
    await tester.tap(solo);
    await tester.pumpAndSettle();
    expect(pitches(), {50, 55});
    expect(settings, findsOneWidget);
    await dispose(tester);
  });

  testWidgets('a solo model score keeps the same pitch across a pause separate',
      (tester) async {
    final microphone = _Microphone();
    final backend = _TraceBackend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    final optIn = find.text('Prepare solo model score for next take');
    await tester.ensureVisible(optIn);
    await tester.tap(optIn);
    await closeTunerSettings(tester);
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);

    const length = BasicPitchGeometry.frameHop * 2 * 8;
    const bins = BasicPitchGeometry.noteBins;
    const pitch = 50;
    final note = Float32List(BasicPitchGeometry.frames * bins);
    for (var frame = 0; frame < BasicPitchGeometry.frames; frame++) {
      note[frame * bins + pitch - BasicPitchGeometry.lowestMidi] = .86;
    }
    final result = TranscriptionResult(const [], Duration.zero,
        noteHeads: (note: note, onset: Float32List(note.length)));

    microphone.play(samples: length, frequency: 146.832);
    final pause = find.text('Pause take');
    await tester.ensureVisible(pause);
    await tester.tap(pause);
    await tester.pump();
    backend.requests.single.complete(result);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume take'));
    await tester.pumpAndSettle();
    microphone.play(samples: length, frequency: 146.832);
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);
    backend.requests.last.complete(result);
    await tester.pumpAndSettle();
    expect(backend.noteHeadRequests, [true, true]);

    final staffTab = find.text('Score');
    await tester.ensureVisible(staffTab);
    await tester.tap(staffTab);
    await tester.pumpAndSettle();
    final solo = find.widgetWithText(FilterChip, 'Solo model score');
    await tester.ensureVisible(solo);
    await tester.tap(solo);
    await tester.pump();
    await waitForWorker(tester, solo);
    expect(tester.widget<FilterChip>(solo).selected, isTrue);

    final export = find.byTooltip('Export take');
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final data = jsonDecode(utf8.decode(picker.savedBytes!));
    final scoreEvents = data['scoreEvents'] as List;
    expect(scoreEvents.map((note) => note['midi']), [pitch, pitch]);
    expect(scoreEvents.map((note) => note['startSample']), [0, length]);
    expect(scoreEvents.map((note) => note['endSample']), [length, 2 * length]);
    await dispose(tester);
  });

  testWidgets('solo reference review leaves missing activations unassessed',
      (tester) async {
    final microphone = _Microphone();
    final backend = _TraceBackend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    final optIn = find.text('Prepare solo model score for next take');
    await tester.ensureVisible(optIn);
    await tester.tap(optIn);
    await closeTunerSettings(tester);
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);

    const length = 19844;
    const modelEnd =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    TranscriptionResult result(int pitch) {
      final note =
          Float32List(BasicPitchGeometry.frames * BasicPitchGeometry.noteBins);
      for (var frame = 138; frame < 165; frame++) {
        note[frame * BasicPitchGeometry.noteBins +
            pitch -
            BasicPitchGeometry.lowestMidi] = .86;
      }
      return TranscriptionResult(const [], Duration.zero,
          events: [NoteEvent(modelEnd - 380, modelEnd - 80, pitch, 96)],
          basicPitchScoreSettings: const (
            overlapTrimming: BasicPitchOverlapTrimming.moderate,
            assistAttacks: true,
          ),
          noteHeads: (note: note, onset: Float32List(note.length)));
    }

    final pause = find.text('Pause take');
    final segments = [
      (146.832, result(50)),
      (
        164.814,
        const TranscriptionResult([], Duration.zero,
            basicPitchScoreSettings: (
              overlapTrimming: BasicPitchOverlapTrimming.off,
              assistAttacks: false,
            ))
      ),
      (174.614, result(53)),
    ];
    for (final (index, (frequency, output)) in segments.indexed) {
      microphone.play(samples: length, frequency: frequency);
      if (index == segments.length - 1) {
        await tester.ensureVisible(find.byType(ElevatedButton));
        await tapMicrophone(tester);
      } else {
        await tester.ensureVisible(pause);
        await tester.tap(pause);
        await tester.pump();
      }
      backend.requests[index].complete(output);
      await tester.pumpAndSettle();
      if (index < segments.length - 1) {
        await tester.tap(find.text('Resume take'));
        await tester.pumpAndSettle();
      }
    }
    expect(backend.noteHeadRequests, [true, true, true]);
    expect(find.text('Model analyzed 100% of this take.'), findsOneWidget);
    await importReference(tester, ['D', 'E', 'F']);
    await compare(
        tester, '2 matched · 0 different · 1 missed · 0 added · 0 unassessed');
    final pitchIssues = find.text('Pitch issues only');
    await tester.tap(pitchIssues);
    await tester.pumpAndSettle();
    expect(find.text('Missed E3'), findsOneWidget);
    expect(find.text('Reference attack 2 of 3 · Missed E3'), findsOneWidget);
    expect(find.byTooltip('Play from D3'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final staff = find.text('Score');
    await tester.ensureVisible(staff);
    await tester.tap(staff);
    await tester.pumpAndSettle();
    expect(find.textContaining('Basic Pitch · Overlap trimming'), findsNothing);
    final solo = find.widgetWithText(FilterChip, 'Solo model score');
    await tester.ensureVisible(solo);
    await tester.tap(solo);
    await tester.pump();
    await waitForWorker(tester, solo);
    expect(tester.widget<FilterChip>(solo).selected, isTrue);
    expect(find.text('Model analyzed 66% of this take.'), findsOneWidget);
    await compare(
        tester, '2 matched · 0 different · 0 missed · 0 added · 1 unassessed');
    await tester.tap(pitchIssues);
    await tester.pumpAndSettle();
    expect(find.text('No pitch issues found in the assessed notes.'),
        findsOneWidget);
    expect(find.text('Unassessed E3'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    final export = find.byTooltip('Export take');
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final data = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(data.containsKey('basicPitchScoreSettings'), isFalse);
    expect(data['modelCoverage'], [
      {'startSample': 0, 'endSample': 3 * length}
    ]);
    expect(data['scoreModelCoverage'], [
      {'startSample': 0, 'endSample': length},
      {'startSample': 2 * length, 'endSample': 3 * length},
    ]);
    await dispose(tester);
  });

  testWidgets(
      'Basic Pitch trace opt-in lasts one take and exports the final window',
      (tester) async {
    final microphone = _Microphone();
    final backend = _TraceBackend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    final optIn = find.text('Keep Basic Pitch trace for next take');
    final switchTile =
        find.ancestor(of: optIn, matching: find.byType(SwitchListTile));
    expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);
    await tester.ensureVisible(optIn);
    await tester.tap(optIn);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(switchTile).value, isTrue);
    await closeTunerSettings(tester);
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);
    microphone.play(samples: 19844, frequency: 146.832);
    await tapMicrophone(tester);

    expect(backend.traceRequests, [true]);
    backend.requests.single.complete(TranscriptionResult(
      const [],
      Duration.zero,
      activations: (
        note: Float32List(
            BasicPitchGeometry.frames * BasicPitchGeometry.noteBins),
        onset: Float32List(
            BasicPitchGeometry.frames * BasicPitchGeometry.noteBins),
        contour: Float32List(
            BasicPitchGeometry.frames * BasicPitchGeometry.contourBins),
      ),
    ));
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);
    await closeTunerSettings(tester);
    final export = find.byTooltip('Export take');
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    final trace = find.text('Basic Pitch trace (JSONL)');
    await tester.tap(trace);
    await tester.pumpAndSettle();
    expect(picker.savedName, endsWith('-basic-pitch-trace.jsonl'));
    final rows = const LineSplitter()
        .convert(utf8.decode(picker.savedBytes!))
        .map(jsonDecode)
        .toList();
    expect(rows, hasLength(2));
    expect(rows.first['captureSamples'], 19844);
    expect(rows.last['captureStartSample'], 0);
    expect(rows.last['captureEndSample'], 19844);
    expect(rows.last['firstFrame'], 133);
    expect(rows.last['frameCount'], 39);
    expect(
        rows.last['contour'], hasLength(39 * BasicPitchGeometry.contourBins));

    await tester.ensureVisible(find.byType(ElevatedButton));
    await tapMicrophone(tester);
    microphone.play(samples: 19844, frequency: 146.832);
    await tapMicrophone(tester);
    expect(backend.traceRequests, [true, false]);
    backend.requests.last.complete(TranscriptionResult.empty);
    await tester.pumpAndSettle();
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(trace, findsNothing);
    await dispose(tester);
  });

  testWidgets(
      'removing an overlapping detection reveals the surviving pitch reading',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 19844, frequency: 146.832);
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [
        NoteEvent(end - 420, end - 25, 50, 96),
        NoteEvent(end - 420, end - 25, 55, 96),
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Show cents'));
    await tester.pumpAndSettle();
    MultiSystemView score() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView));

    Future<void> openNote() async {
      score().onElementTap!('note-0');
      await tester.pumpAndSettle();
    }

    final contour = find.byType(PracticePitchContour);
    expect(score().score.annotations, isEmpty);
    await openNote();
    expect(contour, findsNothing);
    await tester.tap(find.byTooltip('Remove G3 from score'));
    await tester.pumpAndSettle();
    expect(score().score.annotations.single.text, endsWith('¢'));
    await openNote();
    expect(contour, findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final export = find.byTooltip('Export take');
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    final json = jsonDecode(utf8.decode(picker.savedBytes!));
    final captured = json['events'] as List;
    final edited = json['scoreEvents'] as List;
    expect(captured.singleWhere((note) => note['midi'] == 50)['cents'], isNull);
    expect(edited.singleWhere((note) => note['midi'] == 50)['cents'],
        closeTo(0, 1));
    expect(
        edited.singleWhere((note) => note['midi'] == 55)['excludedFromScore'],
        isTrue);

    final undo = find.text('Undo score edit');
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(score().score.annotations, isEmpty);
    await openNote();
    expect(contour, findsNothing);
    expect(find.byTooltip('Remove G3 from score'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets(
      'correcting score pitch measures the new pitch and keeps the take',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 19844, frequency: 146.832);
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 420, end - 25, 55, 96)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    final staff = find.byType(MultiSystemView);
    Set<int> pitches(Score score) => {
          for (final measure in score.measures)
            for (final note in measure.elements.whereType<NoteElement>())
              for (final pitch in note.pitches) pitch.midiNumber,
        };
    MultiSystemView score() => tester.widget<MultiSystemView>(staff);
    expect(pitches(score().score), {55});
    score().onElementTap!('note-0');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Correct pitch for G3'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(
        of: dialog, matching: find.byType(DropdownButton<int>)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('D3').last);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.text('Done')));
    await tester.pumpAndSettle();
    expect(pitches(score().score), {50});

    final menu = find.byTooltip('Export take');
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    Future<void> export(String format) async {
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(format));
      await tester.pumpAndSettle();
    }

    await export('JSON');
    final json = jsonDecode(utf8.decode(picker.savedBytes!));
    final original = (json['events'] as List).single;
    final corrected = (json['scoreEvents'] as List).single;
    expect(json['scoreSource'], 'corrected');
    expect(original['midi'], 55);
    expect(original['cents'], isNull);
    expect(corrected['midi'], 50);
    expect(corrected['cents'], closeTo(0, 1));
    expect(corrected['startSample'], original['startSample']);
    expect(corrected['endSample'], original['endSample']);
    await export('MusicXML');
    final savedScore =
        decodePracticeReference(('take.musicxml', picker.savedBytes!))
            .staves
            .single;
    expect(pitches(savedScore), {50});
    await export('MIDI');
    final savedMidi =
        decodePracticeReference(('take.mid', picker.savedBytes!)).staves.single;
    expect(pitches(savedMidi), {50});

    await importReference(tester, ['D']);
    await compare(
        tester, '1 matched · 0 different · 0 missed · 0 added · 0 unassessed');
    expect(find.text('Comparing the edited score'), findsOneWidget);
    expect(find.text('Reference attack 1 of 1 · D3'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    score().onElementTap!('note-0');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove D3 from score'));
    await tester.pumpAndSettle();
    await compare(
        tester, '0 matched · 0 different · 0 missed · 0 added · 1 unassessed');
    expect(find.text('Comparing the edited score'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final undo = find.text('Undo score edit');
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(pitches(score().score), {50});
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(pitches(score().score), {55});
    expect(undo, findsNothing);
    await compare(
        tester, '0 matched · 1 different · 0 missed · 0 added · 0 unassessed');
    expect(find.text('Comparing the edited score'), findsNothing);
    await dispose(tester);
  });

  testWidgets('duration correction keeps the onset and remeasures the note',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(
        samples: 12790, frequency: 146.832 * math.pow(2, -18 / 1200));
    microphone.play(
        samples: 21168, frequency: 146.832 * math.pow(2, 23 / 1200));
    await tester.pump();
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [
        NoteEvent(end - 740, end - 100, 50, 96),
        NoteEvent(end - 85, end - 20, 50, 96),
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();
    final staff = find.byType(MultiSystemView);
    Score score() => tester.widget<MultiSystemView>(staff).score;
    NoteDuration firstDuration(Score score) =>
        score.measures.first.elements.whereType<NoteElement>().first.duration;
    final originalLength = firstDuration(score());
    tester.widget<MultiSystemView>(staff).onElementTap!('note-0');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Correct duration for D3'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(
        of: dialog, matching: find.byType(DropdownButton<int>)));
    await tester.pumpAndSettle();
    expect(find.text('Half note'), findsNothing);
    await tester.tap(find.text('Eighth note').last);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.text('Done')));
    await tester.pumpAndSettle();
    expect(firstDuration(score()), NoteDuration.eighth);

    final menu = find.byTooltip('Export take');
    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    Future<void> export(String format) async {
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(format));
      await tester.pumpAndSettle();
    }

    await export('JSON');
    final json = jsonDecode(utf8.decode(picker.savedBytes!));
    final raw = (json['events'] as List).first;
    final corrected = (json['scoreEvents'] as List).first;
    expect(corrected['startSample'], raw['startSample']);
    expect(corrected['endSample'] - corrected['startSample'], 11025);
    expect(corrected['endSample'], lessThan(raw['endSample']));
    expect(raw['cents'], closeTo(23, 1));
    expect(corrected['cents'], closeTo(-18, 1));
    expect(json['scoreEvents'].last['startSample'],
        json['events'].last['startSample']);
    for (final (format, name) in [
      ('MusicXML', 'take.musicxml'),
      ('MIDI', 'take.mid'),
    ]) {
      await export(format);
      final saved = decodePracticeReference((name, picker.savedBytes!));
      expect(firstDuration(saved.staves.single), NoteDuration.eighth);
    }

    final undo = find.text('Undo score edit');
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(firstDuration(score()), originalLength);
    await dispose(tester);
  });

  testWidgets('a finished model take can show and export an assisted score',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 44100, frequency: 146.832);
    await tester.pump();
    final assisted = find.text('Assisted score');
    expect(assisted, findsNothing);
    await tapMicrophone(tester);
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [
        NoteEvent(end - 960, end - 850, 55, 96),
        NoteEvent(end - 520, end - 40, 50, 96, -1, (note: .8, onset: .9)),
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Score'));
    await tester.pumpAndSettle();

    Set<int> pitches(Score score) => {
          for (final measure in score.measures)
            for (final note in measure.elements.whereType<NoteElement>())
              for (final pitch in note.pitches) pitch.midiNumber,
        };
    Score score() =>
        tester.widget<MultiSystemView>(find.byType(MultiSystemView)).score;
    expect(pitches(score()), {55, 50});
    await tester.ensureVisible(assisted);
    await tester.tap(assisted);
    await tester.pumpAndSettle();
    expect(pitches(score()), {50});

    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    Future<void> export(String format) async {
      final menu = find.byTooltip('Export take');
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(format));
      await tester.pumpAndSettle();
    }

    await export('JSON');
    final json = jsonDecode(utf8.decode(picker.savedBytes!));
    expect(json['scoreSource'], 'assisted');
    expect((json['events'] as List).map((event) => event['midi']), [55, 50]);
    final events = json['scoreEvents'] as List;
    expect(events.map((event) => event['midi']), [50, 50]);
    expect(events.first['endSample'], 21168);
    expect(events.last['startSample'], 21168);
    expect(events.map((event) => event['cents']), everyElement(closeTo(0, 1)));

    await export('MusicXML');
    final savedScore =
        decodePracticeReference(('take.musicxml', picker.savedBytes!))
            .staves
            .single;
    expect(pitches(savedScore), {50});

    await importReference(tester, ['D', 'D']);
    await compare(
        tester, '2 matched · 0 different · 0 missed · 0 added · 0 unassessed');
    expect(find.text('Comparing the assisted score'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    FilePicker.platform = picker;
    tester
        .widget<MultiSystemView>(find.byType(MultiSystemView))
        .onElementTap!('note-0');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove D3 from score'));
    await tester.pumpAndSettle();
    final undo = find.text('Undo score edit');
    expect(undo, findsOneWidget);

    await tester.ensureVisible(assisted);
    await tester.tap(assisted);
    await tester.pumpAndSettle();
    expect(pitches(score()), {55, 50});
    expect(undo, findsNothing);
    await export('JSON');
    expect(jsonDecode(utf8.decode(picker.savedBytes!))['scoreEvents'], isNull);
    await compare(
        tester, '1 matched · 1 different · 0 missed · 0 added · 0 unassessed');
    expect(find.text('Comparing the assisted score'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(assisted);
    await tester.tap(assisted);
    await tester.pumpAndSettle();
    expect(undo, findsOneWidget);
    await dispose(tester);
  });

  testWidgets('finishing a short take transcribes it for review',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await tapMicrophone(tester);
    microphone.play(samples: 13230);
    await tester.pump();
    expect(backend.requests, isEmpty);

    await tapMicrophone(tester);
    expect(find.text('Analyzing the end of the take…'), findsOneWidget);
    expect(backend.requests, hasLength(1));
    const end =
        BasicPitchGeometry.windowSamples * 1000 / BasicPitchGeometry.sampleRate;
    backend.requests.single.complete(const TranscriptionResult(
      [],
      Duration(milliseconds: 1),
      events: [NoteEvent(end - 270, end - 20, 55, 96)],
    ));
    await tester.pumpAndSettle();
    expect(find.text('Model analyzed 100% of this take.'), findsOneWidget);
    expect(find.text('G3'), findsOneWidget);
    expect(find.text('Score'), findsOneWidget);
    expect(backend.isRunning, isFalse);

    final picker = _PracticeFilePicker();
    FilePicker.platform = picker;
    await tester.tap(find.byTooltip('Export take'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    expect(picker.savedName, 'crisptuner-take-1.json');
    final saved =
        jsonDecode(utf8.decode(picker.savedBytes!)) as Map<String, dynamic>;
    expect(saved['durationSamples'], 13230);
    expect((saved['events'] as List).single['midi'], 55);
    final saveSummary = find.text('Save to practice history');
    await tester.ensureVisible(saveSummary);
    await tester.tap(saveSummary);
    await tester.pumpAndSettle();
    final history = find.byTooltip('Practice history');
    await tester.ensureVisible(history);
    await tester.tap(history);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Export practice history'));
    await tester.pumpAndSettle();
    expect(picker.savedName, 'crisptuner-practice-history.json');
    final summaries =
        jsonDecode(utf8.decode(picker.savedBytes!))['takes'] as List;
    expect(summaries.single['durationMs'], 300);
    expect(summaries.single['pitches'].single['midi'], 55);
    expect(summaries.single['events'], isNull);
    await dispose(tester);
  });

  testWidgets('failed microphone startup clears any initial pitch reading',
      (tester) async {
    final microphone = _Microphone()..opening = Completer<void>();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    microphone.play();
    await tester.pump();
    expect(find.text('G'), findsWidgets);
    microphone.opening!.completeError(StateError('microphone startup failed'));
    await tester.pumpAndSettle();
    expect(find.text('0.00 Hz'), findsOneWidget);
    expect(find.byTooltip('Start tuning'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('page disposal owns cleanup even while the model is starting',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend()..opening = Completer<void>();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await dispose(tester);
    backend.opening!.complete();
    microphone.play(); // A queued platform callback from the disposed page.
    await tester.pump();
    expect(backend.isRunning, isFalse);
    expect(backend.stops, 1);
    expect(microphone.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
