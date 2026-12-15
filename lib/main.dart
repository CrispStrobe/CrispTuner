import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crisp_notation/crisp_notation.dart'
    show
        Annotation,
        AnnotationPlacement,
        Clef,
        CrispNotationTheme,
        MultiSystemView,
        TimeSignature;
import 'package:crypto/crypto.dart' show sha256;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:collection/collection.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:shared_preferences/shared_preferences.dart';
import 'about_screen.dart';
import 'crispasr_backend.dart';
import 'audio_service.dart';
import 'audio_service_stub.dart' as audio;
import 'capture_session.dart';
import 'advent_scores.dart';
import 'cello_exercises.dart';
import 'cello_fingering.dart';
import 'intonation_history.dart';
import 'l10n/app_localizations.dart';
import 'live_practice_guide.dart';
import 'metronome.dart';
import 'metronome_audio.dart';
import 'metronome_view.dart';
import 'model_store.dart';
import 'monophonic_transcription.dart';
import 'pitch_frame.dart';
import 'practice_alignment.dart';
import 'practice_attack_hints.dart';
import 'practice_export.dart';
import 'practice_history.dart';
import 'practice_history_view.dart';
import 'practice_import.dart';
import 'practice_meter.dart';
import 'practice_model_trace.dart';
import 'practice_solo_model_take.dart';
import 'practice_tail_evidence.dart';
import 'practice_piano_roll.dart';
import 'practice_reference.dart';
import 'practice_pitch_contour.dart';
import 'practice_pitch_measurements.dart';
import 'practice_reference_view.dart';
import 'practice_recording.dart';
import 'practice_replay.dart';
import 'practice_score.dart';
import 'practice_score_edits.dart';
import 'practice_session.dart';
import 'reference_tone.dart';
import 'reference_instrument.dart';
import 'reference_bank.dart';
import 'theme.dart';
import 'transcription.dart';
import 'transcription_backend.dart';
import 'transcription_service.dart';
import 'transcription_session.dart';
import 'tuner_core.dart'
    show
        classifyTuning,
        defaultInTuneCents,
        midiForNoteName,
        noteNameForMidi,
        practicePitchHopSamples;
import 'tuner_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Adds CrispTuner's own MPL licence and the YIN citation to the registry;
  // pub packages register themselves, but the app would otherwise be absent
  // from its own licence page.
  registerAppLicenses();
  final mobile = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);
  final documents = mobile
      ? const EventChannel('com.crispstrobe.crisptuner/score_documents')
          .receiveBroadcastStream()
          .map<(String, Uint8List)>((event) {
          final document = event as Map<Object?, Object?>;
          return (document['name'] as String, document['bytes'] as Uint8List);
        })
      : null;
  runApp(TunerApp(practiceDocuments: documents));
}

/// What the status line is currently reporting.
///
/// Held as an enum rather than a display string so that comparisons stay
/// correct in every locale — the UI previously tested `_status == 'In Tune ✓'`,
/// which silently stops matching the moment the text is translated.
enum TunerStatus {
  idle,
  listening,
  inTune,
  sharp,
  flat,
  playing,
  permissionDenied
}

/// The id stored for "the pure-Dart runtime, no CrispASR model". Not a
/// [CrispAsrModel] value, so it needs a name of its own in preferences.
const String _kDartRuntimeId = 'built-in';

/// Why transcription is not running, when it is not.
///
/// The models are **downloads** — CrispASR fetches the GGUF from HuggingFace
/// into its own cache the first time one is selected — so "not here yet" is
/// an ordinary state and has to be a visible one.
enum _TranscriptionIssue {
  none,

  /// This build has no libcrispasr, or the library has no arm for the model.
  libraryMissing,

  /// The model file is not cached and could not be fetched.
  modelMissing,
}

enum _PracticeView { recent, score, pianoRoll }

enum _PracticeScoreSource { original, assisted, soloModel, trimmedTails }

enum _ScoreNoteEdit { pitch, duration }

typedef _ModelWindow = ({
  int start,
  int end,
  int captureStart,
  int segmentStart,
  int midiShift,
});
typedef _BufferedModelWindow = ({Float64List input, _ModelWindow timing});

class TunerApp extends StatelessWidget {
  /// Audio capture and tone output. Left null in the shipping app, which
  /// creates the platform implementations; supplied by tests and by the
  /// store-screenshot renderer, which feed synthesised audio through the real
  /// detection pipeline instead of a microphone.
  final audio.AudioService? audioService;
  final audio.ToneGeneratorService? toneGenerator;
  final TranscriptionBackend? transcriptionBackend;
  final Stream<(String, Uint8List)>? practiceDocuments;

  const TunerApp({
    super.key,
    this.audioService,
    this.toneGenerator,
    this.transcriptionBackend,
    this.practiceDocuments,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      // The debug banner paints only under an assert, so release builds never
      // showed it — but simulator builds are debug-only and App Store
      // screenshots must not carry it.
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // `supportedLocales` is generated in alphabetical order, so 'de' sits
      // first and Flutter's default resolution would hand an unsupported
      // locale (fr, ja, …) a German UI. English is the template locale.
      localeResolutionCallback: (locale, supported) {
        if (locale != null) {
          for (final candidate in supported) {
            if (candidate.languageCode == locale.languageCode) return candidate;
          }
        }
        return const Locale('en');
      },
      theme: TunerPalette.light.themeData,
      darkTheme: TunerPalette.dark.themeData,
      themeMode: ThemeMode.system,
      home: TunerPage(
        audioService: audioService,
        toneGenerator: toneGenerator,
        transcriptionBackend: transcriptionBackend,
        practiceDocuments: practiceDocuments,
      ),
    );
  }
}

class TunerPage extends StatefulWidget {
  final audio.AudioService? audioService;
  final audio.ToneGeneratorService? toneGenerator;
  final TranscriptionBackend? transcriptionBackend;
  final Stream<(String, Uint8List)>? practiceDocuments;

  const TunerPage({
    super.key,
    this.audioService,
    this.toneGenerator,
    this.transcriptionBackend,
    this.practiceDocuments,
  });

  @override
  State<TunerPage> createState() => _TunerPageState();
}

class _TunerPageState extends State<TunerPage> with WidgetsBindingObserver {
  late final audio.AudioService _audioService;
  late final audio.ToneGeneratorService _toneGenerator;
  ReferenceTone _referenceTone = ReferenceTone.sine;
  ReferenceSoundFont? _referenceSoundFont;
  ReferenceWaveSample? _referenceWave;
  String? _referenceInstrumentName;
  List<String> _referencePresets = const [];
  int _referencePreset = 0;
  int _referenceRoot = 69;
  bool _usingReferenceInstrument = false;
  bool _referenceIsBuiltInBank = false;
  bool _loadingReferenceInstrument = false;

  void _updateReferenceOutput() {
    final Object output = _toneGenerator;
    if (output is! ReferenceToneOutput) return;
    output.referenceTone = _referenceTone;
    output.referenceInstrument = !_usingReferenceInstrument
        ? null
        : _referenceSoundFont?.instrument(_referencePreset) ??
            _referenceWave?.instrument(_referenceRoot);
  }

  Future<void> _importReferenceInstrument() =>
      _loadReferenceInstrument(() async {
        final result = await FilePicker.platform.pickFiles(
          dialogTitle: AppLocalizations.of(context).referenceLoadInstrument,
          type: FileType.custom,
          allowedExtensions: const ['sf2', 'wav'],
          withReadStream: true,
        );
        if (result == null || !mounted || _disposed) return null;
        final file = result.files.single;
        if (file.size > referenceInstrumentByteLimit) {
          throw const FormatException('Reference sound file is too large');
        }
        final bytes = BytesBuilder(copy: false);
        final fileBytes = file.bytes;
        final stream = file.readStream ??
            (fileBytes != null
                ? Stream.value(fileBytes)
                : file.xFile.openRead());
        await for (final chunk in stream) {
          if (chunk.length > referenceInstrumentByteLimit - bytes.length) {
            throw const FormatException('Reference sound file is too large');
          }
          bytes.add(chunk);
        }
        return (file.name, bytes.takeBytes());
      });

  Future<void> _loadBuiltInReferenceBank() async {
    if (_referenceIsBuiltInBank) {
      setState(() {
        _usingReferenceInstrument = true;
        _updateReferenceOutput();
      });
      return;
    }
    await _loadReferenceInstrument(
      () async {
        final data = await rootBundle.load(builtInReferenceBankAsset);
        return (builtInReferenceBankName, Uint8List.sublistView(data));
      },
      builtIn: true,
    );
  }

  Future<void> _loadReferenceInstrument(
    Future<(String, Uint8List)?> Function() getAsset, {
    bool builtIn = false,
  }) async {
    if (_loadingReferenceInstrument) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _loadingReferenceInstrument = true);
    try {
      final result = await getAsset();
      if (result == null || !mounted || _disposed) return;
      final (name, bytes) = result;
      final soundFont = builtIn
          ? await compute(decodeBuiltInReferenceBank, bytes)
          : name.toLowerCase().endsWith('.sf2')
              ? await compute(
                  ReferenceSoundFont.parse, ByteData.sublistView(bytes))
              : null;
      final wave = soundFont == null
          ? await compute(
              ReferenceWaveSample.parse, ByteData.sublistView(bytes))
          : null;
      if (!mounted || _disposed) return;
      setState(() {
        _referenceIsBuiltInBank = builtIn;
        _referenceInstrumentName = name;
        _referenceSoundFont = soundFont;
        _referenceWave = wave;
        _referencePresets = soundFont?.presets ?? const [];
        _referencePreset = 0;
        _referenceRoot = wave?.rootKey ?? 69;
        _usingReferenceInstrument = true;
        _updateReferenceOutput();
      });
    } catch (_) {
      if (mounted && !_disposed) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(builtIn
                ? l10n.referenceLoadBuiltInBankFailed
                : l10n.referenceLoadInstrumentFailed)));
      }
    } finally {
      if (mounted && !_disposed) {
        setState(() => _loadingReferenceInstrument = false);
      }
    }
  }

  late final Metronome _metronome;
  late final CaptureSession _capture;
  late final TranscriptionSession _transcriptionSession;
  bool _disposed = false;
  // The window must match what the rolling buffer feeds it, or the lag
  // search is sized for audio it never sees. Rebuilt whenever the detector
  // setting changes — each engine carries its own scratch buffers and FFT
  // plan, so switching means a new one rather than a flag.
  PitchEngine _pitchEngine = PitchEngine.of(
    DetectorKind.yin,
    sampleRate: audio.captureSampleRate.toDouble(),
    windowSize: pitchWindowSize,
  );
  static const int analysisHopSamples = practicePitchHopSamples;
  final _pitchWindows = SampleWindowScheduler(
      windowSize: pitchWindowSize, hopSize: analysisHopSamples);
  final _pitchFrames = PitchFrameBuffer();
  PracticePitchMeasurements? _shortPitchMeasurements;
  PracticePitchMeasurements? _lowBassPitchMeasurements;

  // --- transcription mode ---------------------------------------------
  //
  // Solo transcription segments the tuner's voiced frames. Model-based
  // transcription supplies note events, and the tuner measures their pitch.
  // Held as the interface, not the implementation. There are two runtimes
  // for the same model: pure Dart ONNX, which ships everywhere, and
  // CrispASR's ggml over FFI, which is 1.8x faster and recalls 8 points more
  // notes but needs a native library nobody's install has by default
  // (bench/REPORT.md §17, lib/crispasr_backend.dart).
  //
  // Which one runs, and which model it runs, is decided in this order —
  // highest first, and the order is the point:
  //
  //   1. the ENVIRONMENT. `CRISPTUNER_TRANSCRIPTION_BACKEND=crispasr`, with
  //      `CRISPTUNER_CRISPASR_MODEL` naming the model, overrides everything
  //      and disables the picker. This is how CI and `bench/` select a
  //      backend, and it must not be silently overridden by whatever is in
  //      a developer's stored preferences.
  //   2. the SETTING the user picked, persisted under
  //      `_prefTranscriptionModel`.
  //   3. otherwise the built-in Basic Pitch model on native platforms and
  //      solo transcription on the web.
  //
  // Reassigned when the user picks a different model, so not final.
  TranscriptionBackend _transcription = TranscriptionService();
  var _basicPitchOverlapTrimming = BasicPitchOverlapTrimming.off;
  bool _assistBasicPitchAttacks = false;

  /// Which CrispASR model is selected, if any.
  CrispAsrModel? _transcriptionModel;
  final _soloTranscription =
      MonophonicTranscription(hopSamples: analysisHopSamples);
  bool _useSoloTranscription = !TranscriptionService.isSupported;
  bool _useHummingTranscription = false;
  String get _transcriptionChoice => _useSoloTranscription
      ? (_useHummingTranscription
          ? MonophonicTranscription.hummingId
          : MonophonicTranscription.id)
      : _transcriptionModel?.id ?? _kDartRuntimeId;

  /// True when the environment chose, in which case the picker is shown but
  /// disabled: a setting that silently does nothing is worse than a setting
  /// that says why it cannot.
  bool _transcriptionFromEnv = false;

  /// Which CrispASR models this build can actually reach. Probed once, at
  /// startup: each probe opens the native library, and the answer cannot
  /// change within a run.
  List<CrispAsrModel> _availableModels = const [];

  /// Where downloaded models live. Created on first use, not here: on a
  /// native platform it asks path_provider for a directory, and nothing
  /// should touch the file system until a model is actually chosen.
  ModelStore? _modelStoreOrNull;
  ModelStore get _modelStore => _modelStoreOrNull ??= createModelStore();

  /// Which models are already on the device, so the picker can say "on this
  /// device" instead of a download size. Filled in after startup.
  final Set<CrispAsrModel> _downloadedModels = {};

  /// The model being downloaded right now, and how far it has got (0–1), or
  /// null for both when nothing is.
  CrispAsrModel? _downloadingModel;

  /// Bumped after every attempt to change method, so the picker is rebuilt
  /// from [_transcriptionChoice]. A dropdown keeps its own selection; without
  /// this, declining a download would leave it showing a model that is not
  /// the one running.
  int _modelPickerGeneration = 0;
  int _modelSelectionGeneration = 0;
  int _downloadReceived = 0;
  bool _downloadCancelled = false;

  /// Why the transcription mode last refused, if it did. Kept as a case
  /// rather than a message so the reason can be said in the user's language.
  _TranscriptionIssue _transcriptionIssue = _TranscriptionIssue.none;
  final Halfband _decimator = Halfband();
  final RollingWindow _transcriptionWindow =
      RollingWindow(BasicPitchGeometry.windowSamples);
  bool get _transcriptionEnabled => _transcriptionSession.enabled;
  bool _showTranscriptionCents = false;
  PracticeScore? _liveScorePreview;
  int _liveScorePreviewSample = 0;
  _PracticeView _practiceView = _PracticeView.recent;
  int _scoreTempo = 120;
  PracticeNotation _scoreNotation = const PracticeNotation();
  final _originalScoreEdits = PracticeScoreEdits();
  final _assistedScoreEdits = PracticeScoreEdits();
  final _soloModelScoreEdits = PracticeScoreEdits();
  final _trimmedTailScoreEdits = PracticeScoreEdits();
  _PracticeScoreSource _scoreSource = _PracticeScoreSource.original;
  PracticeScoreEdits get _scoreEdits => switch (_scoreSource) {
        _PracticeScoreSource.original => _originalScoreEdits,
        _PracticeScoreSource.assisted => _assistedScoreEdits,
        _PracticeScoreSource.soloModel => _soloModelScoreEdits,
        _PracticeScoreSource.trimmedTails => _trimmedTailScoreEdits,
      };
  Set<PracticedNote> get _excludedScoreNotes => _scoreEdits.excluded;
  final _soloHintHistory = IntonationHistory();
  bool _takeSupportsAttackHints = false;
  bool get _showAssistedScore => _scoreSource == _PracticeScoreSource.assisted;
  List<PracticedNote>? _assistedScoreNotes;
  List<PracticedNote>? _soloModelScoreNotes;
  List<SampleInterval> _soloModelCoverage = const [];
  bool get _showSoloModelScore =>
      _scoreSource == _PracticeScoreSource.soloModel;
  bool _keepNextSoloModelScore = false;
  PracticeSoloModelTake? _soloModelTake;
  Future<PracticeSoloModelResult>? _decodingSoloModelScore;
  PracticeTailEvidence? _takeTailEvidence;
  List<PracticedNote>? _trimmedTailScoreNotes;
  Future<List<PracticedNote>>? _trimmingScoreTails;
  int _trimmedTailCount = 0;
  bool get _preparingScore =>
      _decodingSoloModelScore != null || _trimmingScoreTails != null;
  bool _takeHasReference = false;
  TranscriptionResult _transcriptionResult = TranscriptionResult.empty;
  final _intonationHistory = IntonationHistory();
  final _practice = PracticeSession(sampleLimit: audio.captureSampleRate * 600);
  final _practiceHistory = PracticeHistoryStore();
  final _tunerContentKey = GlobalKey();
  DateTime? _practiceStartedAt;
  String? _historyTitle;
  String? _historyComparisonGroup;
  String? _savedHistoryId;
  bool _savingToHistory = false;
  final _practiceReplay = PracticeReplay();
  Completer<void>? _referencePreview;
  int _scoreReplayGeneration = 0;
  late PitchTable _practicePitchTable;
  int _takeOffset = 0;
  bool _practiceUsesModel = false;
  BasicPitchScoreSettings? _takeBasicPitchScoreSettings;
  bool _isReplaying = false;
  PracticeRecording? _takeRecording;
  bool _keepNextTakeAudio = false;
  bool _keepNextTakeModelTrace = false;
  PracticeModelTrace? _takeModelTrace;
  bool _isPlayingRecording = false;
  int _recordingPlaybackGeneration = 0;
  audio.PracticeAudioOutput? get _practiceAudioOutput {
    final Object service = _toneGenerator;
    return service is audio.PracticeAudioOutput && service.supportsPracticeAudio
        ? service
        : null;
  }

  bool _isExportingTake = false;
  bool _isImportingReference = false;
  PracticeReference? _practiceReference;
  PracticeReference? _pendingReference;
  StreamSubscription<(String, Uint8List)>? _practiceDocuments;
  ModalRoute<void>? _referenceRoute;
  int _handoffGeneration = 0;
  String? _takeExerciseId;
  int _takeExerciseTranspose = 0;
  ({PracticeReference reference, PracticePassage selection})? _takePassage;
  int _referenceTranspose = 0;
  Instrument? _lastExerciseInstrument;
  Instrument _practiceFingeringInstrument = Instrument.cello;
  bool _takeUsesBassPitchFallback = false;
  LivePracticeGuide? _livePractice;
  int _referenceStaffIndex = 0;
  int _transcriptionStartSample = 0;
  int _decimatedSinceInference = 0;
  int _transcriptionUnchanged = 0;
  ({_ModelWindow timing, bool preview})? _submittedWindow;
  final _modelBacklog = <_BufferedModelWindow>[];
  static const _modelBacklogLimit = 2;
  static const _modelRecoveryStride =
      BasicPitchGeometry.windowSamples - BasicPitchGeometry.sampleRate ~/ 4;
  int _lastArchivedModelEnd = 0;
  Future<void>? _finishingTranscription;
  static const _pacing = TranscriptionPacing();
  final _engine = TunerEngine();

  /// Bumped on every setState. The settings sheet is built by its modal
  /// route, not by this State, so this (with the engine's own notifications)
  /// is how it rebuilds along with the page.
  final _settingsRevision = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _settingsRevision.value++;
  }

  TunerStatus _status = TunerStatus.idle;
  bool get _isListening => _capture.isListening;
  bool get _captureRequested => _capture.requested;
  static const _inTuneRanges = [2, defaultInTuneCents, 10];
  int _inTuneCents = defaultInTuneCents;
  bool _wasListeningBeforePause = false;
  Timer? _silenceTimer;

  bool _isGeneratingTone = false;
  String? _currentlyPlayingNote;

  // Input device selection
  List<AudioInputDevice> _inputDevices = [];
  String? _selectedDeviceId;

  // Throttle FFT display updates to ~20 fps
  DateTime _lastFftUpdate = DateTime.now();
  static const _fftFrameInterval = Duration(milliseconds: 50);

  static const _prefA4 = 'a4_frequency';
  static const _prefInstrumentName = 'instrument_name';
  static const _prefTuning = 'tuning_id';
  static const _prefCustomStrings = 'custom_strings';
  static const _prefTemperament = 'temperament';
  static const _prefTemperamentRoot = 'temperament_root';
  static const _prefDetector = 'detector';
  static const _prefReferenceTone = 'referenceTone';
  static const _prefRefinement = 'pitch_refinement';
  static const _prefInTuneCents = 'in_tune_cents';
  static const _prefShowTranscriptionCents = 'transcription_show_cents';
  static const _prefTranscriptionModel = 'transcription_model';
  static const _prefTrimBasicPitchOverlaps = 'basic_pitch_trim_score_overlaps';
  static const _prefBasicPitchOverlapTrimming = 'basic_pitch_overlap_trimming';
  static const _prefAssistBasicPitchAttacks =
      'basic_pitch_assist_score_attacks';

  /// Pre-2.2 builds stored the instrument as an index into the enum, under a
  /// key that now holds a string. Two things follow, and skipping either one
  /// breaks the app for everyone upgrading rather than installing fresh:
  /// the old value has to be read with [SharedPreferences.getInt] (asking for
  /// a String throws on a stored int), and the index has to be resolved
  /// against the enum *as it was then*, not as it is now.
  static const _prefLegacyInstrumentIndex = 'instrument';
  static const List<Instrument> _legacyInstrumentOrder = [
    Instrument.guitar,
    Instrument.cello,
    Instrument.bass,
    Instrument.violin,
    Instrument.ukulele,
    Instrument.mandolin,
  ];

  @override
  void initState() {
    super.initState();
    _audioService = widget.audioService ?? AudioService.create();
    _toneGenerator = widget.toneGenerator ?? ToneGeneratorService.create();
    final Object output = _toneGenerator;
    _metronome = Metronome(
      output: output is MetronomeOutput ? output : null,
      claimAudio: () {
        _stopPracticeReplay();
        if (_isGeneratingTone) _stopToneGenerator();
      },
    );
    WidgetsBinding.instance.addObserver(this);
    _audioService.init().then((_) {
      if (!_disposed) _refreshInputDevices();
    });
    _toneGenerator.init();
    // Step 1 of the precedence above. Done before preferences are read, so
    // that `_applyTranscriptionModelPreference` can decline rather than
    // undo.
    final injected = widget.transcriptionBackend;
    final fromEnv = injected == null ? CrispAsrBackend.fromEnvironment() : null;
    if (injected != null) {
      _transcription = injected;
      _useSoloTranscription = false;
      _transcriptionFromEnv = true;
    } else if (fromEnv != null) {
      _transcription = fromEnv;
      _transcriptionModel = fromEnv.model;
      _useSoloTranscription = false;
      _transcriptionFromEnv = true;
    }
    _availableModels = injected != null
        ? const []
        : [
            for (final model in CrispAsrModel.values)
              if (CrispAsrBackend(model: model).isAvailable) model,
          ];
    _transcriptionSession = TranscriptionSession(
      backend: _transcription,
      onResult: _onTranscriptionResult,
      onError: _onTranscriptionError,
      wantsBasicPitchTrace: () => _takeModelTrace?.atLimit == false,
      wantsBasicPitchNoteHeads: () => _soloModelTake != null,
      onChanged: () {
        if (mounted && !_disposed) setState(() {});
      },
    );
    _capture = CaptureSession(
      service: _audioService,
      onData: _processAudioData,
      onChanged: _onCaptureChanged,
    );
    _loadPreferences();
    _refreshDownloadedModels();
    _practiceDocuments = widget.practiceDocuments?.listen(
      (document) => unawaited(_receivePracticeDocument(document)),
      onError: (Object _) => _showPracticeImportFailure(),
    );
  }

  Future<void> _refreshDownloadedModels() async {
    if (_availableModels.isEmpty) return;
    final here = <CrispAsrModel>{};
    for (final model in _availableModels) {
      try {
        if (await _modelStore.location(model) != null) here.add(model);
      } catch (_) {
        // No storage to ask (a widget test, a locked-down browser): the
        // picker shows sizes, which is the conservative answer.
      }
    }
    if (!mounted) return;
    setState(() => _downloadedModels
      ..clear()
      ..addAll(here));
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    final a4 = prefs.getDouble(_prefA4);
    if (a4 != null) _engine.a4Frequency = a4;
    final inTuneCents = prefs.getInt(_prefInTuneCents);
    if (inTuneCents != null && _inTuneRanges.contains(inTuneCents)) {
      _setInTuneCents(inTuneCents);
    }
    final overlapTrimming = prefs.getString(_prefBasicPitchOverlapTrimming);
    setState(() {
      final tone = ReferenceTone.values.firstWhereOrNull(
          (value) => value.name == prefs.getString(_prefReferenceTone));
      if (tone != null) {
        _referenceTone = tone;
        _updateReferenceOutput();
      }
      _showTranscriptionCents =
          prefs.getBool(_prefShowTranscriptionCents) ?? false;
      _applyBasicPitchOverlapPreference(
        BasicPitchOverlapTrimming.values
                .firstWhereOrNull((mode) => mode.name == overlapTrimming) ??
            ((prefs.getBool(_prefTrimBasicPitchOverlaps) ?? false)
                ? BasicPitchOverlapTrimming.strong
                : BasicPitchOverlapTrimming.off),
      );
      _applyBasicPitchAttackPreference(
          prefs.getBool(_prefAssistBasicPitchAttacks) ?? false);
    });

    // Instruments and tunings are persisted by name, not by index: an index
    // silently means a different instrument the moment the enum gains a
    // member, which it just did.
    final instrumentName = prefs.getString(_prefInstrumentName);
    final instrument =
        Instrument.values.firstWhereOrNull((v) => v.name == instrumentName) ??
            _migrateLegacyInstrument(prefs);
    if (instrument != null) _engine.selectedInstrument = instrument;

    final customStrings = prefs.getStringList(_prefCustomStrings);
    if (customStrings != null && customStrings.isNotEmpty) {
      _engine.customStrings = customStrings;
    }

    final tuningId = prefs.getString(_prefTuning);
    if (tuningId != null) {
      final valid = tuningId == customTuningId ||
          tuningsFor(_engine.selectedInstrument).any((t) => t.id == tuningId);
      if (valid) _engine.tuningId = tuningId;
    }

    final temperamentName = prefs.getString(_prefTemperament);
    final temperament = Temperament.values
        .firstWhereOrNull((value) => value.name == temperamentName);
    if (temperament != null) _engine.temperament = temperament;

    final detectorName = prefs.getString(_prefDetector);
    final detector =
        DetectorKind.values.firstWhereOrNull((d) => d.name == detectorName);
    if (detector != null) _selectDetector(detector);

    // Absent means "never chosen", which is the default — on. Only an
    // explicit false turns it off, so an upgrading install gets the
    // refinement the same way a fresh one does.
    final refinement = prefs.getBool(_prefRefinement);
    if (refinement != null) _engine.pitchRefinement = refinement;

    final modelName = prefs.getString(_prefTranscriptionModel);
    if (modelName != null) _applyTranscriptionModelPreference(modelName);

    final root = prefs.getInt(_prefTemperamentRoot);
    if (root != null) _engine.temperamentRoot = root;
  }

  /// Read the pre-2.2 integer instrument preference, if one is there.
  static Instrument? _migrateLegacyInstrument(SharedPreferences prefs) {
    int? index;
    try {
      index = prefs.getInt(_prefLegacyInstrumentIndex);
    } catch (_) {
      // Already migrated on a previous launch, or written by a build that
      // used a different type. Either way there is nothing to recover.
      return null;
    }
    if (index == null || index < 0 || index >= _legacyInstrumentOrder.length) {
      return null;
    }
    return _legacyInstrumentOrder[index];
  }

  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefA4, _engine.a4Frequency);
    await prefs.setString(_prefInstrumentName, _engine.selectedInstrument.name);
    // Drop the pre-2.2 integer key once the new one is written, so the
    // migration path is walked at most once per install.
    await prefs.remove(_prefLegacyInstrumentIndex);
    await prefs.setString(_prefTuning, _engine.tuningId);
    await prefs.setStringList(_prefCustomStrings, _engine.customStrings);
    await prefs.setString(_prefTemperament, _engine.temperament.name);
    await prefs.setInt(_prefTemperamentRoot, _engine.temperamentRoot);
    await prefs.setString(_prefDetector, _engine.detectorKind.name);
    await prefs.setString(_prefReferenceTone, _referenceTone.name);
    await prefs.setBool(_prefRefinement, _engine.pitchRefinement);
    // Not written while the environment is in charge: the variable overrides
    // the setting for this run, and writing it back would silently make that
    // override the user's stored choice for every run after it.
    if (!_transcriptionFromEnv) {
      await prefs.setString(_prefTranscriptionModel, _transcriptionChoice);
    }
  }

  void _applyBasicPitchOverlapPreference(BasicPitchOverlapTrimming value) {
    _basicPitchOverlapTrimming = value;
    final backend = _transcription;
    if (backend is TranscriptionService) backend.overlapTrimming = value;
  }

  String _basicPitchOverlapLabel(
          AppLocalizations l10n, BasicPitchOverlapTrimming mode) =>
      switch (mode) {
        BasicPitchOverlapTrimming.off => l10n.transcriptionTrimOff,
        BasicPitchOverlapTrimming.moderate => l10n.transcriptionTrimModerate,
        BasicPitchOverlapTrimming.strong => l10n.transcriptionTrimStrong,
      };

  Future<void> _setBasicPitchOverlapPreference(
      BasicPitchOverlapTrimming? value) async {
    if (value == null) return;
    setState(() => _applyBasicPitchOverlapPreference(value));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _prefBasicPitchOverlapTrimming, _basicPitchOverlapTrimming.name);
  }

  void _applyBasicPitchAttackPreference(bool value) {
    _assistBasicPitchAttacks = value;
    final backend = _transcription;
    if (backend is TranscriptionService) backend.assistScoreAttacks = value;
  }

  Future<void> _setBasicPitchAttackPreference(bool value) async {
    setState(() => _applyBasicPitchAttackPreference(value));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAssistBasicPitchAttacks, _assistBasicPitchAttacks);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_practiceDocuments?.cancel());
    _downloadCancelled = true;
    // Both controllers invalidate callbacks synchronously, then release
    // resources after any platform/backend startup still in flight.
    unawaited(_capture.dispose());
    unawaited(_transcriptionSession.dispose());
    _stopReferencePreview();
    _practiceReplay.stop();
    _takeRecording = null;
    _metronome.dispose();
    _toneGenerator.dispose();
    _engine.dispose();
    _settingsRevision.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _silenceTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _metronome.stop();
    }
    if (state == AppLifecycleState.paused) {
      _wasListeningBeforePause = _captureRequested;
      _stopCapture(pauseTake: true);
      _stopPracticeReplay();
      _stopToneGenerator();
    } else if (state == AppLifecycleState.resumed && _wasListeningBeforePause) {
      _wasListeningBeforePause = false;
      _startCapture();
    }
  }

  Future<void> _toggleListening({PracticeNoteRange? referenceRange}) async {
    _stopPracticeReplay();
    if (_isGeneratingTone) _stopToneGenerator();
    if (_captureRequested) {
      await _stopCapture();
    } else {
      await _startCapture(referenceRange: referenceRange);
    }
  }

  Future<void> _refreshInputDevices() async {
    if (_disposed) return;
    final devices = await _audioService.listInputDevices();
    if (mounted && !_disposed) {
      setState(() {
        _inputDevices = devices;
        // Keep selection if device still exists, otherwise reset
        if (_selectedDeviceId != null &&
            !devices.any((d) => d.id == _selectedDeviceId)) {
          _selectedDeviceId = null;
        }
      });
    }
  }

  Future<void> _startCapture({PracticeNoteRange? referenceRange}) {
    if (_disposed || _captureRequested) return Future<void>.value();
    _pitchWindows.clear();
    _pitchFrames.clear();
    _takeOffset = 0;
    if (_transcriptionEnabled) {
      if (_practice.isPaused) {
        _takeOffset = _practice.samples;
        _practice.resume();
      } else {
        _startPracticeTake(referenceRange: referenceRange);
      }
    }
    _pitchEngine = PitchEngine.of(_engine.detectorKind,
        sampleRate: audio.captureSampleRate.toDouble(),
        windowSize: pitchWindowSize);
    _engine.reset();
    _resetTranscriptionInput();
    return _capture.start(deviceId: _selectedDeviceId);
  }

  void _startPracticeTake({PracticeNoteRange? referenceRange}) {
    _stopPracticeReplay();
    _practice.start();
    _clearScoreReview();
    if (!_useSoloTranscription && _transcription is BasicPitchTraceBackend) {
      _takeTailEvidence = PracticeTailEvidence(_practice.sampleLimit);
    }
    _takeRecording = _keepNextTakeAudio
        ? PracticeRecording(
            sampleLimit: audio.captureSampleRate * PracticeRecording.maxSeconds)
        : null;
    _keepNextTakeAudio = false;
    _takeModelTrace = _keepNextTakeModelTrace &&
            !_useSoloTranscription &&
            _transcription is BasicPitchTraceBackend
        ? PracticeModelTrace()
        : null;
    _keepNextTakeModelTrace = false;
    if (_keepNextSoloModelScore &&
        !_useSoloTranscription &&
        _transcription is BasicPitchTraceBackend) {
      _soloModelTake = PracticeSoloModelTake(
          sampleLimit: _practice.sampleLimit,
          sampleRate: audio.captureSampleRate);
    }
    _keepNextSoloModelScore = false;
    _practiceStartedAt = DateTime.now();
    _takeExerciseId = _practiceReference?.exercise?.id;
    _takeExerciseTranspose = _referenceTranspose;
    final reference = _practiceReference;
    final written = reference == null
        ? null
        : transposePracticeScore(
            reference.staves[_referenceStaffIndex], _referenceTranspose);
    _scoreNotation = written == null
        ? const PracticeNotation()
        : PracticeNotation.fromReference(written);
    _takeHasReference = written != null;
    final cues = <ReferenceCue>[];
    final melody =
        written == null ? null : referenceMelody(written, cues: cues);
    final start = melody == null
        ? 0
        : (referenceRange?.startIndex ?? 0).clamp(0, melody.length - 1);
    final end = melody == null
        ? null
        : referenceRange?.endIndex?.clamp(start, melody.length - 1);
    final endExclusive = end == null ? null : end + 1;
    final wholeMelody = start == 0 && end == null;
    _takePassage = wholeMelody || reference == null
        ? null
        : (
            reference: reference,
            selection: (
              staff: _referenceStaffIndex,
              transpose: _referenceTranspose,
              range: (startIndex: start, endIndex: end)
            )
          );
    _livePractice = melody == null
        ? null
        : LivePracticeGuide(
            wholeMelody ? melody : melody.sublist(start, endExclusive),
            cues: wholeMelody ? cues : cues.sublist(start, endExclusive));
    _practicePitchTable = _engine.pitchTable;
    _practiceFingeringInstrument =
        reference?.fingeringInstrument ?? Instrument.cello;
    final practiceInstrument =
        reference?.fingeringInstrument ?? _engine.selectedInstrument;
    _takeUsesBassPitchFallback = practiceInstrument == Instrument.doubleBass;
    _historyTitle = reference?.title;
    var group = reference == null ? 'free' : reference.exercise?.id;
    if (group == null && melody != null) {
      final signature = jsonEncode([
        for (final note in melody) [note.midi, note.start, note.end],
      ]);
      group = 'score/${sha256.convert(utf8.encode(signature))}';
    }
    _historyComparisonGroup = group == null
        ? null
        : jsonEncode([
            group,
            reference == null ? 0 : _referenceTranspose,
            practiceInstrument.name,
            _transcriptionChoice,
            _practicePitchTable.a4Frequency,
            _practicePitchTable.temperament.temperament.name,
            _practicePitchTable.temperament.root,
            if (start > 0) 'start/$start',
            if (end != null) 'end/$end',
            if (!_useSoloTranscription &&
                _transcription is TranscriptionService &&
                _basicPitchOverlapTrimming != BasicPitchOverlapTrimming.off)
              _basicPitchOverlapTrimming == BasicPitchOverlapTrimming.strong
                  ? _prefTrimBasicPitchOverlaps
                  : '$_prefBasicPitchOverlapTrimming/${_basicPitchOverlapTrimming.name}',
            if (!_useSoloTranscription &&
                _transcription is TranscriptionService &&
                _assistBasicPitchAttacks)
              _prefAssistBasicPitchAttacks,
          ]);
    _practiceUsesModel = !_useSoloTranscription;
    _takeSupportsAttackHints = !_useSoloTranscription &&
        _transcriptionModel == null &&
        _engine.detectorKind == DetectorKind.yin;
    _takeOffset = -_pitchWindows.samplesReceived;
    _intonationHistory.clear();
  }

  void _onCaptureChanged() {
    if (_disposed || !mounted) return;
    // This also invalidates inference before asynchronous microphone stop
    // has finished. The selected mode remains enabled across capture stops.
    _syncModelCapture();
    if (!_captureRequested) {
      if (_practice.isRecording) {
        _finishSoloTranscription();
        _intonationHistory.finalizeCenters();
        _practice.finish();
      }
      _silenceTimer?.cancel();
      _pitchWindows.clear();
      _engine.reset();
      _resetTranscriptionInput();
      if (_capture.status == CaptureStatus.failed) {
        _pitchFrames.clear();
      }
    }
    setState(() {
      _status = switch (_capture.status) {
        CaptureStatus.idle => TunerStatus.idle,
        CaptureStatus.starting ||
        CaptureStatus.listening =>
          TunerStatus.listening,
        CaptureStatus.permissionDenied ||
        CaptureStatus.failed =>
          TunerStatus.permissionDenied,
      };
    });
    if (_isListening) {
      _resetSilenceTimer();
      // Labels become available once microphone permission is granted.
      unawaited(_refreshInputDevices());
    }
  }

  void _syncModelCapture() {
    unawaited(_transcriptionSession
        .setCaptureActive(_captureRequested && !_useSoloTranscription));
  }

  /// Switch detector, rebuilding the engine that carries the scratch
  /// buffers. Cheap, and never on the audio path: this runs from settings.
  void _selectDetector(DetectorKind kind) {
    if (_engine.detectorKind == kind) return;
    if (_takeSupportsAttackHints &&
        (_practice.isRecording || _practice.isPaused)) {
      _takeSupportsAttackHints = false;
      _soloHintHistory.clear();
      _soloTranscription.clear();
    }
    _engine.detectorKind = kind;
    _pitchEngine = PitchEngine.of(
      kind,
      sampleRate: audio.captureSampleRate.toDouble(),
      windowSize: pitchWindowSize,
    );
  }

  /// Apply the stored model preference — step 2 of the precedence at the
  /// top of this class. Declines when the environment has already chosen.
  ///
  /// Only a model that is already on the device is restored. A launch never
  /// starts a download: if the file has gone — deleted, or the stored
  /// setting came from another device through a backup — the built-in model
  /// runs, and choosing the model again asks first, as it did the first time.
  Future<void> _applyTranscriptionModelPreference(String stored) async {
    if (_transcriptionFromEnv) return;
    if (stored == MonophonicTranscription.id ||
        stored == MonophonicTranscription.hummingId) {
      await _selectTranscriptionModel(null,
          solo: true,
          humming: stored == MonophonicTranscription.hummingId,
          persist: false);
      return;
    }
    final model = CrispAsrModel.values.firstWhereOrNull((m) => m.id == stored);
    if (model == null || !_availableModels.contains(model)) return;
    final String? location;
    try {
      location = await _modelStore.location(model);
    } catch (_) {
      return;
    }
    if (location == null || !mounted) return;
    await _selectTranscriptionModel(model, persist: false);
  }

  /// Switch transcription model, or back to the pure-Dart runtime for null.
  ///
  /// Never on the audio path: this runs from settings. The mode is stopped
  /// first — a backend holds an isolate and a native session, and two of
  /// them at once would be two models transcribing the same microphone.
  Future<void> _selectTranscriptionModel(CrispAsrModel? model,
      {bool solo = false, bool humming = false, bool persist = true}) async {
    try {
      await _switchTranscriptionModel(model,
          solo: solo, humming: humming, persist: persist);
    } finally {
      if (mounted) setState(() => _modelPickerGeneration++);
    }
  }

  Future<void> _switchTranscriptionModel(CrispAsrModel? model,
      {required bool solo,
      required bool humming,
      required bool persist}) async {
    if (_transcriptionFromEnv ||
        (model == _transcriptionModel &&
            solo == _useSoloTranscription &&
            humming == _useHummingTranscription)) {
      return;
    }
    if (model != null && !_availableModels.contains(model)) {
      // Say so rather than switching to something that cannot start.
      if (mounted) {
        setState(
            () => _transcriptionIssue = _TranscriptionIssue.libraryMissing);
      }
      return;
    }
    if (_downloadingModel != null) return; // one download at a time
    final selection = ++_modelSelectionGeneration;
    String? location;
    if (model != null) {
      location = await _ensureModelDownloaded(model, ask: persist);
      if (location == null ||
          !mounted ||
          _disposed ||
          selection != _modelSelectionGeneration) {
        return;
      }
    }
    final next = model == null
        ? TranscriptionService(
            overlapTrimming: _basicPitchOverlapTrimming,
            assistScoreAttacks: _assistBasicPitchAttacks,
          )
        : CrispAsrBackend(
            model: model, modelPath: location, allowDownload: false);
    if (!mounted || _disposed) return;
    _finishSoloTranscription();
    if (_practice.isPaused) _practice.finish();
    _resetTranscriptionInput();
    // Replacement invalidates old results immediately and serializes
    // teardown/startup while retaining the user's enabled preference.
    if (solo) {
      unawaited(_transcriptionSession.setCaptureActive(false));
    }
    final replacement = _transcriptionSession.replaceBackend(next);
    setState(() {
      _useSoloTranscription = solo;
      _useHummingTranscription = humming;
      if (_practice.isRecording) {
        _historyComparisonGroup = null;
        _soloModelTake = null;
        _takeTailEvidence = null;
        _takeSupportsAttackHints = false;
        _soloHintHistory.clear();
        if (!solo) {
          _practiceUsesModel = true;
        }
      }
      _transcription = next;
      _transcriptionModel = model;
      _transcriptionIssue = _TranscriptionIssue.none;
    });
    _syncModelCapture();
    if (persist) await _savePreferences();
    await replacement;
  }

  /// The model's location on this device, downloading it first — after
  /// asking, when [ask] — if it is not here yet. Null when the user declined
  /// or cancelled, or the download failed; the last of those is said next
  /// to the picker.
  Future<String?> _ensureModelDownloaded(CrispAsrModel model,
      {required bool ask}) async {
    try {
      final here = await _modelStore.location(model);
      if (here != null) return here;
    } catch (_) {
      // Fall through to the download, which reports what is wrong.
    }
    if (ask && !await _confirmDownload(model)) return null;
    if (!mounted) return null;
    setState(() {
      _downloadingModel = model;
      _downloadReceived = 0;
      _downloadCancelled = false;
      _transcriptionIssue = _TranscriptionIssue.none;
    });
    var lastPaint = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      final location = await _modelStore.download(
        model,
        cancelled: () => _downloadCancelled,
        onProgress: (received, total) {
          _downloadReceived = received;
          // Repaint a few times a second, not once per network chunk.
          final now = DateTime.now();
          if (mounted && now.difference(lastPaint).inMilliseconds > 150) {
            lastPaint = now;
            setState(() {});
          }
        },
      );
      if (mounted) setState(() => _downloadedModels.add(model));
      return location;
    } on ModelDownloadException catch (e) {
      if (mounted && !e.wasCancelled) {
        setState(() => _transcriptionIssue = _TranscriptionIssue.modelMissing);
      }
      return null;
    } finally {
      if (mounted) setState(() => _downloadingModel = null);
    }
  }

  Future<bool> _confirmDownload(CrispAsrModel model) async {
    final l10n = AppLocalizations.of(context);
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.transcriptionModelDownloadTitle(model.displayName)),
        content: Text(
            l10n.transcriptionModelDownloadBody(_mebibytes(model.file.bytes))),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.transcriptionModelDownloadCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.transcriptionModelDownloadConfirm),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  /// Delete the selected model's file and fall back to the built-in model.
  Future<void> _removeSelectedModel() async {
    final model = _transcriptionModel;
    if (model == null || _transcriptionFromEnv) return;
    await _selectTranscriptionModel(null,
        solo: !TranscriptionService.isSupported);
    try {
      await _modelStore.remove(model);
    } catch (_) {
      // Already gone is the same as removed.
    }
    if (mounted) setState(() => _downloadedModels.remove(model));
  }

  Widget _buildDownloadProgress(AppLocalizations l10n, TunerPalette palette) {
    final model = _downloadingModel!;
    final total = model.file.bytes;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.transcriptionModelDownloading(model.displayName,
                      _mebibytes(_downloadReceived), _mebibytes(total)),
                  style: TextStyle(fontSize: 11, color: palette.textSecondary),
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: total == 0 ? null : _downloadReceived / total,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _downloadCancelled = true),
            child: Text(l10n.transcriptionModelDownloadCancel,
                style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  static String _mebibytes(int bytes) =>
      (bytes / (1024 * 1024)).toStringAsFixed(1);

  /// Decimate to the model's 22.05 kHz and run a window when one is due.
  void _feedTranscription(Float64List samples) {
    final decimated = _decimator.process(samples);
    if (decimated.isEmpty) return;
    final end = _modelInputEnd;
    _bufferModelAudio(decimated, end);
    _decimatedSinceInference += decimated.length;
    if (_modelBacklog.isNotEmpty && _transcriptionResult.notes.isNotEmpty) {
      _transcriptionUnchanged = 0;
      setState(() => _transcriptionResult = TranscriptionResult.empty);
    }
    if (_submittedWindow != null) return;
    if (_modelBacklog.isNotEmpty) {
      _submitModelBacklog();
      return;
    }
    final hop = _pacing.hopFor(_transcriptionUnchanged);
    if (_decimatedSinceInference < hop) return;
    _decimatedSinceInference = 0;
    final input = _transcriptionWindow.lastN(_transcriptionWindow.available);
    if (_pacing.isSilent(input)) {
      _transcriptionUnchanged = 0;
      if (_transcriptionResult.notes.isNotEmpty) {
        setState(() => _transcriptionResult = TranscriptionResult.empty);
      }
      return;
    }
    _submitModelWindow((
      input: BasicPitchGeometry.padInput(input),
      timing: _modelWindow(input.length, end)
    ), preview: true);
  }

  void _bufferModelAudio(Float64List samples, int end) {
    var offset = 0;
    final first = end - samples.length * 2;
    if (_submittedWindow != null || _modelBacklog.isNotEmpty) {
      var frontier = _modelBacklog.isEmpty
          ? _submittedWindow?.timing.end ?? _lastArchivedModelEnd
          : _modelBacklog.last.timing.end;
      while (_modelBacklog.length < _modelBacklogLimit) {
        // Snapshot before the next callback can evict unprocessed audio.
        // Split large callbacks at the same sample boundary as small ones.
        final checkpoint = math.max(first, frontier + _modelRecoveryStride * 2);
        if (checkpoint > end) break;
        final next = (checkpoint - first) ~/ 2;
        _transcriptionWindow.addRange(samples, offset, next);
        offset = next;
        final size = _transcriptionWindow.available;
        _modelBacklog.add((
          input: BasicPitchGeometry.padInput(_transcriptionWindow.lastN(size)),
          timing: _modelWindow(size, checkpoint),
        ));
        frontier = checkpoint;
      }
    }
    _transcriptionWindow.addRange(samples, offset, samples.length);
  }

  void _submitModelBacklog() {
    if (_modelBacklog.isEmpty) return;
    final oldest = _modelBacklog.removeAt(0);
    if (!_submitModelWindow(oldest, preview: false) &&
        _transcriptionSession.isReady) {
      _modelBacklog.insert(0, oldest);
    }
  }

  bool _submitModelWindow(_BufferedModelWindow window,
      {required bool preview}) {
    final submitted = (timing: window.timing, preview: preview);
    _submittedWindow = submitted;
    if (_transcriptionSession.transcribe(window.input)) return true;
    if (_submittedWindow == submitted) _submittedWindow = null;
    return false;
  }

  // The decimator only emits after a complete pair of capture samples.
  int get _modelInputEnd =>
      _practice.samples -
      (_practice.samples - _transcriptionStartSample).remainder(2);

  _ModelWindow _modelWindow(int inputLength, int end) {
    return (
      start: end - BasicPitchGeometry.windowSamples * 2,
      end: end,
      captureStart: end - inputLength * 2,
      segmentStart: _transcriptionStartSample,
      midiShift:
          (TunerEngine.computeCents(_practicePitchTable.a4Frequency, 440) / 100)
              .round(),
    );
  }

  void _archiveModelResult(TranscriptionResult result, _ModelWindow window) {
    _takeTailEvidence?.addWindow(result.events,
        windowStart: window.start,
        captureStart: window.captureStart,
        captureEnd: window.end,
        midiShift: window.midiShift);
    final settings = result.basicPitchScoreSettings;
    // A window can contribute coverage even when it recognizes no notes.
    if (_intonationHistory.modelCoveredSamples == 0) {
      _takeBasicPitchScoreSettings = settings;
    } else if (_takeBasicPitchScoreSettings != settings) {
      _takeBasicPitchScoreSettings = null;
    }
    if (result.noteHeads case final heads?) {
      _soloModelTake?.addWindow(
        heads,
        windowStart: window.start,
        captureStart: window.captureStart,
        captureEnd: window.end,
        segmentStart: window.segmentStart,
        midiShift: window.midiShift,
      );
    }
    if (result.activations case final activations?) {
      _takeModelTrace?.add(
        activations,
        windowStart: window.start,
        captureStart: window.captureStart,
        captureEnd: window.end,
        midiShift: window.midiShift,
      );
    }
    _intonationHistory.addWindow(
      result.events,
      start: window.start,
      end: window.end,
      midiShift: window.midiShift,
      captureStart: window.captureStart,
      model: true,
    );
  }

  void _onTranscriptionResult(TranscriptionResult result) {
    if (_disposed || !mounted) return;
    final submitted = _submittedWindow;
    _submittedWindow = null;
    if (submitted == null) return;
    final window = submitted.timing;
    _archiveModelResult(result, window);
    _lastArchivedModelEnd = window.end;
    if (!submitted.preview || _modelBacklog.isNotEmpty) {
      setState(() {});
      _submitModelBacklog();
      return;
    }
    final notes = [
      for (final note in result.notes)
        TranscribedNote(note.midi - window.midiShift, note.strength, note.onset,
            program: note.program),
    ];
    _transcriptionUnchanged =
        TranscriptionPacing.sameNotes(notes, _transcriptionResult.notes)
            ? _transcriptionUnchanged + 1
            : 0;
    setState(() =>
        _transcriptionResult = TranscriptionResult(notes, result.elapsed));
    _submitModelBacklog();
  }

  int? _trackSoloNote(
      Float64List window, PitchFrame frame, int? midi, double? cents) {
    final update = _soloTranscription.track(frame, window, midi,
        humming: _useHummingTranscription, cents: cents);
    if (_useSoloTranscription || _takeSupportsAttackHints) {
      if (update.completed case final span?) _saveSoloSpan(span);
      if (update.active case final span?) {
        _saveSoloSpan(span, provisional: true);
      }
    }
    if (_useSoloTranscription) {
      final sounding = update.active?.midi;
      if (sounding != null || !_transcriptionResult.isEmpty) {
        setState(() => _transcriptionResult = sounding == null
            ? TranscriptionResult.empty
            : TranscriptionResult(
                [TranscribedNote(sounding, 1, 0)], Duration.zero));
      }
    }
    return update.completed?.midi == update.active?.midi
        ? update.active?.midi
        : null;
  }

  void _saveSoloSpan(SoloSpan span, {bool provisional = false}) {
    final history =
        _useSoloTranscription ? _intonationHistory : _soloHintHistory;
    history.addSoloSpan(span,
        sampleRate: audio.captureSampleRate,
        offset: _takeOffset,
        provisional: provisional);
  }

  void _finishSoloTranscription() {
    if (!_useSoloTranscription && !_takeSupportsAttackHints) return;
    for (final span in _soloTranscription.finish()) {
      _saveSoloSpan(span);
    }
  }

  void _onTranscriptionError(Object error) {
    if (_disposed || !mounted) return;
    _finishSoloTranscription();
    _intonationHistory.finalizeCenters();
    _practice.finish();
    _resetTranscriptionInput();
    setState(() => _transcriptionIssue = _TranscriptionIssue.modelMissing);
  }

  void _resetTranscriptionInput() {
    _soloModelTake?.endSegment(_transcriptionStartSample);
    _soloTranscription.clear();
    _livePractice?.clearSignal();
    _shortPitchMeasurements?.clear();
    _lowBassPitchMeasurements?.clear();
    _transcriptionStartSample = _pitchWindows.samplesReceived + _takeOffset;
    _submittedWindow = null;
    _modelBacklog.clear();
    _lastArchivedModelEnd = _transcriptionStartSample;
    _decimator.reset();
    _transcriptionWindow.clear();
    _decimatedSinceInference = 0;
    _transcriptionUnchanged = 0;
    _transcriptionResult = TranscriptionResult.empty;
  }

  Future<void> _setTranscriptionEnabled(bool enabled) {
    if (_disposed || !mounted) return Future<void>.value();
    if (enabled == _transcriptionEnabled) {
      return _transcriptionSession.setEnabled(enabled);
    }
    if (!enabled) {
      _finishSoloTranscription();
      if (_practice.isRecording) _intonationHistory.finalizeCenters();
      _practice.finish();
      _stopPracticeReplay();
      _takeOffset = 0;
    } else if (_captureRequested) {
      _startPracticeTake();
    }
    _resetTranscriptionInput();
    setState(() {
      if (enabled) _transcriptionIssue = _TranscriptionIssue.none;
    });
    return _transcriptionSession.setEnabled(enabled);
  }

  void _resetSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _isListening) {
        setState(() => _status = TunerStatus.listening);
      }
    });
  }

  void _processAudioData(Uint8List data) {
    if (_disposed || !_captureRequested) return;
    final pcm = _engine.pcmToFloat(data);
    final count =
        _practice.isRecording ? _practice.append(pcm.length) : pcm.length;
    final recording = _takeRecording;
    if (_practice.isRecording && recording != null && !recording.atLimit) {
      recording.append(data, count);
      if (recording.atLimit && mounted) setState(() {});
    }
    final samples =
        count == pcm.length ? pcm : Float64List.sublistView(pcm, 0, count);
    // The model must receive the very first samples too, not only the
    // callbacks that happen to arrive after the tuner window is full.
    if (_practice.isRecording && !_useSoloTranscription) {
      _soloModelTake?.addAudio(samples,
          segmentStart: _transcriptionStartSample);
      _feedTranscription(samples);
    }
    _pitchWindows.add(samples, _analysePitchWindow);
    if (_practice.isRecording &&
        _engine.detectorKind == DetectorKind.yin &&
        _engine.pitchRefinement) {
      final measurements = _shortPitchMeasurements ??=
          PracticePitchMeasurements(
              sampleRate: audio.captureSampleRate,
              windowSamples: shortNotePitchWindowSamples);
      final start = _practice.samples - samples.length;
      measurements.add(samples,
          start: start,
          reference: _practicePitchTable,
          onMeasurement: _takeUsesBassPitchFallback
              ? _intonationHistory.addBassShortPitch
              : _intonationHistory.addShortPitch);
      if (_takeUsesBassPitchFallback) {
        final lowBass = _lowBassPitchMeasurements ??= PracticePitchMeasurements(
            sampleRate: audio.captureSampleRate,
            windowSamples: lowBassPitchWindowSamples);
        lowBass.add(samples,
            start: start,
            reference: _practicePitchTable,
            onMeasurement: _intonationHistory.addLowBassPitch);
      }
    }
    if (_practice.isRecording && _practice.atLimit) unawaited(_stopCapture());
  }

  void _analysePitchWindow(int endSample, Float64List window) {
    // One window per exact hop, irrespective of callback partition.
    final result = _pitchEngine.analyse(window);
    // Then re-scan the lag neighbourhood around what the detector chose,
    // before anything smooths or displays it. 0.548 ms, 2.4% of the frame
    // budget, and on GuitarSet it takes the median error from 2.45 to 2.05
    // cents and the needle's jitter down by a fifth without moving a single
    // voicing or octave decision (bench/REPORT.md §38.1). On by default;
    // `refinePitch` returns its input untouched when the setting is off.
    final refined = _engine.refinePitch(
        window, result.frequency, audio.captureSampleRate.toDouble());
    final frame = _pitchFrames.add(
      window,
      endSample: endSample,
      sampleRate: audio.captureSampleRate,
      estimate: result,
      refinedHz: refined,
    );
    // The needle smooths accepted frames separately from practice analysis.
    final smoothed = _engine.acceptFrame(
      pitched: frame.voiced,
      probability: frame.confidence,
      pitch: frame.refinedHz ?? -1,
    );
    if (_practice.isRecording &&
        frame.startSample + _takeOffset >= _transcriptionStartSample) {
      _intonationHistory.pitchTrace.add(frame,
          detector: _engine.detectorKind,
          acceptedForTuning: smoothed != null,
          offset: _takeOffset,
          segmentStart: _transcriptionStartSample);
      final hz = frame.refinedHz;
      final guide = _livePractice;
      final measured = hz == null ? null : _practicePitchTable.nearestNote(hz);
      final midi = measured == null ? null : midiForNoteName(measured.note);
      if (smoothed != null && measured != null && midi != null) {
        _intonationHistory.addPitch(
            frame.endSample + _takeOffset, midi, measured.cents);
      }
      final repeatedMidi =
          guide != null || _useSoloTranscription || _takeSupportsAttackHints
              ? _trackSoloNote(window, frame, midi, measured?.cents)
              : null;
      if (guide != null) {
        final audible = centeredHopPower(window, analysisHopSamples) >=
            practiceSilencePower;
        final heard = audible && smoothed != null ? midi : null;
        final wasShowingPitch = guide.hz != null;
        final wasWaiting = guide.waitingForPitch;
        guide.observe(heard == null ? null : hz, heard,
            audible: audible,
            repeatedMidi: repeatedMidi,
            cents: measured?.cents);
        if (heard == null &&
            (wasShowingPitch || wasWaiting != guide.waitingForPitch) &&
            mounted) {
          setState(() {});
        }
      }
    }
    if (smoothed != null) {
      final detection = _engine.detectNote(smoothed, inTuneCents: _inTuneCents);
      _resetSilenceTimer();
      if (mounted) {
        setState(() => _status = _statusFromTuning(detection.status));
      }
    }

    // FFT — throttled to ~20 fps, over the most recent 2048 samples.
    final now = DateTime.now();
    if (now.difference(_lastFftUpdate) >= _fftFrameInterval) {
      _lastFftUpdate = now;
      _engine.computeFFT(
          Float64List.sublistView(window, window.length - TunerEngine.fftSize));
    }
  }

  Future<void> _stopCapture({bool pauseTake = false}) {
    if (_practice.isRecording && !_useSoloTranscription) {
      _finishModelTranscription();
    }
    _finishSoloTranscription();
    if (_practice.isRecording) _intonationHistory.finalizeCenters();
    if (pauseTake) {
      _practice.pause();
    } else {
      _practice.finish();
    }
    // Logical cancellation precedes platform cleanup: callbacks and pending
    // inference cannot repopulate either display while stop is awaiting I/O.
    final stopped = _capture.stop();
    _pitchWindows.clear();
    _resetTranscriptionInput();
    _silenceTimer?.cancel();
    if (mounted && !_disposed) {
      _engine.reset();
    }
    return stopped;
  }

  void _finishModelTranscription() {
    if (!_transcriptionSession.isReady) return;
    final pending = _submittedWindow?.timing;
    final size = _transcriptionWindow.available;
    final tail = _modelWindow(size, _modelInputEnd);
    final frontier = _modelBacklog.isEmpty
        ? pending?.end ?? _lastArchivedModelEnd
        : _modelBacklog.last.timing.end;
    final windows = [
      ..._modelBacklog,
      if (size > 0 && tail.end > frontier)
        (
          input: BasicPitchGeometry.padInput(_transcriptionWindow.lastN(size)),
          timing: tail
        ),
    ];
    if (pending == null && windows.isEmpty) return;
    final take = _practice.takeId;
    final operation = _transcriptionSession.finishCapture(
      windows: [for (final window in windows) window.input],
      onArchived: (result, index) {
        final window = index == null ? pending : windows[index].timing;
        if (!mounted ||
            _disposed ||
            _practice.takeId != take ||
            window == null) {
          return;
        }
        _archiveModelResult(result, window);
        _intonationHistory.finalizeCenters();
        setState(() {});
      },
    );
    _finishingTranscription = operation;
    unawaited(operation.whenComplete(() {
      if (!mounted || _disposed || _finishingTranscription != operation) return;
      setState(() => _finishingTranscription = null);
    }));
  }

  void _toggleToneGenerator(String note) {
    _metronome.stop();
    _stopPracticeReplay();
    if (_captureRequested) _stopCapture();
    if (_currentlyPlayingNote == note) {
      _stopToneGenerator();
    } else {
      final frequency = _engine.getFrequencyForNote(note);
      if (frequency != null) {
        _toneGenerator.playNote(frequency);
        setState(() {
          _currentlyPlayingNote = note;
          _isGeneratingTone = true;
          _status = TunerStatus.playing;
        });
      }
    }
  }

  void _stopToneGenerator() {
    _toneGenerator.stopNote();
    setState(() {
      _currentlyPlayingNote = null;
      _isGeneratingTone = false;
      _status = TunerStatus.idle;
    });
  }

  void _discardPracticeTake() {
    final wasRecording = _practice.isRecording;
    _stopPracticeReplay();
    _soloTranscription.clear();
    _pitchFrames.clear();
    setState(() {
      _practice.discard();
      _takeRecording = null;
      _takeModelTrace = null;
      _takeExerciseId = null;
      _takePassage = null;
      _livePractice = null;
      _clearScoreReview();
      _intonationHistory.clear();
    });
    if (wasRecording) unawaited(_stopCapture());
  }

  void _startPracticeReplay({int? startSample}) {
    if (_captureRequested ||
        _practice.phase != PracticePhase.review ||
        _finishingTranscription != null ||
        _preparingScore) {
      return;
    }
    final notes = _visibleScoreNotes(_scoreNotes);
    if (notes.isEmpty ||
        (startSample != null && !notes.any((note) => note.end > startSample))) {
      return;
    }
    _stopReferencePreview();
    _metronome.stop();
    _stopRecordedPlayback();
    if (_isGeneratingTone) _stopToneGenerator();
    final take = _practice.takeId;
    final pitches = _practicePitchTable;
    setState(() {
      _isReplaying = true;
      _scoreReplayGeneration++;
    });
    _practiceReplay.start(
      notes,
      sampleRate: audio.captureSampleRate,
      startSample: startSample,
      play: (sounding, attacks) {
        if (_practice.takeId == take) {
          final frequencies = {
            for (final note in sounding) pitches.frequencyForMidi(note.midi),
          };
          final output = _toneGenerator;
          if (output is audio.PracticeChordOutput) {
            (output as audio.PracticeChordOutput).playChord(
              frequencies.toList(),
              attacks: {
                for (final note in attacks) pitches.frequencyForMidi(note.midi),
              },
            );
          } else {
            output.playNote(frequencies.first);
          }
        }
      },
      silence: _toneGenerator.stopNote,
      onDone: _stopSynthesizedReplay,
    );
  }

  void _stopPracticeReplay() {
    _stopReferencePreview();
    _stopRecordedPlayback();
    _stopSynthesizedReplay();
  }

  Future<void> _playReferenceMelody(
    ReferencePlayback playback,
    ValueChanged<int?> onAttack, {
    required double speed,
    required bool loop,
    required bool useTakeTuning,
    PracticeNoteRange? range,
  }) async {
    if (!_canChooseExercise || playback.notes.isEmpty) return;
    _metronome.stop();
    _stopPracticeReplay();
    if (_isGeneratingTone) _stopToneGenerator();

    final output = _toneGenerator;
    final pitches = useTakeTuning && _practice.phase == PracticePhase.review
        ? _practicePitchTable
        : _engine.pitchTable;
    const sampleRate = audio.captureSampleRate;
    final samplesPerWrittenSecond = sampleRate / speed;
    final indices = <PracticedNote, int>{};
    final last = range?.endIndex;
    final notes = last == null ? playback.notes : playback.notes.take(last + 1);
    for (final (index, (:midi, :start, :end)) in notes.indexed) {
      final onset = (start * samplesPerWrittenSecond).round();
      final offset =
          math.max(onset + 1, (end * samplesPerWrittenSecond).round());
      indices[PracticedNote(midi, 0, onset, offset, null, 0)] = index;
    }
    final preview = _referencePreview = Completer<void>();
    _practiceReplay.start(
      indices.keys.toList(growable: false),
      sampleRate: sampleRate,
      startSample:
          range == null ? 0 : indices.keys.elementAt(range.startIndex).start,
      endSample: last == null
          ? (playback.endSeconds * samplesPerWrittenSecond).round()
          : null,
      loop: loop,
      play: (sounding, _) {
        final note = sounding.last;
        output.playNote(pitches.frequencyForMidi(note.midi));
        onAttack(indices[note]);
      },
      silence: () {
        output.stopNote();
        onAttack(null);
      },
      onDone: () {
        _referencePreview = null;
        preview.complete();
      },
    );
    await preview.future;
  }

  void _stopReferencePreview() {
    final preview = _referencePreview;
    if (preview == null) return;
    _referencePreview = null;
    _practiceReplay.stop();
    _toneGenerator.stopNote();
    preview.complete();
  }

  Future<void> _playFromNote(
    BuildContext sheetContext,
    PracticedNote note, {
    required int take,
    required PracticeScoreEdits edits,
    bool original = false,
  }) async {
    final route = ModalRoute.of(sheetContext);
    if (route == null || !route.isCurrent) return;
    Navigator.pop(sheetContext);
    await route.completed;
    if (!mounted ||
        _disposed ||
        _practice.takeId != take ||
        _scoreEdits != edits) {
      return;
    }
    if (original) {
      await _playRecordedAudio(startSample: note.start);
    } else {
      _startPracticeReplay(startSample: note.start);
    }
  }

  void _stopSynthesizedReplay() {
    if (!_isReplaying) return;
    _practiceReplay.stop();
    _toneGenerator.stopNote();
    setState(() => _isReplaying = false);
  }

  void _toggleRecordedPlayback() {
    if (_isPlayingRecording) {
      _stopRecordedPlayback();
    } else {
      unawaited(_playRecordedAudio());
    }
  }

  Future<void> _playRecordedAudio({int startSample = 0}) async {
    final recording = _takeRecording;
    final output = _practiceAudioOutput;
    if (_captureRequested ||
        _practice.phase != PracticePhase.review ||
        output == null ||
        recording == null ||
        !recording.containsSample(startSample)) {
      return;
    }
    _metronome.stop();
    _stopPracticeReplay();
    if (_isGeneratingTone) _stopToneGenerator();
    final playback = ++_recordingPlaybackGeneration;
    setState(() => _isPlayingRecording = true);
    try {
      await output.playPracticeAudio(recording, startSample: startSample);
    } catch (_) {
      if (mounted && !_disposed && playback == _recordingPlaybackGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(AppLocalizations.of(context).practiceAudioPlaybackFailed),
        ));
      }
    } finally {
      if (mounted && !_disposed && playback == _recordingPlaybackGeneration) {
        setState(() => _isPlayingRecording = false);
      }
    }
  }

  void _stopRecordedPlayback() {
    if (!_isPlayingRecording) return;
    _recordingPlaybackGeneration++;
    _practiceAudioOutput?.stopPracticeAudio();
    setState(() => _isPlayingRecording = false);
  }

  Future<void> _exportPracticeTake(PracticeExportFormat format) async {
    if (_practice.phase != PracticePhase.review ||
        _finishingTranscription != null ||
        _isExportingTake) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final passage = _takePassage;
    setState(() => _isExportingTake = true);
    try {
      final bytes = encodePracticeExport(
        format,
        history: _intonationHistory,
        sampleRate: audio.captureSampleRate,
        durationSamples: _practice.samples,
        reference: _practicePitchTable,
        toleranceCents: _inTuneCents,
        tempo: _scoreTempo,
        notation: _scoreNotation,
        referencePassage: passage == null
            ? null
            : (
                title: passage.reference.title,
                exerciseId: passage.reference.exercise?.id,
                selection: passage.selection
              ),
        excludedScoreNotes: _excludedScoreNotes,
        scoreNotes: _scoreSource != _PracticeScoreSource.original ||
                _scoreEdits.hasChanges
            ? _scoreNotes
            : null,
        assistedScore: _showAssistedScore,
        soloModelScore: _showSoloModelScore,
        trimmedTailScore: _scoreSource == _PracticeScoreSource.trimmedTails,
        scoreModelCoverage: _showSoloModelScore ? _soloModelCoverage : null,
        basicPitchScoreSettings: _takeBasicPitchScoreSettings,
        modelTrace: _takeModelTrace,
        showCents: _showTranscriptionCents,
        formatCents: (cents) => _formatTranscriptionCents(l10n, cents),
      );
      final suffix = switch (format) {
        PracticeExportFormat.pitchTrace => '-pitch-trace',
        PracticeExportFormat.modelTrace => '-basic-pitch-trace',
        _ => '',
      };
      await FilePicker.platform.saveFile(
        dialogTitle: l10n.practiceExport,
        fileName: 'crisptuner-take-${_practice.takeId}$suffix'
            '.${format.extension}',
        bytes: bytes,
        lockParentWindow: true,
      );
    } catch (_) {
      if (mounted && !_disposed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.practiceExportFailed)),
        );
      }
    } finally {
      if (mounted && !_disposed) setState(() => _isExportingTake = false);
    }
  }

  String? get _historyId => switch (_practiceStartedAt) {
        final date? => '${date.microsecondsSinceEpoch}-${_practice.takeId}',
        null => null,
      };

  Future<void> _savePracticeHistory() async {
    final id = _historyId;
    final startedAt = _practiceStartedAt;
    if (id == null ||
        startedAt == null ||
        _practice.phase != PracticePhase.review ||
        _finishingTranscription != null ||
        _savingToHistory ||
        id == _savedHistoryId) {
      return;
    }
    final take = SavedPracticeTake.summarize(
      id: id,
      startedAt: startedAt,
      title: _historyTitle,
      comparisonGroup: _historyComparisonGroup,
      passage: _takePassage?.selection,
      exerciseId: _takePassage?.reference.exercise?.id,
      durationMs: _practice.samples * 1000 ~/ audio.captureSampleRate,
      tolerance: _inTuneCents,
      notes: _intonationHistory.notes,
    );
    if (take.noteCount == 0) return;
    setState(() => _savingToHistory = true);
    try {
      await _practiceHistory.save(take);
      if (mounted && !_disposed) setState(() => _savedHistoryId = id);
    } catch (_) {
      if (mounted && !_disposed) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context).practiceHistoryFailed),
        ));
      }
    } finally {
      if (mounted && !_disposed) setState(() => _savingToHistory = false);
    }
  }

  Future<void> _showPracticeHistory() async {
    ModalRoute<SavedPracticeTake>? route;
    final selected = await showModalBottomSheet<SavedPracticeTake>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        route = ModalRoute.of<SavedPracticeTake>(sheetContext);
        return PracticeHistoryView(
          store: _practiceHistory,
          canOpenPassage: (take) =>
              _canChooseExercise &&
              take.passage?.staff == 0 &&
              _exerciseChoice(take.passageExerciseId) != null,
          onOpenPassage: (take) => Navigator.pop(sheetContext, take),
        );
      },
    );
    if (selected != null) {
      await route?.completed;
      if (!mounted || _disposed || !_canChooseExercise) return;
      final choice = _exerciseChoice(selected.passageExerciseId);
      final passage = selected.passage;
      if (choice != null && passage != null) {
        final reference = _buildPracticeExercise(choice);
        if (passage.staff < reference.staves.length &&
            scoreMidiPitches(reference.staves[passage.staff].atConcertPitch())
                .every((pitch) =>
                    pitch + passage.transpose >= 0 &&
                    pitch + passage.transpose <= 127)) {
          _selectPracticeReference(reference, initialPassage: passage);
        }
      }
      return;
    }
    if (!mounted || _disposed || _savedHistoryId == null) return;
    try {
      final entries = await _practiceHistory.list();
      if (mounted &&
          !_disposed &&
          !entries.any((entry) => entry.id == _savedHistoryId)) {
        setState(() => _savedHistoryId = null);
      }
    } catch (_) {
      // The history screen reports storage errors when opened.
    }
  }

  Future<void> _importPracticeReference() async {
    if (_isImportingReference || _captureRequested) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _isImportingReference = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: l10n.practiceImportReference,
        type: FileType.custom,
        allowedExtensions: referenceExtensions,
        withReadStream: true,
      );
      if (result == null || !mounted || _disposed) return;
      final file = result.files.single;
      if (file.size > referenceByteLimit) {
        throw const FormatException('Reference file is too large');
      }
      final bytes = BytesBuilder(copy: false);
      final fileBytes = file.bytes;
      final stream = file.readStream ??
          (fileBytes != null ? Stream.value(fileBytes) : file.xFile.openRead());
      await for (final chunk in stream) {
        if (chunk.length > referenceByteLimit - bytes.length) {
          throw const FormatException('Reference file is too large');
        }
        bytes.add(chunk);
      }
      if (!mounted || _disposed) return;
      final reference = await compute(
          decodePracticeReference, (file.name, bytes.takeBytes()));
      if (!mounted || _disposed) return;
      _selectPracticeReference(reference);
    } catch (_) {
      if (mounted && !_disposed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.practiceImportFailed)),
        );
      }
    } finally {
      if (mounted && !_disposed) setState(() => _isImportingReference = false);
    }
  }

  void _selectPracticeReference(PracticeReference reference,
      {PracticePassage? initialPassage}) {
    final instrument = _engine.selectedInstrument;
    if (reference.exercise == null &&
        bowedPracticeInstruments.contains(instrument)) {
      reference = PracticeReference(reference.title, reference.staves,
          fingeringInstrument: instrument);
    }
    setState(() {
      _practiceReference = reference;
      _referenceStaffIndex = initialPassage?.staff ?? 0;
      final exercise = reference.exercise;
      _referenceTranspose = initialPassage?.transpose ??
          (exercise != null && exercise.id == _takeExerciseId
              ? _takeExerciseTranspose
              : 0);
    });
    if (!_captureRequested) {
      _showPracticeReference(initialRange: initialPassage?.range);
    }
  }

  Future<void> _receivePracticeDocument((String, Uint8List) document) async {
    final generation = ++_handoffGeneration;
    try {
      final reference = await compute(decodePracticeReference, document);
      if (!mounted || _disposed || generation != _handoffGeneration) return;
      if (!_canChooseExercise) {
        setState(() => _pendingReference = reference);
        return;
      }
      final route = _referenceRoute;
      if (route?.isCurrent == true) {
        route!.navigator?.pop();
        await route.completed;
        if (!mounted || _disposed || generation != _handoffGeneration) return;
        if (!_canChooseExercise) {
          setState(() => _pendingReference = reference);
          return;
        }
      }
      _pendingReference = null;
      _selectPracticeReference(reference);
    } catch (_) {
      if (!mounted || _disposed || generation != _handoffGeneration) return;
      _showPracticeImportFailure();
    }
  }

  void _showPracticeImportFailure() {
    if (!mounted || _disposed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _disposed) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).practiceImportFailed),
      ));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _canChooseExercise =>
      !_captureRequested && !_practice.isPaused && !_isImportingReference;

  Object? _exerciseChoice(String? id) {
    final parts = id?.split('/');
    if (parts == null || parts.length != 2) return null;
    final family = parts.first;
    final name = parts.last;
    if (family == 'advent') {
      return AdventSong.values.where((song) => song.name == name).firstOrNull;
    }
    final instrument = bowedPracticeInstruments
        .where((instrument) => instrument.name == family)
        .firstOrNull;
    final exercise = CelloExercise.values
        .where((exercise) => exercise.name == name)
        .firstOrNull;
    return instrument == null || exercise == null
        ? null
        : (instrument, exercise);
  }

  String _practiceExerciseTitle(
      AppLocalizations l10n, Instrument instrument, CelloExercise exercise) {
    final tonic = TunerEngine.stripOctave(
        noteNameForMidi(bowedExerciseTonic(instrument, exercise)));
    return switch (exercise) {
      CelloExercise.openStrings => l10n.celloOpenStrings,
      CelloExercise.cMajor ||
      CelloExercise.dMajor =>
        l10n.practiceMajorScale(tonic),
      CelloExercise.aMinor => l10n.practiceNaturalMinorScale(tonic),
      CelloExercise.aHarmonicMinor => l10n.practiceHarmonicMinorScale(tonic),
      CelloExercise.aMelodicMinor => l10n.practiceMelodicMinorScale(tonic),
      CelloExercise.intervals => l10n.practiceIntervalsFrom(tonic),
      CelloExercise.stringCrossings => l10n.celloStringCrossings,
      CelloExercise.repeatedBows => l10n.celloRepeatedBows,
      CelloExercise.sustainedNotes => l10n.celloSustainedNotes,
    };
  }

  Future<void> _choosePracticeExercise() async {
    if (!_canChooseExercise) return;
    final l10n = AppLocalizations.of(context);
    var selected = _lastExerciseInstrument ??
        (bowedPracticeInstruments.contains(_engine.selectedInstrument)
            ? _engine.selectedInstrument
            : Instrument.cello);
    final choice = await showDialog<Object>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => SimpleDialog(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.practiceExercises),
              DropdownButton<Instrument>(
                isExpanded: true,
                value: selected,
                onChanged: (value) => update(() => selected = value!),
                items: [
                  for (final instrument in bowedPracticeInstruments)
                    DropdownMenuItem(
                      value: instrument,
                      child: Text(instrumentName(l10n, instrument)),
                    ),
                ],
              ),
            ],
          ),
          children: [
            for (final exercise in CelloExercise.values)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(dialogContext, (selected, exercise)),
                child: Text(_practiceExerciseTitle(l10n, selected, exercise)),
              ),
            if (selected == Instrument.cello) ...[
              const Divider(),
              for (final song in AdventSong.values)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialogContext, song),
                  child: Text(_adventTitle(song)),
                ),
            ],
          ],
        ),
      ),
    );
    if (choice == null || !mounted || _disposed || !_canChooseExercise) return;
    if (choice is (Instrument, CelloExercise)) {
      _lastExerciseInstrument = choice.$1;
    } else if (choice is! AdventSong) {
      return;
    }
    _selectPracticeReference(_buildPracticeExercise(choice));
  }

  PracticeReference _buildPracticeExercise(Object choice) {
    final l10n = AppLocalizations.of(context);
    if (choice is AdventSong) {
      return PracticeReference(_adventTitle(choice), [
        buildAdventScore(choice)
      ], exercise: (
        id: 'advent/${choice.name}',
        instructions: l10n.practiceAdventInstructions
      ));
    }
    final (instrument, exercise) = choice as (Instrument, CelloExercise);
    final tonic = bowedExerciseTonic(instrument, exercise);
    final instructions = switch (exercise) {
      CelloExercise.openStrings => l10n.celloOpenStringsInstructions,
      CelloExercise.cMajor ||
      CelloExercise.dMajor ||
      CelloExercise.aMinor ||
      CelloExercise.aHarmonicMinor =>
        instrument == Instrument.doubleBass
            ? l10n.practiceBassScaleInstructions
            : l10n.celloScaleInstructions,
      CelloExercise.aMelodicMinor => l10n.celloMelodicMinorInstructions,
      CelloExercise.intervals => l10n.practiceIntervalsFromInstructions(
          TunerEngine.stripOctave(noteNameForMidi(tonic))),
      CelloExercise.stringCrossings => l10n.celloStringCrossingsInstructions,
      CelloExercise.repeatedBows => l10n.celloRepeatedBowsInstructions,
      CelloExercise.sustainedNotes => l10n.celloSustainedNotesInstructions,
    };
    return PracticeReference(
      _practiceExerciseTitle(l10n, instrument, exercise),
      [buildBowedExercise(instrument, exercise)],
      exercise: (
        id: '${instrument.name}/${exercise.name}',
        instructions: instructions
      ),
      scaleTonic: exercise.scaleTonic == null ? null : tonic,
      fingeringInstrument: instrument,
    );
  }

  String _adventTitle(AdventSong song) => switch (song) {
        AdventSong.lasstUns => 'Lasst uns froh und munter sein',
        AdventSong.oDu => 'O du fröhliche',
        AdventSong.leise => 'Leise rieselt der Schnee',
      };

  Future<void> _startExercise({PracticeNoteRange? referenceRange}) async {
    if (!_canChooseExercise) return;
    if (!_transcriptionEnabled) await _setTranscriptionEnabled(true);
    if (!mounted ||
        _disposed ||
        !_canChooseExercise ||
        !_transcriptionEnabled) {
      return;
    }
    final tunerContext = _tunerContentKey.currentContext;
    if (tunerContext != null) {
      final position = Scrollable.maybeOf(tunerContext)?.position;
      if (position != null) position.jumpTo(position.minScrollExtent);
    }
    await _toggleListening(referenceRange: referenceRange);
  }

  void _showPracticeReference({PracticeNoteRange? initialRange}) {
    final reference = _practiceReference;
    if (reference == null) return;
    final palette = TunerPalette.of(context);
    final exercise = reference.exercise;
    final canCompare = _practice.phase == PracticePhase.review &&
        _finishingTranscription == null &&
        (exercise == null || exercise.id == _takeExerciseId);
    final notes = canCompare ? _visibleScoreNotes(_scoreNotes) : null;
    final passage = _takePassage;
    final comparisonPassage = passage != null &&
            (identical(passage.reference, reference) ||
                (exercise != null &&
                    passage.reference.exercise?.id == exercise.id))
        ? passage.selection
        : null;
    final take = _practice.takeId;
    final edits = _scoreEdits;
    final canReplay = notes != null && !_captureRequested && !_preparingScore;
    final originalAudioSamples =
        _practiceAudioOutput == null ? 0 : _takeRecording?.sampleCount ?? 0;
    final coverage = _showSoloModelScore
        ? _soloModelCoverage
        : _practiceUsesModel && !_showAssistedScore
            ? _intonationHistory.modelCoverage
            : null;
    final l10n = AppLocalizations.of(context);
    final comparisonSource = switch (_scoreSource) {
      _PracticeScoreSource.soloModel =>
        l10n.practiceComparisonUsesSoloModelScore,
      _PracticeScoreSource.assisted => l10n.practiceComparisonUsesAssistedScore,
      _PracticeScoreSource.trimmedTails =>
        l10n.practiceComparisonUsesTrimmedTails,
      _PracticeScoreSource.original =>
        _scoreEdits.hasChanges ? l10n.practiceComparisonUsesEditedScore : null,
    };
    ModalRoute<void>? shownRoute;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.surfaceStrong,
      builder: (sheetContext) {
        shownRoute = ModalRoute.of<void>(sheetContext);
        _referenceRoute = shownRoute;
        return PracticeReferenceView(
          reference: reference,
          palette: palette,
          initialStaffIndex: _referenceStaffIndex,
          initialTranspose: _referenceTranspose,
          initialRange: initialRange,
          onTransposeChanged: (value) => _referenceTranspose = value,
          canTranspose: !_captureRequested && !_practice.isPaused,
          toleranceCents: _inTuneCents,
          comparisonTranspose: exercise == null ? null : _takeExerciseTranspose,
          comparisonSource: comparisonSource,
          comparisonPassage: comparisonPassage,
          onPreview: _canChooseExercise ? _playReferenceMelody : null,
          onStopPreview: _stopReferencePreview,
          onPlayFrom: canReplay
              ? (note, {required original}) => _playFromNote(sheetContext, note,
                  take: take, edits: edits, original: original)
              : null,
          originalAudioSamples: originalAudioSamples,
          onStaffChanged: (index) => _referenceStaffIndex = index,
          compare: notes == null
              ? null
              : (score, expandRepeats, range) => compute(comparePracticeTake, (
                    score: score,
                    notes: notes,
                    sampleRate: audio.captureSampleRate,
                    modelCoverage: coverage,
                    expandRepeats: expandRepeats,
                    range: range,
                  )),
          onStart: _canChooseExercise
              ? (range) async {
                  final dismissed = ModalRoute.of(sheetContext)?.completed;
                  Navigator.pop(sheetContext);
                  await dismissed;
                  if (mounted &&
                      !_disposed &&
                      identical(reference, _practiceReference)) {
                    await _startExercise(referenceRange: range);
                  }
                }
              : null,
          onRemove: () {
            Navigator.pop(sheetContext);
            setState(() => _practiceReference = null);
          },
        );
      },
    ).whenComplete(() {
      if (identical(_referenceRoute, shownRoute)) {
        _referenceRoute = null;
        _stopReferencePreview();
      }
    });
  }

  Widget _buildPracticeControls(AppLocalizations l10n) {
    final phase = _practice.phase;
    final savedToHistory =
        _savedHistoryId != null && _savedHistoryId == _historyId;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        if (phase == PracticePhase.recording)
          TextButton.icon(
            onPressed: () => _stopCapture(pauseTake: true),
            icon: const Icon(Icons.pause),
            label: Text(l10n.practicePause),
          ),
        if (phase == PracticePhase.paused) ...[
          TextButton.icon(
            onPressed: _toggleListening,
            icon: const Icon(Icons.mic),
            label: Text(l10n.practiceResume),
          ),
          TextButton(
            onPressed: () => setState(_practice.finish),
            child: Text(l10n.practiceFinish),
          ),
        ],
        if (phase == PracticePhase.review &&
            (_isReplaying ||
                (_finishingTranscription == null && _hasWrittenScoreNotes)))
          TextButton.icon(
            onPressed: _captureRequested || _preparingScore
                ? null
                : _isReplaying
                    ? _stopSynthesizedReplay
                    : _startPracticeReplay,
            icon: Icon(_isReplaying ? Icons.stop : Icons.play_arrow),
            label: Text(
                _isReplaying ? l10n.practiceStopReplay : l10n.practiceReplay),
          ),
        if (phase == PracticePhase.review &&
            _takeRecording?.isEmpty == false) ...[
          TextButton.icon(
            onPressed: _captureRequested ? null : _toggleRecordedPlayback,
            icon: Icon(_isPlayingRecording ? Icons.stop : Icons.play_arrow),
            label: Text(_isPlayingRecording
                ? l10n.practiceStopReplay
                : l10n.practicePlayOriginal),
          ),
          IconButton(
            tooltip: l10n.practiceDeleteAudio,
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              _stopRecordedPlayback();
              setState(() => _takeRecording = null);
            },
          ),
        ],
        if (phase == PracticePhase.review)
          PopupMenuButton<PracticeExportFormat>(
            tooltip: l10n.practiceExport,
            icon: const Icon(Icons.save_alt),
            enabled: _finishingTranscription == null && !_isExportingTake,
            onSelected: _exportPracticeTake,
            itemBuilder: (context) => [
              for (final format in PracticeExportFormat.values)
                if ((!format.requiresScore || _hasWrittenScoreNotes) &&
                    (format != PracticeExportFormat.pitchTrace ||
                        _intonationHistory.pitchTrace.isNotEmpty) &&
                    (format != PracticeExportFormat.modelTrace ||
                        _takeModelTrace?.isNotEmpty == true))
                  PopupMenuItem(
                      value: format,
                      child: Text(switch (format) {
                        PracticeExportFormat.pitchTrace =>
                          l10n.practiceExportPitchTrace,
                        PracticeExportFormat.modelTrace =>
                          l10n.practiceExportModelTrace,
                        _ => format.label,
                      })),
            ],
          ),
        if (phase == PracticePhase.review && _intonationHistory.isNotEmpty)
          TextButton(
            onPressed: _finishingTranscription != null ||
                    _savingToHistory ||
                    savedToHistory
                ? null
                : _savePracticeHistory,
            child: Text(savedToHistory
                ? l10n.practiceHistorySaved
                : l10n.practiceHistorySave),
          ),
        TextButton(
          onPressed: _discardPracticeTake,
          child: Text(l10n.practiceDiscard),
        ),
        if (_practice.atLimit) Text(l10n.practiceLimit),
      ],
    );
  }

  static TunerStatus _statusFromTuning(TuningStatus status) {
    switch (status) {
      case TuningStatus.inTune:
        return TunerStatus.inTune;
      case TuningStatus.sharp:
        return TunerStatus.sharp;
      case TuningStatus.flat:
        return TunerStatus.flat;
      case TuningStatus.idle:
        return TunerStatus.listening;
    }
  }

  /// The localized text for the current [_status].
  String _statusText(AppLocalizations l10n) {
    switch (_status) {
      case TunerStatus.idle:
        return l10n.startTuning;
      case TunerStatus.listening:
        return l10n.listening;
      case TunerStatus.inTune:
        return l10n.inTune;
      case TunerStatus.sharp:
        return l10n.tooSharp;
      case TunerStatus.flat:
        return l10n.tooFlat;
      case TunerStatus.playing:
        return l10n
            .playing(TunerEngine.stripOctave(_currentlyPlayingNote ?? ''));
      case TunerStatus.permissionDenied:
        return l10n.micPermissionDenied;
    }
  }

  static String instrumentName(AppLocalizations l10n, Instrument instrument) {
    switch (instrument) {
      case Instrument.guitar:
        return l10n.instrumentGuitar;
      case Instrument.guitar7:
        return l10n.instrumentGuitar7;
      case Instrument.bass:
        return l10n.instrumentBass;
      case Instrument.bass5:
        return l10n.instrumentBass5;
      case Instrument.ukulele:
        return l10n.instrumentUkulele;
      case Instrument.banjo:
        return l10n.instrumentBanjo;
      case Instrument.mandolin:
        return l10n.instrumentMandolin;
      case Instrument.violin:
        return l10n.instrumentViolin;
      case Instrument.viola:
        return l10n.instrumentViola;
      case Instrument.cello:
        return l10n.instrumentCello;
      case Instrument.doubleBass:
        return l10n.instrumentDoubleBass;
    }
  }

  /// Display name for a tuning id.
  ///
  /// Names like "DADGAD" and "Drop D" are the terms players actually use in
  /// every language, so they are deliberately not translated; the descriptive
  /// ones are.
  static String tuningName(AppLocalizations l10n, String id) {
    switch (id) {
      case 'standard':
        return l10n.tuningStandard;
      case 'halfStepDown':
        return l10n.tuningHalfStepDown;
      case 'wholeStepDown':
        return l10n.tuningWholeStepDown;
      case 'lowG':
        return l10n.tuningLowG;
      case 'baritone':
        return l10n.tuningBaritone;
      case 'dTuning':
        return l10n.tuningDTuning;
      case 'solo':
        return l10n.tuningSolo;
      case 'tenor':
        return l10n.tuningTenor;
      case 'octave':
        return l10n.tuningOctave;
      case 'crossAEAE':
        return l10n.tuningCrossAEAE;
      case customTuningId:
        return l10n.tuningCustom;
      case 'dropD':
        return 'Drop D';
      case 'dropC':
        return 'Drop C';
      case 'dropA':
        return 'Drop A';
      case 'dadgad':
        return 'DADGAD';
      case 'openG':
        return 'Open G';
      case 'openD':
        return 'Open D';
      case 'openE':
        return 'Open E';
      case 'openC':
        return 'Open C';
      case 'doubleC':
        return 'Double C';
      default:
        return id;
    }
  }

  static String temperamentName(AppLocalizations l10n, Temperament t) {
    switch (t) {
      case Temperament.equal:
        return l10n.temperamentEqual;
      case Temperament.pythagorean:
        return l10n.temperamentPythagorean;
      case Temperament.quarterCommaMeantone:
        return l10n.temperamentMeantone;
      case Temperament.werckmeisterIII:
        return l10n.temperamentWerckmeister;
      case Temperament.kirnbergerIII:
        return l10n.temperamentKirnberger;
      case Temperament.vallotti:
        return l10n.temperamentVallotti;
    }
  }

  static String detectorName(AppLocalizations l10n, DetectorKind kind) {
    switch (kind) {
      case DetectorKind.yin:
        return l10n.detectorYin;
      case DetectorKind.mpm:
        return l10n.detectorMpm;
      case DetectorKind.swipe:
        return l10n.detectorSwipe;
      case DetectorKind.pyinNote:
        return l10n.detectorPyinNote;
    }
  }

  /// Everything the picker says about a model: what it is good at, and any
  /// caveat about its speed.
  ///
  /// The shared VPS figures in [CrispAsrModel.realTimeFactor] describe a
  /// different environment from the devices running the app. Use direct
  /// measurements for the speed text shown to users.
  ///
  /// The accuracy figures are in `lib/crispasr_model.dart` and
  /// `bench/REPORT.md` §32, §36.4, §37.
  static ({String about, String? speed}) transcriptionModelNotes(
      AppLocalizations l10n, CrispAsrModel model) {
    switch (model) {
      case CrispAsrModel.basicPitch:
        return (about: l10n.transcriptionModelAboutBasicPitch, speed: null);
      case CrispAsrModel.pianoTranscription:
        return (about: l10n.transcriptionModelAboutPiano, speed: null);
      case CrispAsrModel.mt3:
        return (about: l10n.transcriptionModelAboutMt3, speed: null);
      case CrispAsrModel.onsetsAndFrames:
        return (
          about: l10n.transcriptionModelAboutOnsetsAndFrames,
          speed: null
        );
      case CrispAsrModel.hftTransformer:
        // Measured on a physical M1 at the q4_0 and two threads this app
        // uses: 0.76x real time on the CPU, 0.30x on Metal (CrispASR
        // PIANO_METAL_AB.md §8; on a GitHub macos-14 slice, CPU only, 0.56x).
        // Both are under real time, so "keeps up" holds whichever backend
        // the host library has, and nothing stronger is claimed. A phone has
        // not been measured and is not extrapolated to from this.
        return (
          about: l10n.transcriptionModelAboutHft,
          speed: l10n.transcriptionModelSpeedAppleSilicon
        );
    }
  }

  static const List<String> pitchClassNames = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) => _buildScaffold(context),
    );
  }

  int _settingsResetGeneration = 0;
  bool _resettingSettings = false;

  bool get _settingsBusy =>
      _captureRequested ||
      _isGeneratingTone ||
      _isReplaying ||
      _resettingSettings;

  bool get _canResetSettings =>
      !_settingsBusy &&
      !_practice.isPaused &&
      _finishingTranscription == null &&
      _downloadingModel == null &&
      !_loadingReferenceInstrument;

  Future<void> _resetSettings() async {
    if (!_canResetSettings) return;
    setState(() {
      _resettingSettings = true;
      _settingsResetGeneration++;
      _engine.a4Frequency = TunerEngine.defaultA4Frequency;
      _engine.selectedInstrument = Instrument.guitar;
      _engine.tuningId = tuningsFor(Instrument.guitar).first.id;
      _engine.temperament = Temperament.equal;
      _engine.temperamentRoot = 0;
      _engine.pitchRefinement = true;
      _selectDetector(DetectorKind.yin);
      _referenceTone = ReferenceTone.sine;
      _usingReferenceInstrument = false;
      _referencePreset = 0;
      _referenceRoot = _referenceWave?.rootKey ?? 69;
      _updateReferenceOutput();
      _selectedDeviceId = null;
      _showTranscriptionCents = false;
      _liveScorePreview = null;
      _keepNextSoloModelScore = false;
      _keepNextTakeModelTrace = false;
      _transcriptionIssue = _TranscriptionIssue.none;
      _applyBasicPitchOverlapPreference(BasicPitchOverlapTrimming.off);
      _applyBasicPitchAttackPreference(false);
    });
    _setInTuneCents(defaultInTuneCents);
    try {
      await _selectTranscriptionModel(null,
          solo: !TranscriptionService.isSupported, persist: false);
    } finally {
      try {
        await _savePreferences();
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_prefInTuneCents);
        await prefs.remove(_prefShowTranscriptionCents);
        await prefs.remove(_prefTrimBasicPitchOverlaps);
        await prefs.remove(_prefBasicPitchOverlapTrimming);
        await prefs.remove(_prefAssistBasicPitchAttacks);
        if (_transcriptionFromEnv) await prefs.remove(_prefTranscriptionModel);
      } finally {
        if (mounted) setState(() => _resettingSettings = false);
      }
    }
  }

  void _showSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: MediaQuery.sizeOf(context).width < 720,
      constraints: const BoxConstraints(maxWidth: 1000),
      backgroundColor: TunerPalette.of(context).backgroundTop,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.4,
        maxChildSize: 1,
        builder: (sheetContext, controller) => ListenableBuilder(
          listenable: Listenable.merge([_engine, _settingsRevision]),
          builder: (sheetContext, _) {
            final l10n = AppLocalizations.of(sheetContext);
            final palette = TunerPalette.of(sheetContext);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(l10n.settings,
                              style:
                                  Theme.of(sheetContext).textTheme.titleLarge),
                        ),
                      ),
                      TextButton(
                        onPressed: _canResetSettings ? _resetSettings : null,
                        child: Text(l10n.settingsReset),
                      ),
                      CloseButton(onPressed: () => Navigator.pop(sheetContext)),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    child: KeyedSubtree(
                      key: ValueKey(_settingsResetGeneration),
                      child: _buildSettings(l10n, palette),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = TunerPalette.of(context);
    final result = _engine.lastResult;
    final displayNote = result?.displayNote ?? '';
    final pitch = result?.pitch ?? 0.0;
    final cents = result?.cents ?? 0.0;
    final note = result?.note ?? '';
    final livePractice = _practice.isRecording ? _livePractice : null;

    return Scaffold(
      // Not transparent: nothing paints behind the app bar, so a transparent
      // scaffold let the bare window show through as a black (or white) band
      // above the warm background on a device.
      backgroundColor: palette.backgroundTop,
      appBar: AppBar(
        title: Text(l10n.appTitle,
            style: TextStyle(fontSize: 18, color: palette.textPrimary)),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        // Taller than the default 56 so the record button can be 56.
        toolbarHeight: 64,
        leading: IconButton(
          icon: const Icon(Icons.info_outline, size: 20),
          color: palette.textSecondary,
          tooltip: l10n.about,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: _metronome,
            builder: (context, _) => IconButton(
              tooltip: l10n.metronomeTitle,
              color:
                  _metronome.running ? palette.accent : palette.textSecondary,
              icon: _metronome.running
                  ? Text('${_metronome.beat + 1}')
                  : const Icon(Icons.timer_outlined),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => MetronomeView(metronome: _metronome),
              ),
            ),
          ),
          _buildMicButton(l10n, palette),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: IconButton(
              icon: const Icon(Icons.settings_outlined),
              color: palette.textSecondary,
              tooltip: l10n.settings,
              onPressed: _showSettings,
            ),
          ),
        ],
      ),
      body: Container(
        // Fill the viewport. Without this the Container sizes to its scrolling
        // child, so on a tall screen the gradient stopped where the content
        // ended and left a black band below it.
        constraints: const BoxConstraints.expand(),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [palette.backgroundTop, palette.backgroundBottom],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide =
                  constraints.maxWidth >= 720 && constraints.maxHeight >= 550;
              final padding = isWide ? 24.0 : 12.0;

              return SingleChildScrollView(
                padding: EdgeInsets.all(padding),
                child: Center(
                  key: _tunerContentKey,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1050),
                    child: LayoutBuilder(builder: (context, content) {
                      final tunerWidth = content.maxWidth;
                      return Column(
                        children: [
                          if (livePractice != null)
                            _buildLivePractice(
                                l10n, palette, livePractice, tunerWidth * 0.9)
                          else ...[
                            _buildNoteDisplay(l10n, palette, displayNote,
                                scaleFactor: isWide ? 1.2 : 1),
                            const SizedBox(height: 12),
                            _buildTuningMeter(
                                l10n, palette, tunerWidth * 0.9, cents),
                            const SizedBox(height: 4),
                            _buildReadout(l10n, palette, pitch, note),
                            const SizedBox(height: 12),
                            _buildStringIndicators(l10n, palette, note),
                          ],
                          const SizedBox(height: 16),
                          _buildVisualizations(l10n, palette, stacked: isWide),
                          _buildTranscription(l10n, palette),
                        ],
                      );
                    }),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Frequency, plus the temperament deviation when one is in force.
  Widget _buildReadout(
      AppLocalizations l10n, TunerPalette palette, double pitch, String note) {
    final offset = note.isEmpty ? 0.0 : _engine.centsOffsetForNote(note);
    final showOffset = !_engine.temperamentTable.isEqual && note.isNotEmpty;
    return Column(
      children: [
        Text(l10n.hertzValue(pitch.toStringAsFixed(2)),
            style: TextStyle(fontSize: 14, color: palette.textSecondary)),
        if (showOffset)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              l10n.temperamentOffset(
                TunerEngine.stripOctave(note),
                '${offset >= 0 ? '+' : ''}${offset.toStringAsFixed(1)}',
              ),
              style: TextStyle(fontSize: 12, color: palette.textFaint),
            ),
          ),
      ],
    );
  }

  Widget _buildNoteDisplay(
      AppLocalizations l10n, TunerPalette palette, String displayNote,
      {double scaleFactor = 1.0}) {
    final statusText = _statusText(l10n);
    return Semantics(
      liveRegion: true,
      label: displayNote.isEmpty
          ? l10n.noNoteDetected(statusText)
          : l10n.detectedNote(displayNote, statusText),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ExcludeSemantics(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: Text(
                displayNote,
                key: ValueKey(displayNote),
                style: TextStyle(
                  fontSize: 72 * scaleFactor,
                  fontWeight: FontWeight.bold,
                  color: _status == TunerStatus.inTune
                      ? palette.inTune
                      : palette.textPrimary,
                  height: 1,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: ExcludeSemantics(
              child: Text(statusText,
                  style: TextStyle(
                      fontSize: 16 * scaleFactor,
                      color: _statusColor(palette))),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisualizations(AppLocalizations l10n, TunerPalette palette,
      {required bool stacked}) {
    final history = _buildVisualizationCard(
      l10n.pitchHistory,
      PitchHistoryPainter(_engine.pitchHistory, palette.accent,
          baselineColor: palette.outline),
      l10n,
      palette,
      height: stacked ? 120 : 88,
    );
    final spectrum = _buildVisualizationCard(
      l10n.frequencySpectrum,
      FFTPainter(_engine.fftMagnitudes, palette.spectrum),
      l10n,
      palette,
      height: stacked ? 120 : 88,
    );
    if (stacked) {
      return Column(
        children: [history, const SizedBox(height: 12), spectrum],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: history),
        const SizedBox(width: 12),
        Expanded(child: spectrum),
      ],
    );
  }

  /// The live recognized notes and recent intonation measurements.
  Widget _buildTranscription(AppLocalizations l10n, TunerPalette palette) {
    final historyButton = IconButton(
      tooltip: l10n.practiceHistoryTitle,
      icon: const Icon(Icons.history),
      onPressed: _captureRequested ? null : _showPracticeHistory,
    );
    if (!_useSoloTranscription && !_transcription.isAvailable) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${l10n.transcriptionTitle}: ${l10n.transcriptionUnsupported}',
                style: TextStyle(fontSize: 12, color: palette.textFaint),
              ),
            ),
            historyButton,
          ],
        ),
      );
    }

    final notes = _transcriptionResult.notes;
    final reviewedNotes = _practiceView == _PracticeView.pianoRoll &&
            _practice.phase == PracticePhase.review &&
            (_scoreSource != _PracticeScoreSource.original ||
                _scoreEdits.hasChanges)
        ? _visibleScoreNotes(_scoreNotes)
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.transcriptionTitle,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary),
                ),
              ),
              if (_transcriptionEnabled ||
                  _practiceReference != null ||
                  _practice.phase != PracticePhase.idle)
                IconButton(
                  tooltip: l10n.practiceImportReference,
                  icon: const Icon(Icons.file_open_outlined),
                  onPressed: _isImportingReference || _captureRequested
                      ? null
                      : _importPracticeReference,
                ),
              if (_practiceReference != null)
                IconButton(
                  tooltip: l10n.practiceViewReference,
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: _showPracticeReference,
                ),
              if (_transcriptionEnabled)
                IconButton(
                  tooltip: l10n.practiceExercises,
                  icon: const Icon(Icons.library_music_outlined),
                  onPressed:
                      _canChooseExercise ? _choosePracticeExercise : null,
                ),
              if (!_captureRequested) historyButton,
              if (_pendingReference != null)
                IconButton(
                  tooltip: l10n.practiceOpenReceived,
                  icon: const Icon(Icons.move_to_inbox_outlined),
                  onPressed: !_canChooseExercise
                      ? null
                      : () {
                          final reference = _pendingReference!;
                          _pendingReference = null;
                          _selectPracticeReference(reference);
                        },
                ),
              Semantics(
                label: l10n.transcriptionEnable,
                child: Switch(
                  value: _transcriptionEnabled,
                  onChanged: _downloadingModel != null
                      ? null
                      : (value) => _setTranscriptionEnabled(value),
                ),
              ),
            ],
          ),
          if (_transcriptionEnabled &&
              !_captureRequested &&
              !_practice.isPaused &&
              _practiceAudioOutput != null)
            FilterChip(
              label: Text(l10n.practiceKeepAudio(PracticeRecording.maxSeconds)),
              selected: _keepNextTakeAudio,
              onSelected: (value) => setState(() => _keepNextTakeAudio = value),
            ),
          if (_takeRecording case final recording?)
            if (_practice.isRecording || recording.atLimit)
              Text(recording.atLimit
                  ? l10n.practiceAudioLimit(PracticeRecording.maxSeconds)
                  : l10n.practiceRecordingAudio),
          // A model that is not on the device is an ordinary state — the
          // GGUFs are downloads — so the mode failing to start says so here,
          // next to the switch that just flipped back.
          if (_transcriptionIssue == _TranscriptionIssue.modelMissing)
            Text(l10n.transcriptionModelMissing,
                style: TextStyle(fontSize: 11, color: palette.accent)),
          if (_transcriptionIssue == _TranscriptionIssue.libraryMissing)
            Text(l10n.transcriptionLibraryMissing,
                style: TextStyle(fontSize: 11, color: palette.accent)),
          if (_transcriptionEnabled ||
              _practice.phase != PracticePhase.idle) ...[
            Text(
              l10n.transcriptionIntonationHint,
              style: TextStyle(fontSize: 11, color: palette.textFaint),
            ),
            const SizedBox(height: 8),
            if (_practice.phase != PracticePhase.idle)
              _buildPracticeControls(l10n),
            if (_practiceUsesModel &&
                _practice.samples > 0 &&
                !_practice.isRecording)
              Text(
                _finishingTranscription != null
                    ? l10n.transcriptionFinishing
                    : l10n.transcriptionCoverage(
                        100 * _reviewModelCoveredSamples ~/ _practice.samples),
                style: TextStyle(fontSize: 12, color: palette.textFaint),
              ),
            if (notes.isEmpty && _practice.isRecording && _isListening)
              Text(
                l10n.transcriptionListening,
                style: TextStyle(fontSize: 12, color: palette.textFaint),
              )
            else if (notes.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final note in notes)
                    _buildTranscribedNote(note, palette),
                ],
              ),
            if (_practice.isRecording ||
                _intonationHistory.isNotEmpty ||
                _intonationHistory.hasUncertainPitch ||
                _canUseSoloModelScore) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (view, label) in [
                    (_PracticeView.recent, l10n.transcriptionRecentNotes),
                    (_PracticeView.score, l10n.transcriptionScore),
                    (_PracticeView.pianoRoll, l10n.transcriptionPianoRoll),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _practiceView == view,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _practiceView = view),
                    ),
                  FilterChip(
                    label: Text(l10n.transcriptionShowCents),
                    selected: _showTranscriptionCents,
                    onSelected: (show) async {
                      setState(() {
                        _showTranscriptionCents = show;
                        _liveScorePreview = null;
                      });
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool(_prefShowTranscriptionCents, show);
                    },
                  ),
                ],
              ),
              switch (_practiceView) {
                _PracticeView.score => _buildPracticeScore(l10n, palette),
                _PracticeView.pianoRoll => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PracticePianoRoll(
                        key: ValueKey(_practice.takeId),
                        notesBetween: reviewedNotes == null
                            ? _intonationHistory.notesBetween
                            : (start, end) => [
                                  for (final note in reviewedNotes)
                                    if (note.start < end && note.end > start)
                                      note,
                                ],
                        uncertaintyBetween:
                            _intonationHistory.uncertainPitchBetween,
                        durationSamples: _practice.samples,
                        sampleRate: audio.captureSampleRate,
                        inTuneCents: _inTuneCents,
                        showCents: _showTranscriptionCents,
                        onNoteTap: (note) => _showNoteMeasurements([note],
                            scoreNotes: reviewedNotes, replayFromNote: true),
                        replayGeneration: _scoreReplayGeneration,
                        replayPosition: _isReplaying
                            ? () => _practiceReplay.positionSamples
                            : null,
                      ),
                      const SizedBox(height: 8),
                      _buildIntonationLegend(l10n, palette),
                    ],
                  ),
                _PracticeView.recent => _buildTakeNotes(l10n, palette),
              },
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildTakeNotes(AppLocalizations l10n, TunerPalette palette) {
    final notes = _intonationHistory.notes;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 300),
      child: ListView.builder(
        key: ValueKey(('take-notes', _practice.takeId)),
        primary: false,
        reverse: true,
        shrinkWrap: true,
        itemCount: notes.length,
        itemBuilder: (context, index) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: _buildPracticedNote(
              notes[notes.length - 1 - index], l10n, palette),
        ),
      ),
    );
  }

  String _formatTranscriptionCents(AppLocalizations l10n, double cents) {
    final offset = cents.round();
    return l10n.transcriptionCentsValue('${offset > 0 ? '+' : ''}$offset');
  }

  Widget _buildLivePractice(AppLocalizations l10n, TunerPalette palette,
      LivePracticeGuide guide, double meterWidth) {
    final target = guide.target;
    final name = noteNameForMidi(target);
    final fingering = bowedFingering(_practiceFingeringInstrument, target);
    final handPosition = fingering == null
        ? ''
        : fingering.thumb
            ? l10n.practiceThumbPosition
            : _practiceFingeringInstrument == Instrument.doubleBass &&
                    target - fingering.openString == 1
                ? l10n.practiceBassHalfPosition
                : '';
    final hz = guide.hz;
    final cents = hz == null
        ? null
        : TunerEngine.computeCents(
            hz, _practicePitchTable.frequencyForMidi(target));
    final correctNote = guide.heardMidi == target;
    final inTune = correctNote && cents != null && cents.abs() <= _inTuneCents;
    final color = correctNote || cents == null
        ? palette.noteIntonationColor(cents, _inTuneCents)
        : palette.offPitch;
    final reading = cents == null
        ? guide.waitingForPitch
            ? l10n.practiceWaitingForStablePitch
            : l10n.practicePlayTarget(name)
        : correctNote
            ? l10n.practiceTargetReading(
                inTune
                    ? l10n.inTune
                    : cents < 0
                        ? l10n.tooFlat
                        : l10n.tooSharp,
                _formatTranscriptionCents(l10n, cents))
            : l10n.practiceTargetReading(
                l10n.practiceWrongTarget(noteNameForMidi(guide.heardMidi!)),
                cents < 0 ? l10n.tooFlat : l10n.tooSharp,
              );
    final cue = guide.cue;
    Widget buildStaff(ReferenceCue cue) {
      final readings = guide.otherMeasureReadings;
      var score = bowedWrittenScore(cue.score, _practiceFingeringInstrument);
      if (_showTranscriptionCents && readings.isNotEmpty) {
        score = score.copyWith(annotations: [
          ...score.annotations,
          for (final entry in readings.entries)
            Annotation(entry.key, _formatTranscriptionCents(l10n, entry.value),
                placement: AnnotationPlacement.below),
        ]);
      }
      return MultiSystemView(
        score: score,
        staffSpace: 9,
        theme: CrispNotationTheme(
          staffColor: palette.textPrimary,
          noteColor: palette.textPrimary,
        ),
        elementColors: {
          for (final entry in readings.entries)
            entry.key: palette.noteIntonationColor(entry.value, _inTuneCents),
          cue.noteId: color,
        },
        onElementTap: (noteId) => setState(() => guide.selectCue(cue, noteId)),
      );
    }

    return Card(
      color: palette.surfaceStrong,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (cue != null) buildStaff(cue),
            Row(
              children: [
                IconButton(
                  tooltip: l10n.practicePreviousTarget,
                  onPressed: guide.index == 0
                      ? null
                      : () => setState(() => guide.move(-1)),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(l10n.practiceLiveTarget(
                          name, guide.index + 1, guide.notes.length)),
                      if (fingering != null)
                        Text(fingering.finger == 0
                            ? l10n
                                .practiceOpenString(bowedStringName(fingering))
                            : l10n
                                .practiceFingerOnString(
                                    bowedStringName(fingering),
                                    fingering.finger,
                                    name,
                                    handPosition)
                                .trimRight()),
                      Text(reading, style: TextStyle(color: color)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.practiceNextTarget,
                  onPressed: guide.index + 1 == guide.notes.length
                      ? null
                      : () => setState(() => guide.move(1)),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Center(
              child: _buildTuningMeter(l10n, palette, meterWidth, cents,
                  needleColor: color),
            ),
            Center(
              child: FilterChip(
                label: Text(l10n.practiceHoldTarget),
                selected: guide.holdingTarget,
                onSelected: (hold) =>
                    setState(() => guide.setHoldingTarget(hold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<PracticedNote> get _baseScoreNotes => switch (_scoreSource) {
        _PracticeScoreSource.original => _intonationHistory.notes,
        _PracticeScoreSource.assisted => _assistedScoreNotes!,
        _PracticeScoreSource.soloModel => _soloModelScoreNotes!,
        _PracticeScoreSource.trimmedTails => _trimmedTailScoreNotes!,
      };

  List<PracticedNote> get _scoreNotes =>
      _scoreEdits.apply(_baseScoreNotes, _intonationHistory);

  List<PracticedNote> _visibleScoreNotes(List<PracticedNote> notes) => [
        for (final note in notes)
          if (!_excludedScoreNotes.contains(note)) note,
      ];

  bool get _hasWrittenScoreNotes =>
      _scoreNotes.any((note) => !_excludedScoreNotes.contains(note));

  bool get _canUseAssistedScore =>
      _takeSupportsAttackHints &&
      _practice.phase == PracticePhase.review &&
      _finishingTranscription == null &&
      _soloHintHistory.isNotEmpty &&
      _intonationHistory.isNotEmpty;

  bool get _canUseSoloModelScore =>
      _practice.phase == PracticePhase.review &&
      _finishingTranscription == null &&
      (_soloModelTake?.hasData == true || _soloModelScoreNotes != null);

  bool get _canTrimScoreTails =>
      _practice.phase == PracticePhase.review &&
      _finishingTranscription == null &&
      _intonationHistory.isNotEmpty &&
      (_takeTailEvidence?.hasData == true || _trimmedTailScoreNotes != null);

  int get _reviewModelCoveredSamples => _showSoloModelScore
      ? _soloModelCoverage.fold(
          0, (sum, range) => sum + range.end - range.start)
      : _intonationHistory.modelCoveredSamples;

  void _clearScoreReview() {
    _liveScorePreview = null;
    _takeBasicPitchScoreSettings = null;
    _takeSupportsAttackHints = false;
    _soloHintHistory.clear();
    _scoreSource = _PracticeScoreSource.original;
    _assistedScoreNotes = null;
    _soloModelTake = null;
    _soloModelScoreNotes = null;
    _soloModelCoverage = const [];
    _decodingSoloModelScore = null;
    _takeTailEvidence = null;
    _trimmedTailScoreNotes = null;
    _trimmingScoreTails = null;
    _trimmedTailCount = 0;
    _originalScoreEdits.clear();
    _assistedScoreEdits.clear();
    _soloModelScoreEdits.clear();
    _trimmedTailScoreEdits.clear();
  }

  void _selectAssistedScore(bool selected) {
    if (!_canUseAssistedScore || _preparingScore) return;
    _stopSynthesizedReplay();
    setState(() {
      if (selected) {
        _assistedScoreNotes ??= _intonationHistory.measureNoteCenters(
            applyPracticeAttackHints(
                _soloHintHistory.notes, _intonationHistory.notes));
      }
      _scoreSource = selected
          ? _PracticeScoreSource.assisted
          : _PracticeScoreSource.original;
    });
  }

  Future<void> _selectSoloModelScore(bool selected) async {
    if (!_canUseSoloModelScore || _preparingScore) return;
    _stopSynthesizedReplay();
    if (!selected || _soloModelScoreNotes != null) {
      setState(() {
        _scoreSource = selected
            ? _PracticeScoreSource.soloModel
            : _PracticeScoreSource.original;
      });
      return;
    }

    final operation = compute(
        decodePracticeSoloModelTake, (_soloModelTake!, _practice.samples));
    setState(() {
      _decodingSoloModelScore = operation;
    });
    try {
      final score = await operation;
      if (!mounted || _disposed || _decodingSoloModelScore != operation) return;
      setState(() {
        _soloModelScoreNotes =
            _intonationHistory.measureNoteCenters(score.notes);
        _soloModelCoverage = score.coverage;
        _soloModelTake = null;
        _scoreSource = _PracticeScoreSource.soloModel;
      });
    } catch (_) {
      if (!mounted || _disposed || _decodingSoloModelScore != operation) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(AppLocalizations.of(context).practiceSoloModelScoreFailed)));
    } finally {
      if (mounted && !_disposed && _decodingSoloModelScore == operation) {
        setState(() => _decodingSoloModelScore = null);
      }
    }
  }

  Future<void> _selectTrimmedTailScore(bool selected) async {
    if (!_canTrimScoreTails || _preparingScore) return;
    _stopSynthesizedReplay();
    if (!selected || _trimmedTailScoreNotes != null) {
      setState(() {
        _scoreSource = selected
            ? _PracticeScoreSource.trimmedTails
            : _PracticeScoreSource.original;
      });
      return;
    }

    final original = _intonationHistory.notes;
    final operation =
        compute(trimPracticeScoreTails, (_takeTailEvidence!, original));
    setState(() {
      _trimmingScoreTails = operation;
    });
    try {
      final revised = await operation;
      if (!mounted || _disposed || _trimmingScoreTails != operation) return;
      final count = revised.indexed
          .where((pair) => pair.$2.end < original[pair.$1].end)
          .length;
      setState(() {
        _trimmedTailCount = count;
        _trimmedTailScoreNotes = count == 0
            ? original
            : _intonationHistory.measureNoteCenters(revised);
        _takeTailEvidence = null;
        _scoreSource = _PracticeScoreSource.trimmedTails;
      });
    } catch (_) {
      if (!mounted || _disposed || _trimmingScoreTails != operation) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context).practiceTrimTailsFailed)));
    } finally {
      if (mounted && !_disposed && _trimmingScoreTails == operation) {
        setState(() => _trimmingScoreTails = null);
      }
    }
  }

  Widget _buildPracticeScore(AppLocalizations l10n, TunerPalette palette) {
    if (_captureRequested) {
      if (_liveScorePreview == null ||
          _practice.samples - _liveScorePreviewSample >=
              audio.captureSampleRate ~/ 4) {
        _liveScorePreviewSample = _practice.samples;
        _liveScorePreview = engravePracticeScore(
          _intonationHistory.notes,
          tempo: _scoreTempo,
          notation: _scoreNotation,
          showCents: _showTranscriptionCents,
          formatCents: (cents) => _formatTranscriptionCents(l10n, cents),
        );
      }
      final preview = _liveScorePreview!;
      return preview.notesById.isEmpty
          ? Text(l10n.practiceScoreEmpty)
          : PracticeScoreView(
              practice: preview,
              palette: palette,
              inTuneCents: _inTuneCents,
              onNoteTap: (notes) => _showNoteMeasurements(notes),
            );
    }
    final capturedSettings = _practice.phase == PracticePhase.review &&
            _finishingTranscription == null &&
            !_showAssistedScore &&
            !_showSoloModelScore
        ? _takeBasicPitchScoreSettings
        : null;
    final notes = _scoreNotes;
    final visibleNotes = _visibleScoreNotes(notes);
    final canSuggest = _practice.phase == PracticePhase.review &&
        !_takeHasReference &&
        _finishingTranscription == null;
    final suggestedKey =
        canSuggest ? suggestPracticeKeySignature(visibleNotes) : null;
    final meterEvidence = canSuggest
        ? PracticeMeterEvidence(_intonationHistory.pitchTrace.frames).suggest(
            visibleNotes,
            origin: notes.firstOrNull?.start ?? 0,
            tempo: _scoreTempo)
        : null;
    final suggestedMeter = meterEvidence == null
        ? null
        : TimeSignature(meterEvidence.beats, meterEvidence.beatUnit);
    final practice = engravePracticeScore(
      notes,
      tempo: _scoreTempo,
      notation: _scoreNotation,
      excludedNotes: _excludedScoreNotes,
      showCents: _showTranscriptionCents,
      formatCents: (cents) => _formatTranscriptionCents(l10n, cents),
    );
    Widget control<T>(String label, T? value, List<DropdownMenuItem<T>> items,
        ValueChanged<T?> onChanged) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: palette.textSecondary)),
          Semantics(
            label: label,
            child: DropdownButton<T>(
              value: value,
              onChanged: onChanged,
              items: items,
            ),
          ),
        ],
      );
    }

    String clefName(Clef clef) => switch (clef) {
          Clef.bass => l10n.practiceClefBass,
          Clef.tenor => l10n.practiceClefTenor,
          Clef.alto => l10n.practiceClefAlto,
          _ => l10n.practiceClefTreble,
        };
    final notation = _scoreNotation;
    void chooseMeter(TimeSignature? meter) {
      if (meter == null) return;
      setState(() => _scoreNotation = PracticeNotation(
          meter: meter, clef: notation.clef, fifths: notation.fifths));
    }

    String keyName(int fifths) => fifths == 0
        ? l10n.practiceKeyNoAccidentals
        : '${fifths.abs()} ${fifths < 0 ? '♭' : '♯'}';
    void chooseKey(int? fifths) {
      if (fifths == null) return;
      setState(() => _scoreNotation = PracticeNotation(
          meter: notation.meter, clef: notation.clef, fifths: fifths));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_canUseAssistedScore || _canUseSoloModelScore || _canTrimScoreTails)
          Wrap(
            spacing: 8,
            children: [
              if (_canUseAssistedScore)
                FilterChip(
                  label: Text(l10n.practiceAssistedScore),
                  selected: _showAssistedScore,
                  onSelected: _preparingScore ? null : _selectAssistedScore,
                ),
              if (_canUseSoloModelScore)
                FilterChip(
                  label: Text(_decodingSoloModelScore == null
                      ? l10n.practiceSoloModelScore
                      : l10n.practiceSoloModelScorePreparing),
                  selected: _showSoloModelScore,
                  onSelected: _preparingScore ? null : _selectSoloModelScore,
                ),
              if (_canTrimScoreTails)
                FilterChip(
                  label: Text(_trimmingScoreTails == null
                      ? l10n.practiceTrimmedTails
                      : l10n.practiceTrimTailsPreparing),
                  selected: _scoreSource == _PracticeScoreSource.trimmedTails,
                  onSelected: _preparingScore ? null : _selectTrimmedTailScore,
                ),
            ],
          ),
        if (capturedSettings case final settings?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              l10n.practiceBasicPitchScoreSettings(
                _basicPitchOverlapLabel(l10n, settings.overlapTrimming),
                settings.assistAttacks ? 'on' : 'off',
              ),
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
        if (_scoreSource == _PracticeScoreSource.trimmedTails)
          Text(l10n.practiceTrimmedTailCount(_trimmedTailCount),
              style: TextStyle(fontSize: 12, color: palette.textSecondary)),
        Wrap(
          spacing: 16,
          children: [
            control<int>(
                l10n.transcriptionScoreGrid,
                _scoreTempo,
                [
                  for (var bpm = 40; bpm <= 220; bpm += 5)
                    DropdownMenuItem(
                      value: bpm,
                      child: Text(l10n.transcriptionScoreBpm(bpm)),
                    ),
                ],
                (value) => setState(() => _scoreTempo = value!)),
            control<TimeSignature>(
                l10n.practiceScoreMeter,
                notation.meter,
                [
                  for (final meter in practiceMeters)
                    DropdownMenuItem(
                      value: meter,
                      child: Text('${meter.beats}/${meter.beatUnit}'),
                    ),
                ],
                chooseMeter),
            control<Clef>(l10n.practiceScoreClef, notation.clef, [
              DropdownMenuItem(child: Text(l10n.practiceClefAutomatic)),
              for (final clef in practiceClefs)
                DropdownMenuItem(value: clef, child: Text(clefName(clef))),
            ], (value) {
              setState(() => _scoreNotation = PracticeNotation(
                  meter: notation.meter, clef: value, fifths: notation.fifths));
            }),
            control<int>(
                l10n.practiceScoreKey,
                notation.fifths,
                [
                  for (var fifths = -7; fifths <= 7; fifths++)
                    DropdownMenuItem(
                      value: fifths,
                      child: Text(keyName(fifths)),
                    ),
                ],
                chooseKey),
          ],
        ),
        if ((suggestedKey != null && suggestedKey != notation.fifths) ||
            (suggestedMeter != null && suggestedMeter != notation.meter))
          Wrap(
            spacing: 8,
            children: [
              if (suggestedKey != null && suggestedKey != notation.fifths)
                TextButton(
                  onPressed: () => chooseKey(suggestedKey),
                  child:
                      Text(l10n.practiceUseSuggestedKey(keyName(suggestedKey))),
                ),
              if (suggestedMeter != null && suggestedMeter != notation.meter)
                TextButton(
                  onPressed: () => chooseMeter(suggestedMeter),
                  child: Text(l10n.practiceUseSuggestedMeter(
                      '${suggestedMeter.beats}/${suggestedMeter.beatUnit}')),
                ),
            ],
          ),
        if (_scoreEdits.canUndo)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _isReplaying ? null : () => setState(_scoreEdits.undo),
              child: Text(l10n.practiceUndoScoreEdit),
            ),
          ),
        if (practice.notesById.isEmpty)
          Text(l10n.practiceScoreEmpty)
        else
          PracticeScoreView(
            practice: practice,
            palette: palette,
            inTuneCents: _inTuneCents,
            onNoteTap: (notes) => _showNoteMeasurements(notes, editScore: true),
          ),
        const SizedBox(height: 8),
        _buildIntonationLegend(l10n, palette),
      ],
    );
  }

  Widget _buildIntonationLegend(AppLocalizations l10n, TunerPalette palette) =>
      Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          for (final (label, color) in [
            (l10n.inTune, palette.inTune),
            (l10n.tooFlat, palette.tone),
            (l10n.tooSharp, palette.offPitch),
            (l10n.transcriptionUnmeasured, palette.textSecondary),
          ])
            Text(label, style: TextStyle(color: color, fontSize: 11)),
        ],
      );

  Future<void> _showNoteMeasurements(List<PracticedNote> notes,
      {bool editScore = false,
      List<PracticedNote>? scoreNotes,
      bool replayFromNote = false}) async {
    final l10n = AppLocalizations.of(context);
    final take = _practice.takeId;
    final canEdit = editScore &&
        _practice.phase == PracticePhase.review &&
        !_isReplaying &&
        _finishingTranscription == null;
    final canReplay = (editScore || replayFromNote) &&
        !_captureRequested &&
        _practice.phase == PracticePhase.review &&
        _finishingTranscription == null &&
        !_preparingScore;
    final decimal = NumberFormat.decimalPatternDigits(
        locale: l10n.localeName, decimalDigits: 1);
    final percent = NumberFormat.percentPattern(l10n.localeName);
    final tolerance = _inTuneCents;
    String cents(double value, {bool signed = false}) {
      final display = value.abs() < 0.05 ? 0.0 : value;
      final sign = signed && display > 0 ? '+' : '';
      return l10n.transcriptionCentsValue('$sign${decimal.format(display)}');
    }

    final content = <Widget>[];
    final edits = _scoreEdits;
    final recording = _takeRecording;
    final visibleScore =
        scoreNotes ?? (editScore ? _visibleScoreNotes(_scoreNotes) : null);
    for (final note in notes) {
      final review = _intonationHistory.review(note,
          hopSamples: analysisHopSamples,
          tolerance: tolerance.toDouble(),
          scoreNotes: visibleScore);
      final metrics = review.measurements;
      final stableAfter = metrics?.stableAfterSeconds;
      final target = _practicePitchTable.frequencyForMidi(note.midi);
      content.add(ListTile(
        title: Text(note.name),
        dense: true,
        leading: canReplay
            ? Builder(
                builder: (sheetContext) => IconButton(
                  icon: const Icon(Icons.play_arrow),
                  tooltip: l10n.practicePlayFromNote(note.name),
                  onPressed: () => _playFromNote(sheetContext, note,
                      take: take, edits: edits),
                ),
              )
            : null,
        trailing: canEdit
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: l10n.practiceCorrectScorePitch(note.name),
                    onPressed: () =>
                        Navigator.of(context).pop((note, _ScoreNoteEdit.pitch)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.timelapse_outlined),
                    tooltip: l10n.practiceCorrectScoreDuration(note.name),
                    onPressed: () => Navigator.of(context)
                        .pop((note, _ScoreNoteEdit.duration)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: l10n.practiceRemoveScoreNote(note.name),
                    onPressed: () {
                      if (_practice.takeId != take) return;
                      setState(() => edits.remove(note));
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              )
            : null,
      ));
      if (canReplay &&
          _practiceAudioOutput != null &&
          (recording?.containsSample(note.start) ?? false)) {
        content.add(Align(
          alignment: AlignmentDirectional.centerStart,
          child: Builder(
            builder: (sheetContext) => TextButton.icon(
              icon: const Icon(Icons.headphones),
              label: Text(l10n.practicePlayOriginalFromNote(note.name)),
              onPressed: () => _playFromNote(sheetContext, note,
                  take: take, edits: edits, original: true),
            ),
          ),
        ));
      }
      if (metrics != null) {
        content.add(PracticePitchContour(
          points: review.contour,
          start: note.start,
          end: note.end,
          hopSamples: analysisHopSamples,
          windowSamples: review.windowSamples,
          tolerance: tolerance,
          title: l10n.noteMetricsContour,
          durationLabel: l10n.noteMetricsSeconds(decimal
              .format((note.end - note.start) / audio.captureSampleRate)),
        ));
      }
      final metricsRows = [
        (l10n.noteMetricsTarget, '${decimal.format(target)} Hz'),
        if (metrics != null) ...[
          (l10n.noteMetricsCenter, cents(metrics.centerCents, signed: true)),
          (l10n.noteMetricsSpread, cents(metrics.spreadCents)),
          (
            l10n.noteMetricsInRange(tolerance),
            percent.format(metrics.inTuneFraction),
          ),
          (
            l10n.noteMetricsMeasured,
            l10n.noteMetricsSeconds(decimal.format(metrics.measuredSeconds)),
          ),
          (
            l10n.noteMetricsStable,
            stableAfter == null
                ? l10n.noteMetricsNoStable
                : l10n.noteMetricsSeconds(decimal.format(stableAfter)),
          ),
          if (metrics.driftCents case final drift?)
            (l10n.noteMetricsDrift, cents(drift, signed: true)),
          if (metrics.vibrato case final vibrato?)
            (
              l10n.noteMetricsVibrato,
              '${decimal.format(vibrato.rateHz)} Hz · ${cents(vibrato.widthCents)}',
            ),
        ],
      ];
      for (final (label, value) in metricsRows) {
        content.add(
            ListTile(dense: true, title: Text(label), trailing: Text(value)));
      }
      if (metrics == null) {
        content.add(ListTile(
          title: Text(l10n.transcriptionUnmeasured),
          subtitle: Text(l10n.noteMetricsNeedIsolated),
        ));
      }
    }
    final correction =
        await showModalBottomSheet<(PracticedNote, _ScoreNoteEdit)>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.8,
        child: ListView(
          children: [
            ListTile(
              title: Text(l10n.noteMetricsTitle,
                  style: Theme.of(context).textTheme.titleLarge),
              trailing: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            ...content,
          ],
        ),
      ),
    );
    if (correction != null && mounted && _practice.takeId == take) {
      final (note, kind) = correction;
      await _correctScoreNote(note, kind, take, edits);
    }
  }

  Future<void> _correctScoreNote(PracticedNote note, _ScoreNoteEdit kind,
      int take, PracticeScoreEdits edits) async {
    final revised = switch (kind) {
      _ScoreNoteEdit.pitch => await _pickScorePitch(note),
      _ScoreNoteEdit.duration => await _pickScoreDuration(note),
    };
    if (revised == null ||
        !mounted ||
        _practice.takeId != take ||
        _practice.phase != PracticePhase.review ||
        _isReplaying ||
        _scoreEdits != edits) {
      return;
    }
    setState(() => edits.correct(note, revised));
  }

  Future<PracticedNote?> _pickScorePitch(PracticedNote note) async {
    final l10n = AppLocalizations.of(context);
    final pitch = await _pickScoreValue(
        title: l10n.practiceCorrectScorePitch(note.name),
        current: note.midi.clamp(0, 127),
        choices: {
          for (var pitch = 0; pitch <= 127; pitch++)
            pitch: noteNameForMidi(pitch),
        });
    return pitch == null
        ? null
        : PracticedNote(pitch, note.program, note.start, note.end, null, 0,
            velocity: note.velocity);
  }

  Future<PracticedNote?> _pickScoreDuration(PracticedNote note) async {
    final l10n = AppLocalizations.of(context);
    final notes = _scoreNotes;
    final grid =
        PracticeScoreGrid(origin: notes.first.start, tempo: _scoreTempo);
    final start = grid.step(note.start);
    final end = grid.endStep(note);
    final current = end - start;
    final following = notes
        .where((other) =>
            other.midi == note.midi &&
            other.start > note.start &&
            !_excludedScoreNotes.contains(other))
        .firstOrNull;
    // Keep a following same-pitch attack distinct, including on export.
    final lastEnd =
        following == null ? null : math.max(note.end, following.start);
    final limit =
        lastEnd == null ? null : math.max(end, grid.step(lastEnd)) - start;
    String durationName(int steps) => switch (steps) {
          1 => l10n.practiceLengthSixteenth,
          2 => l10n.practiceLengthEighth,
          3 => l10n.practiceLengthDottedEighth,
          4 => l10n.practiceLengthQuarter,
          6 => l10n.practiceLengthDottedQuarter,
          8 => l10n.practiceLengthHalf,
          12 => l10n.practiceLengthDottedHalf,
          16 => l10n.practiceLengthWhole,
          _ => l10n.practiceLengthCurrent,
        };
    final choices = {
      for (final steps in practiceScoreDurationSteps)
        if (limit == null || steps <= limit) steps: durationName(steps),
    };
    choices.putIfAbsent(current, () => l10n.practiceLengthCurrent);
    final length = await _pickScoreValue(
        title: l10n.practiceCorrectScoreDuration(note.name),
        current: current,
        choices: choices);
    if (length == null) return null;
    final newEnd = grid.sampleAt(start + length);
    return PracticedNote(note.midi, note.program, note.start,
        lastEnd == null ? newEnd : math.min(newEnd, lastEnd), null, 0,
        velocity: note.velocity, attack: note.attack);
  }

  Future<int?> _pickScoreValue({
    required String title,
    required int current,
    required Map<int, String> choices,
  }) {
    var selected = current;
    return showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: DropdownButton<int>(
            value: selected,
            isExpanded: true,
            items: [
              for (final choice in choices.entries)
                DropdownMenuItem(
                  value: choice.key,
                  child: Text(choice.value),
                ),
            ],
            onChanged: (value) {
              if (value != null) update(() => selected = value);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: selected == current
                  ? null
                  : () => Navigator.pop(context, selected),
              child: Text(AppLocalizations.of(context).done),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPracticedNote(
      PracticedNote note, AppLocalizations l10n, TunerPalette palette) {
    final cents = note.cents;
    final status = cents == null ? null : _pitchStatus(cents);
    final color = switch (status) {
      TunerStatus.inTune => palette.inTune,
      TunerStatus.flat || TunerStatus.sharp => palette.offPitch,
      _ => palette.textSecondary,
    };
    final value = cents == null ? null : _formatTranscriptionCents(l10n, cents);
    final description = switch (status) {
      TunerStatus.inTune => l10n.inTune,
      TunerStatus.flat => l10n.tooFlat,
      TunerStatus.sharp => l10n.tooSharp,
      _ => l10n.transcriptionUnmeasured,
    };
    final tooltip =
        [note.name, description, if (value != null) value].join(' · ');
    final error = ((cents?.abs() ?? 0) - _inTuneCents).clamp(0, 25);
    final fill = switch (status) {
      TunerStatus.inTune => 0.1,
      TunerStatus.flat || TunerStatus.sharp => 0.08 + 0.008 * error,
      _ => 0.0,
    };
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () => _showNoteMeasurements([note]),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
                color.withValues(alpha: fill), palette.surfaceStrong),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: color),
          ),
          child: Text(
            [note.name, if (_showTranscriptionCents && value != null) value]
                .join('  '),
            style: TextStyle(
                color: palette.textPrimary, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _buildTranscribedNote(TranscribedNote note, TunerPalette palette) {
    // Opacity carries the model's confidence rather than a number: the
    // useful distinction on a glance is "sure" against "maybe", and a
    // percentage invites a precision the model does not have.
    final confidence = note.strength.clamp(0.4, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.surfaceStrong,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: note.onset >= 0.5 ? palette.accent : palette.outline,
          width: note.onset >= 0.5 ? 1.5 : 1,
        ),
      ),
      child: Text(
        note.name,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: palette.textPrimary.withValues(alpha: confidence),
        ),
      ),
    );
  }

  Widget _buildVisualizationCard(String label, CustomPainter painter,
      AppLocalizations l10n, TunerPalette palette,
      {required double height}) {
    return Semantics(
      label: l10n.visualizationLabel(label),
      excludeSemantics: true,
      child: Column(
        children: [
          Text(label,
              style: TextStyle(color: palette.textSecondary, fontSize: 12)),
          const SizedBox(height: 4),
          Container(
            height: height,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.outline),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox.expand(
                child: CustomPaint(painter: painter),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(TunerPalette palette) {
    switch (_status) {
      case TunerStatus.inTune:
        return palette.inTune;
      case TunerStatus.idle:
      case TunerStatus.listening:
        return palette.textSecondary;
      case TunerStatus.playing:
        return palette.tone;
      case TunerStatus.sharp:
      case TunerStatus.flat:
      case TunerStatus.permissionDenied:
        return palette.offPitch;
    }
  }

  TunerStatus _pitchStatus(double cents) =>
      _statusFromTuning(classifyTuning(cents, inTuneCents: _inTuneCents));

  void _setInTuneCents(int cents) {
    setState(() {
      _inTuneCents = cents;
      final result = _engine.lastResult;
      if (result != null &&
          (_status == TunerStatus.inTune ||
              _status == TunerStatus.sharp ||
              _status == TunerStatus.flat)) {
        _status = _pitchStatus(result.cents);
      }
    });
  }

  Widget _buildTuningMeter(
      AppLocalizations l10n, TunerPalette palette, double width, double? cents,
      {Color? needleColor}) {
    final clampedCents = (cents ?? 0).clamp(-50.0, 50.0);
    final meterPosition = clampedCents / 50.0;
    final travel = math.max(0.0, width / 2 - 20);
    final offset = meterPosition * travel;
    final statusColor = needleColor ?? _statusColor(palette);

    return Semantics(
      label: cents == null
          ? null
          : l10n.tuningMeterLabel(clampedCents.toStringAsFixed(0)),
      value:
          cents == null ? null : '${(meterPosition * 100).toStringAsFixed(0)}%',
      child: Container(
        width: width,
        height: 40,
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border.all(color: palette.outline, width: 2),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: travel * _inTuneCents / 50,
              height: 36,
              color: palette.inTune.withValues(alpha: 0.23),
            ),
            Container(width: 3, height: 40, color: palette.outline),
            if (cents != null)
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: EdgeInsets.only(
                  left: math.max(0.0, offset),
                  right: math.max(0.0, -offset),
                ),
                width: 6,
                height: 40,
                decoration: BoxDecoration(
                  color: statusColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// One chip per open string.
  ///
  /// A [Wrap] rather than a [Row]: a seven-string guitar or a five-string
  /// banjo does not fit across a phone in one line, and `spaceEvenly` would
  /// simply overflow.
  Widget _buildStringIndicators(
      AppLocalizations l10n, TunerPalette palette, String currentNote) {
    final strings = _engine.currentTuningStrings;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 8,
      children: strings.map((stringNote) {
        final bool isCurrentNote = currentNote == stringNote;
        final bool isInTune = isCurrentNote && _status == TunerStatus.inTune;
        final bool isPlayingThisTone = _currentlyPlayingNote == stringNote;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isCurrentNote ? palette.accent : palette.outline,
                  width: 2,
                ),
              ),
              child: Text(
                TunerEngine.stripOctave(stringNote),
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: palette.textPrimary),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isInTune
                    ? palette.inTune
                    : (isCurrentNote ? palette.offPitch : palette.outline),
              ),
            ),
            Semantics(
              button: true,
              label: isPlayingThisTone
                  ? l10n.stopReferenceTone(TunerEngine.stripOctave(stringNote))
                  : l10n.playReferenceTone(TunerEngine.stripOctave(stringNote)),
              child: IconButton(
                icon: Icon(
                    isPlayingThisTone
                        ? Icons.stop_circle
                        : Icons.play_circle_outline,
                    size: 24),
                color: isPlayingThisTone ? palette.tone : palette.textSecondary,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 44, height: 44),
                // Two strings of a tuning can carry the same note (open C on a
                // banjo, the octave pairs a 12-string implies) — keying the
                // tone by name alone would light both.
                onPressed: () => _toggleToneGenerator(stringNote),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  InputDecoration _fieldDecoration(TunerPalette palette, {Widget? prefixIcon}) {
    return InputDecoration(
      constraints: const BoxConstraints(minHeight: 48),
      filled: true,
      fillColor: palette.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: palette.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: palette.outline),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      prefixIcon: prefixIcon,
      prefixIconConstraints:
          prefixIcon == null ? null : const BoxConstraints(minWidth: 28),
    );
  }

  Widget _buildSettings(AppLocalizations l10n, TunerPalette palette) {
    final isActionDisabled = _settingsBusy;
    final tunings = tuningsFor(_engine.selectedInstrument);
    final textStyle = TextStyle(fontSize: 14, color: palette.textPrimary);
    final referenceActionStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      textStyle: const TextStyle(fontSize: 12),
    );

    Widget field(String label, Widget child) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text(label,
                style: TextStyle(color: palette.textSecondary, fontSize: 12)),
            Semantics(label: label, child: child),
          ],
        );

    Widget section(String title, List<Widget> children) => Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Semantics(
                header: true,
                child: Text(title,
                    style: textStyle.copyWith(fontWeight: FontWeight.w600)),
              ),
              ...children,
            ],
          ),
        );

    final tuning = section(l10n.settingsTuner, [
      field(
          l10n.inTuneRange,
          DropdownButtonFormField<int>(
            initialValue: _inTuneCents,
            isDense: true,
            isExpanded: true,
            decoration: _fieldDecoration(palette),
            dropdownColor: palette.surfaceStrong,
            items: [
              for (final cents in _inTuneRanges)
                DropdownMenuItem(
                  value: cents,
                  child: Text('±$cents¢', style: textStyle),
                ),
            ],
            onChanged: _resettingSettings
                ? null
                : (cents) async {
                    if (cents == null) return;
                    _setInTuneCents(cents);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setInt(_prefInTuneCents, cents);
                  },
          )),

      // Instrument
      field(
        l10n.instrumentLabel,
        DropdownButtonFormField<Instrument>(
          initialValue: _engine.selectedInstrument,
          isDense: true,
          isExpanded: true,
          decoration: _fieldDecoration(palette),
          dropdownColor: palette.surfaceStrong,
          onChanged: isActionDisabled
              ? null
              : (Instrument? newValue) {
                  if (newValue != null) {
                    _engine.selectedInstrument = newValue;
                    _savePreferences();
                  }
                },
          items: Instrument.values.map((value) {
            return DropdownMenuItem<Instrument>(
              value: value,
              child: Text(instrumentName(l10n, value), style: textStyle),
            );
          }).toList(),
        ),
      ),

      // Tuning, including the user's own
      field(
        l10n.tuningLabel,
        DropdownButtonFormField<String>(
          key: ValueKey(_engine.selectedInstrument),
          initialValue: _engine.tuningId,
          isDense: true,
          isExpanded: true,
          decoration: _fieldDecoration(palette),
          dropdownColor: palette.surfaceStrong,
          onChanged: isActionDisabled
              ? null
              : (String? newValue) {
                  if (newValue == null) return;
                  _engine.tuningId = newValue;
                  _savePreferences();
                  if (newValue == customTuningId) _openCustomTuningEditor();
                },
          items: [
            ...tunings.map((tuning) => DropdownMenuItem<String>(
                  value: tuning.id,
                  child: Text(
                    '${tuningName(l10n, tuning.id)} · '
                    '${tuning.strings.map(TunerEngine.stripOctave).join(' ')}',
                    style: textStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
                )),
            DropdownMenuItem<String>(
              value: customTuningId,
              child: Text(tuningName(l10n, customTuningId), style: textStyle),
            ),
          ],
        ),
      ),
      if (_engine.tuningId == customTuningId) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: isActionDisabled ? null : _openCustomTuningEditor,
            icon: const Icon(Icons.tune, size: 16),
            label: Text(l10n.editCustomTuning,
                style: TextStyle(fontSize: 12, color: palette.accent)),
            style: TextButton.styleFrom(
              foregroundColor: palette.accent,
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
          ),
        ),
      ],

      // Temperament
      field(
        l10n.temperamentLabel,
        DropdownButtonFormField<Temperament>(
          initialValue: _engine.temperament,
          isDense: true,
          isExpanded: true,
          decoration: _fieldDecoration(palette),
          dropdownColor: palette.surfaceStrong,
          onChanged: isActionDisabled
              ? null
              : (Temperament? newValue) {
                  if (newValue != null) {
                    _engine.temperament = newValue;
                    _savePreferences();
                  }
                },
          items: Temperament.values.map((value) {
            return DropdownMenuItem<Temperament>(
              value: value,
              child: Text(temperamentName(l10n, value),
                  style: textStyle, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
        ),
      ),

      // The key only means anything for an unequal temperament — in equal
      // temperament every key is identical by construction, so offering
      // the choice there would imply a difference that does not exist.
      if (!_engine.temperamentTable.isEqual) ...[
        field(
          l10n.temperamentKey,
          DropdownButtonFormField<int>(
            initialValue: _engine.temperamentRoot,
            isDense: true,
            isExpanded: true,
            decoration: _fieldDecoration(palette),
            dropdownColor: palette.surfaceStrong,
            onChanged: isActionDisabled
                ? null
                : (int? newValue) {
                    if (newValue != null) {
                      _engine.temperamentRoot = newValue;
                      _savePreferences();
                    }
                  },
            items: List.generate(12, (pitchClass) {
              return DropdownMenuItem<int>(
                value: pitchClass,
                child: Text(
                    '${l10n.temperamentKey}: ${pitchClassNames[pitchClass]}',
                    style: textStyle),
              );
            }),
          ),
        ),
      ],
    ]);

    final reference = section(l10n.settingsReferenceSound, [
      Row(
        spacing: 8,
        children: [
          Semantics(
            label: l10n.a4ReferenceFrequency,
            value: l10n.hertzValue(_engine.a4Frequency.toStringAsFixed(1)),
            child: Text(l10n.a4Label(_engine.a4Frequency.toStringAsFixed(1)),
                style: TextStyle(color: palette.textPrimary, fontSize: 13)),
          ),
          Expanded(
              child: SliderTheme(
            data: SliderThemeData(
              activeTrackColor: palette.accent,
              inactiveTrackColor: palette.outline,
              thumbColor: palette.accent,
              trackHeight: 2,
            ),
            child: Slider(
              value: _engine.a4Frequency,
              min: 415,
              max: 465,
              divisions: 500,
              onChanged: isActionDisabled
                  ? null
                  : (value) {
                      _engine.a4Frequency = value;
                      _savePreferences();
                    },
            ),
          )),
        ],
      ),
      field(
          l10n.referenceTone,
          DropdownButtonFormField<String>(
            key:
                ValueKey((_referenceInstrumentName, _usingReferenceInstrument)),
            initialValue:
                _usingReferenceInstrument ? 'instrument' : _referenceTone.name,
            isDense: true,
            isExpanded: true,
            decoration: _fieldDecoration(palette),
            dropdownColor: palette.surfaceStrong,
            items: [
              for (final tone in ReferenceTone.values)
                DropdownMenuItem(
                  value: tone.name,
                  child: Text(
                    switch (tone) {
                      ReferenceTone.sine => l10n.referenceToneSine,
                      ReferenceTone.triangle => l10n.referenceToneTriangle,
                      ReferenceTone.organ => l10n.referenceToneOrgan,
                    },
                    style: textStyle,
                  ),
                ),
              if (_referenceInstrumentName case final name?)
                DropdownMenuItem(
                  value: 'instrument',
                  child:
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: isActionDisabled || _loadingReferenceInstrument
                ? null
                : (id) {
                    if (id == null) return;
                    setState(() {
                      _usingReferenceInstrument = id == 'instrument';
                      if (!_usingReferenceInstrument) {
                        _referenceTone = ReferenceTone.values.byName(id);
                      }
                      _updateReferenceOutput();
                    });
                    unawaited(_savePreferences());
                  },
          )),
      if (_usingReferenceInstrument && _referencePresets.isNotEmpty)
        field(
            l10n.referenceSoundFontPreset,
            LayoutBuilder(
              builder: (context, constraints) => DropdownMenu<int>(
                key: ObjectKey(_referenceSoundFont),
                width: constraints.maxWidth,
                enabled: !isActionDisabled && !_loadingReferenceInstrument,
                enableFilter: true,
                requestFocusOnTap: true,
                initialSelection: _referencePreset,
                inputDecorationTheme: InputDecorationTheme(
                  filled: true,
                  fillColor: palette.surface,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                dropdownMenuEntries: [
                  for (final (index, label) in _referencePresets.indexed)
                    DropdownMenuEntry(value: index, label: label),
                ],
                onSelected: (index) {
                  if (index == null) return;
                  setState(() {
                    _referencePreset = index;
                    _updateReferenceOutput();
                  });
                },
              ),
            )),
      if (_usingReferenceInstrument && _referenceWave != null)
        field(
            l10n.referenceSampleRoot,
            DropdownButtonFormField<int>(
              key: ObjectKey(_referenceWave),
              initialValue: _referenceRoot,
              isExpanded: true,
              decoration: _fieldDecoration(palette),
              items: [
                for (var midi = 0; midi < 128; midi++)
                  DropdownMenuItem(
                      value: midi, child: Text(noteNameForMidi(midi))),
              ],
              onChanged: isActionDisabled || _loadingReferenceInstrument
                  ? null
                  : (midi) {
                      if (midi == null) return;
                      setState(() {
                        _referenceRoot = midi;
                        _updateReferenceOutput();
                      });
                    },
            )),
      Wrap(
        spacing: 4,
        children: [
          TextButton(
            style: referenceActionStyle,
            onPressed: isActionDisabled || _loadingReferenceInstrument
                ? null
                : _importReferenceInstrument,
            child: Text(l10n.referenceLoadInstrument),
          ),
          TextButton(
            style: referenceActionStyle,
            onPressed: isActionDisabled || _loadingReferenceInstrument
                ? null
                : _loadBuiltInReferenceBank,
            child: Text(l10n.referenceLoadBuiltInBank),
          ),
          TextButton(
            style: referenceActionStyle,
            onPressed: _captureRequested ||
                    _isReplaying ||
                    _resettingSettings ||
                    _loadingReferenceInstrument
                ? null
                : () => _toggleToneGenerator('A4'),
            child: Text(_currentlyPlayingNote == 'A4'
                ? l10n.referenceStopPreview
                : l10n.referencePreview),
          ),
        ],
      ),
      if (_loadingReferenceInstrument) Text(l10n.referenceLoadingInstrument),
    ]);

    final detection = section(l10n.settingsPitchDetection, [
      // Which detector runs. YIN is the default and is what every number
      // in bench/REPORT.md describes; MPM answers on more frames and is
      // wrong on more of them, which on a quiet instrument is sometimes
      // the trade a player wants.
      // pYIN + note model holds a sustained note better and answers about
      // 30 ms later (bench/REPORT.md §39); an option, not the default.
      field(
        l10n.detectorLabel,
        DropdownButtonFormField<DetectorKind>(
          initialValue: _engine.detectorKind,
          isDense: true,
          isExpanded: true,
          decoration: _fieldDecoration(
            palette,
            prefixIcon:
                Icon(Icons.graphic_eq, size: 16, color: palette.textFaint),
          ),
          dropdownColor: palette.surfaceStrong,
          onChanged: isActionDisabled
              ? null
              : (DetectorKind? newValue) {
                  if (newValue != null) {
                    setState(() => _selectDetector(newValue));
                    _savePreferences();
                  }
                },
          items: DetectorKind.values.map((value) {
            return DropdownMenuItem<DetectorKind>(
              value: value,
              child: Text(detectorName(l10n, value),
                  style: textStyle, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
        ),
      ),

      // The one refinement in bench/REPORT.md that improves the tuner
      // without a trade (§38): re-scanning the lag neighbourhood around
      // what the detector chose. Labelled for what a player notices — a
      // steadier, more precise needle — rather than by algorithm.
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.refinementLabel,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.textSecondary)),
                Text(l10n.refinementDescription,
                    style: TextStyle(fontSize: 11, color: palette.textFaint)),
              ],
            ),
          ),
          Semantics(
            label: l10n.refinementLabel,
            child: Switch(
              value: _engine.pitchRefinement,
              onChanged: isActionDisabled
                  ? null
                  : (value) {
                      setState(() => _engine.pitchRefinement = value);
                      _savePreferences();
                    },
            ),
          ),
        ],
      ),
    ]);

    final transcription = section(l10n.transcriptionTitle, [
      // Which model the note-transcription mode runs. Selection used to
      // be by environment variable only; the variable still wins (see
      // the precedence comment at the top of this class), and when it
      // has been set this picker says so rather than pretending.
      field(
        l10n.transcriptionModelLabel,
        DropdownButtonFormField<String>(
          key: ValueKey(_modelPickerGeneration),
          initialValue: _transcriptionModel == null ||
                  _availableModels.contains(_transcriptionModel)
              ? _transcriptionChoice
              : null,
          isDense: true,
          isExpanded: true,
          itemHeight: 64,
          decoration: _fieldDecoration(
            palette,
            prefixIcon: Icon(Icons.piano, size: 16, color: palette.textFaint),
          ),
          dropdownColor: palette.surfaceStrong,
          selectedItemBuilder: (context) => [
            Text(l10n.transcriptionModelSolo,
                style: textStyle, overflow: TextOverflow.ellipsis),
            Text(l10n.transcriptionModelHumming,
                style: textStyle, overflow: TextOverflow.ellipsis),
            if (TranscriptionService.isSupported)
              Text(l10n.transcriptionModelBuiltIn,
                  style: textStyle, overflow: TextOverflow.ellipsis),
            for (final model in _availableModels)
              Text(model.displayName,
                  style: textStyle, overflow: TextOverflow.ellipsis),
          ],
          onChanged: (isActionDisabled ||
                  _transcriptionFromEnv ||
                  _downloadingModel != null)
              ? null
              : (id) => _selectTranscriptionModel(
                    _availableModels.firstWhereOrNull((m) => m.id == id),
                    solo: id == MonophonicTranscription.id ||
                        id == MonophonicTranscription.hummingId,
                    humming: id == MonophonicTranscription.hummingId,
                  ),
          items: [
            DropdownMenuItem(
              value: MonophonicTranscription.id,
              child: _modelMenuEntry(
                palette,
                l10n.transcriptionModelSolo,
                l10n.transcriptionModelAboutSolo,
              ),
            ),
            DropdownMenuItem(
              value: MonophonicTranscription.hummingId,
              child: _modelMenuEntry(
                palette,
                l10n.transcriptionModelHumming,
                l10n.transcriptionModelAboutHumming,
              ),
            ),
            if (TranscriptionService.isSupported)
              DropdownMenuItem(
                value: _kDartRuntimeId,
                child: _modelMenuEntry(
                  palette,
                  l10n.transcriptionModelBuiltIn,
                  l10n.transcriptionModelAboutBuiltIn,
                ),
              ),
            for (final model in _availableModels)
              DropdownMenuItem(
                value: model.id,
                child: _modelMenuEntry(
                  palette,
                  '${model.displayName} · '
                  '${_downloadedModels.contains(model) ? l10n.transcriptionModelOnDevice : l10n.transcriptionModelDownloadSize(
                      model.downloadMiB.toStringAsFixed(1),
                    )}',
                  transcriptionModelNotes(l10n, model).about,
                ),
              ),
          ],
        ),
      ),
      // Everything worth saying under the picker, in the order it
      // becomes true. The sizes are downloads and the speeds were
      // measured on a desktop CPU; both are said rather than implied.
      if (!_useSoloTranscription && _transcription is TranscriptionService)
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            key: const ValueKey('assistBasicPitchAttacks'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.transcriptionAssistAttacks, style: textStyle),
            subtitle: Text(l10n.transcriptionAssistAttacksDescription),
            value: _assistBasicPitchAttacks,
            onChanged: isActionDisabled ||
                    _practice.isPaused ||
                    _finishingTranscription != null
                ? null
                : _setBasicPitchAttackPreference,
          ),
        ),
      if (!_useSoloTranscription && _transcription is TranscriptionService)
        Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              Text(l10n.transcriptionTrimOverlaps, style: textStyle),
              _settingsNote(palette, l10n.transcriptionTrimOverlapsDescription),
              Semantics(
                label: l10n.transcriptionTrimOverlaps,
                child: DropdownButton<BasicPitchOverlapTrimming>(
                  key: const ValueKey('trimBasicPitchOverlaps'),
                  value: _basicPitchOverlapTrimming,
                  isExpanded: true,
                  dropdownColor: palette.surfaceStrong,
                  style: textStyle,
                  onChanged: isActionDisabled ||
                          _practice.isPaused ||
                          _finishingTranscription != null
                      ? null
                      : _setBasicPitchOverlapPreference,
                  items: [
                    for (final mode in BasicPitchOverlapTrimming.values)
                      DropdownMenuItem(
                        value: mode,
                        child: Text(_basicPitchOverlapLabel(l10n, mode)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (!_useSoloTranscription &&
          _transcription is BasicPitchTraceBackend &&
          _transcription.isAvailable)
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.practiceKeepSoloModelScore, style: textStyle),
            subtitle: Text(l10n.practiceKeepSoloModelScoreDescription),
            value: _keepNextSoloModelScore,
            onChanged: isActionDisabled ||
                    _practice.isPaused ||
                    _finishingTranscription != null
                ? null
                : (value) => setState(() => _keepNextSoloModelScore = value),
          ),
        ),
      if (!_useSoloTranscription &&
          _transcription is BasicPitchTraceBackend &&
          _transcription.isAvailable)
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.practiceKeepModelTrace, style: textStyle),
            subtitle: Text(l10n.practiceKeepModelTraceDescription(
                PracticeModelTrace.maxWindows)),
            value: _keepNextTakeModelTrace,
            onChanged: isActionDisabled ||
                    _practice.isPaused ||
                    _finishingTranscription != null
                ? null
                : (value) => setState(() => _keepNextTakeModelTrace = value),
          ),
        ),
      if (_downloadingModel != null) _buildDownloadProgress(l10n, palette),
      if (_transcriptionFromEnv)
        _settingsNote(palette, l10n.transcriptionModelEnvOverride),
      if (_transcriptionModel != null &&
          transcriptionModelNotes(l10n, _transcriptionModel!).speed != null)
        _settingsNote(
          palette,
          transcriptionModelNotes(l10n, _transcriptionModel!).speed!,
          warn: true,
        ),
      if (_transcriptionIssue == _TranscriptionIssue.libraryMissing)
        _settingsNote(palette, l10n.transcriptionLibraryMissing, warn: true),
      if (_transcriptionIssue == _TranscriptionIssue.modelMissing)
        _settingsNote(palette, l10n.transcriptionModelMissing, warn: true),
      _settingsNote(palette, l10n.transcriptionModelMeasurementNote),
      if (_transcriptionModel != null &&
          !_transcriptionFromEnv &&
          _downloadedModels.contains(_transcriptionModel))
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: isActionDisabled ? null : _removeSelectedModel,
            icon: const Icon(Icons.delete_outline, size: 16),
            label: Text(l10n.transcriptionModelRemove,
                style: const TextStyle(fontSize: 12)),
          ),
        ),
    ]);

    final microphone = _inputDevices.length > 1
        ? section(l10n.selectMicrophone, [
            Semantics(
              label: l10n.selectMicrophone,
              child: DropdownButtonFormField<String?>(
                initialValue: _selectedDeviceId,
                isDense: true,
                isExpanded: true,
                decoration: _fieldDecoration(
                  palette,
                  prefixIcon:
                      Icon(Icons.mic, size: 16, color: palette.textFaint),
                ),
                dropdownColor: palette.surfaceStrong,
                onChanged: isActionDisabled
                    ? null
                    : (String? deviceId) {
                        setState(() => _selectedDeviceId = deviceId);
                      },
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(l10n.defaultMicrophone,
                        style: TextStyle(
                            fontSize: 12, color: palette.textPrimary)),
                  ),
                  ..._inputDevices.map((d) => DropdownMenuItem<String?>(
                        value: d.id,
                        child: Text(
                          d.label,
                          style: TextStyle(
                              fontSize: 12, color: palette.textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      )),
                ],
              ),
            ),
          ])
        : null;

    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 720) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            reference,
            tuning,
            detection,
            transcription,
            if (microphone != null) microphone
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          reference,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    tuning,
                    detection,
                    if (microphone != null) microphone
                  ],
                ),
              ),
              Expanded(child: transcription),
            ],
          ),
        ],
      );
    });
  }

  Widget _modelMenuEntry(TunerPalette palette, String title, String subtitle) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            color: palette.textPrimary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          subtitle,
          style: TextStyle(fontSize: 10, color: palette.textFaint),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  /// A small line of explanation under a setting.
  Widget _settingsNote(TunerPalette palette, String text, {bool warn = false}) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          color: warn ? palette.accent : palette.textFaint,
        ),
      ),
    );
  }

  Future<void> _openCustomTuningEditor() async {
    final edited = await showDialog<List<String>>(
      context: context,
      builder: (context) => CustomTuningDialog(
        initial: _engine.customStrings,
        standard: tuningsFor(_engine.selectedInstrument).first.strings,
      ),
    );
    if (edited != null) {
      _engine.customStrings = edited;
      await _savePreferences();
    }
  }

  Widget _buildMicButton(AppLocalizations l10n, TunerPalette palette) {
    return Tooltip(
      message:
          _captureRequested ? l10n.stopTuningButton : l10n.startTuningButton,
      child: ElevatedButton(
        onPressed: _toggleListening,
        style: ElevatedButton.styleFrom(
          backgroundColor:
              _captureRequested ? palette.offPitch : palette.accent,
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(56),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          elevation: 2,
        ),
        child: Icon(
          _captureRequested ? Icons.mic_off : Icons.mic,
          size: 32,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Editor for the user's own tuning.
///
/// Notes are moved by semitone rather than typed: a text field invites "H4"
/// and "E١٢", and every one of those has to be rejected with a message. The
/// buttons cannot produce an invalid note at all.
class CustomTuningDialog extends StatefulWidget {
  final List<String> initial;
  final List<String> standard;

  const CustomTuningDialog({
    super.key,
    required this.initial,
    required this.standard,
  });

  @override
  State<CustomTuningDialog> createState() => _CustomTuningDialogState();
}

class _CustomTuningDialogState extends State<CustomTuningDialog> {
  late List<String> _strings = List<String>.from(widget.initial);

  void _shift(int index, int semitones) {
    final midi = TunerEngine.midiForNoteName(_strings[index]);
    if (midi == null) return;
    final next = midi + semitones;
    if (next < TunerEngine.minMidi || next > TunerEngine.maxMidi) return;
    setState(() => _strings[index] = TunerEngine.noteNameForMidi(next));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = TunerPalette.of(context);

    return AlertDialog(
      backgroundColor: palette.surfaceStrong,
      title: Text(l10n.customTuningTitle,
          style: TextStyle(color: palette.textPrimary, fontSize: 18)),
      content: SizedBox(
        // As wide as a phone allows, but no wider than reads well: a bare
        // double.maxFinite stretched the dialog across nearly the whole of an
        // iPad, and a fixed 320 overflowed a small phone.
        width: math.min(420, MediaQuery.sizeOf(context).width - 80),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ..._strings.mapIndexed((index, note) {
                return Semantics(
                  label: l10n.stringNumber('${index + 1}'),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text('${index + 1}',
                            style: TextStyle(color: palette.textFaint)),
                      ),
                      Expanded(
                        child: Text(note,
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: palette.textPrimary)),
                      ),
                      IconButton(
                        tooltip: l10n.lowerSemitone(note),
                        icon: const Icon(Icons.remove, size: 18),
                        color: palette.textSecondary,
                        onPressed: () => _shift(index, -1),
                      ),
                      IconButton(
                        tooltip: l10n.raiseSemitone(note),
                        icon: const Icon(Icons.add, size: 18),
                        color: palette.textSecondary,
                        onPressed: () => _shift(index, 1),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 8),
              // A Wrap, not a Row: an AlertDialog on a narrow phone leaves
              // well under 320 logical pixels for its content, and two
              // labelled buttons side by side overflowed it.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: _strings.length <= minCustomStrings
                        ? null
                        : () => setState(() => _strings.removeLast()),
                    icon: const Icon(Icons.remove_circle_outline, size: 16),
                    label: Text(l10n.removeString,
                        style: const TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                        foregroundColor: palette.textSecondary,
                        visualDensity: VisualDensity.compact),
                  ),
                  TextButton.icon(
                    onPressed: _strings.length >= maxCustomStrings
                        ? null
                        : () => setState(() => _strings.add(_strings.last)),
                    icon: const Icon(Icons.add_circle_outline, size: 16),
                    label: Text(l10n.addString,
                        style: const TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                        foregroundColor: palette.textSecondary,
                        visualDensity: VisualDensity.compact),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              setState(() => _strings = List<String>.from(widget.standard)),
          style: TextButton.styleFrom(foregroundColor: palette.textSecondary),
          child: Text(l10n.resetTuning),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_strings),
          style: TextButton.styleFrom(foregroundColor: palette.accent),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}

class FFTPainter extends CustomPainter {
  final List<double> fftData;
  final Color color;

  FFTPainter(this.fftData, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (fftData.isEmpty) return;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final int barCount = fftData.length;
    if (barCount <= 0) return;
    final double barWidth = size.width / barCount;
    final double maxMagnitude = fftData.reduce(math.max);

    if (maxMagnitude <= 0 || maxMagnitude.isNaN || maxMagnitude.isInfinite) {
      return;
    }

    for (int i = 0; i < barCount; i++) {
      final double magnitude = fftData[i];
      final double barHeight = (magnitude / maxMagnitude) * size.height;

      if (barHeight.isNaN || barHeight.isInfinite || barHeight < 0) {
        continue;
      }

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
              i * barWidth, size.height - barHeight, barWidth * 0.8, barHeight),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant FFTPainter oldDelegate) =>
      color != oldDelegate.color ||
      !const ListEquality<double>().equals(fftData, oldDelegate.fftData);
}

class PitchHistoryPainter extends CustomPainter {
  final List<double> pitchHistory;
  final Color color;

  /// Colour of the zero-cents centre line.
  ///
  /// This used to be a hardcoded translucent white, which was invisible the
  /// moment the app gained a light theme.
  final Color baselineColor;

  PitchHistoryPainter(this.pitchHistory, this.color,
      {this.baselineColor = const Color(0x33FFFFFF)});

  @override
  void paint(Canvas canvas, Size size) {
    if (pitchHistory.length < 2) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path();
    final double stepX = size.width / (pitchHistory.length - 1);
    for (int i = 0; i < pitchHistory.length; i++) {
      final y = size.height / 2 - (pitchHistory[i] / 50.0) * (size.height / 2);
      if (i == 0) {
        path.moveTo(i * stepX, y);
      } else {
        path.lineTo(i * stepX, y);
      }
    }
    final centerLinePaint = Paint()
      ..color = baselineColor
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      centerLinePaint,
    );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant PitchHistoryPainter oldDelegate) =>
      color != oldDelegate.color ||
      baselineColor != oldDelegate.baselineColor ||
      !const ListEquality<double>()
          .equals(pitchHistory, oldDelegate.pitchHistory);
}
