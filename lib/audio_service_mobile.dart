import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:io';
import 'package:record/record.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'audio_service_stub.dart' as stub;
import 'metronome_audio.dart';
import 'practice_recording.dart';
import 'reference_tone.dart';
import 'reference_instrument.dart';
export 'audio_service_stub.dart' show AudioInputDevice;

class AudioService implements stub.AudioService {
  final _audioRecorder = AudioRecorder();
  StreamSubscription? _audioSubscription;

  @override
  Future<void> init() async {}

  @override
  Future<bool> hasPermission() async {
    return await _audioRecorder.hasPermission();
  }

  @override
  Future<List<stub.AudioInputDevice>> listInputDevices() async {
    try {
      final devices = await _audioRecorder.listInputDevices();
      return devices
          .map((d) => stub.AudioInputDevice(id: d.id, label: d.label))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> startListening(Function(Uint8List) onData,
      {String? deviceId}) async {
    InputDevice? device;
    if (deviceId != null) {
      final devices = await _audioRecorder.listInputDevices();
      final match = devices.where((d) => d.id == deviceId);
      if (match.isNotEmpty) device = match.first;
    }

    final stream = await _audioRecorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: stub.captureSampleRate,
        numChannels: 1,
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
        device: device,
      ),
    );
    _audioSubscription = stream.listen(onData);
  }

  @override
  Future<void> stopListening() async {
    await _audioSubscription?.cancel();
    await _audioRecorder.stop();
  }

  @override
  void dispose() {
    _audioSubscription?.cancel();
    _audioRecorder.dispose();
  }

  static AudioService create() => AudioService();
}

class ToneGeneratorService
    implements
        stub.ToneGeneratorService,
        stub.PracticeAudioOutput,
        stub.PracticeChordOutput,
        MetronomeOutput,
        ReferenceToneOutput {
  static const int _sampleRate = 44100;
  static const int _amplitude = 16000;
  static const int _framesPerFeed = 2000;

  bool _isInitialized = false;
  bool _disposed = false;
  bool _isPlaying = false;
  Completer<void>? _recordedPlayback;
  Future<void>? _outputSetup;
  Future<void>? _outputRelease;
  int _toneGeneration = 0;
  int _recordingGeneration = 0;
  int _clickGeneration = 0;
  static final _clickBuffers = {
    for (final click in MetronomeClick.values)
      click: PcmArrayInt16.fromList([
        for (final sample in metronomeClickSamples(click, _sampleRate))
          (sample * 32767).round(),
      ]),
  };

  /// The exact frequency requested, in Hz. Must NOT be quantised to a MIDI
  /// note: the user can retune A4 anywhere in 415–465 Hz, and rounding to the
  /// nearest equal-tempered semitone would silently play the 440 Hz-based
  /// pitch instead of the calibrated one.
  List<double> _phaseSteps = const [];
  List<double> _phases = const [];
  List<int> _attackFramesLeft = const [];
  final _instrumentVoices = <double, ReferenceInstrumentVoice>{};
  final _instrumentBuffers = <double, Float32List>{};
  static final _attackFrames =
      (_sampleRate * referenceToneAttackSeconds).round();

  @override
  ReferenceTone referenceTone = ReferenceTone.sine;

  @override
  ReferenceInstrument? referenceInstrument;

  /// Reused across feed callbacks, which fire continuously while a tone sounds.
  final Int16List _feedBuffer = Int16List(_framesPerFeed);

  @override
  Future<void> init() => _outputSetup ??= _setupOutput();

  Future<void> _setupOutput() async {
    try {
      final release = _outputRelease;
      if (release != null) await release;
      if (_disposed) return;
      await FlutterPcmSound.setup(sampleRate: _sampleRate, channelCount: 1);
      if (_disposed) return;
      // The plug-in's standard Dart logging prints sample bytes on each feed.
      await FlutterPcmSound.setLogLevel(LogLevel.none);
      await FlutterPcmSound.setFeedThreshold(4000);
      _isInitialized = true;
    } catch (_) {
      // Audio output unavailable on this device — reference tones stay silent
      // but pitch detection is unaffected, so this is not fatal.
    }
  }

  @override
  void playNote(double frequency) {
    if (!frequency.isFinite || frequency <= 0) return;
    stopNote();
    playChord([frequency]);
  }

  @override
  void playChord(List<double> frequencies, {Set<double>? attacks}) {
    if (_disposed) return;
    final voices = [
      for (final frequency in frequencies.toSet())
        if (frequency.isFinite && frequency > 0)
          (
            step: 2 * math.pi * frequency / _sampleRate,
            restart: attacks == null || attacks.contains(frequency),
          ),
    ];
    if (voices.isEmpty) return;
    stopPracticeAudio();
    final request = ++_toneGeneration;
    if (!_isInitialized) {
      unawaited(init().then((_) {
        if (!_disposed && _isInitialized && request == _toneGeneration) {
          _startTones(voices);
        }
      }));
      return;
    }
    _startTones(voices);
  }

  void _startTones(List<({double step, bool restart})> voices) {
    final previous = {
      for (final (index, step) in _phaseSteps.indexed)
        step: (
          phase: _phases[index],
          attackFramesLeft: _attackFramesLeft[index]
        ),
    };
    final instrument = referenceInstrument;
    if (instrument != null) {
      final next = {
        for (final voice in voices)
          voice.step: (!voice.restart ? _instrumentVoices[voice.step] : null) ??
              instrument.start(
                  voice.step * _sampleRate / (2 * math.pi), _sampleRate),
      };
      _instrumentVoices
        ..clear()
        ..addAll(next);
      _instrumentBuffers.removeWhere((step, _) => !next.containsKey(step));
    } else {
      _instrumentVoices.clear();
      _instrumentBuffers.clear();
    }
    _phaseSteps = [for (final voice in voices) voice.step];
    _phases = [
      for (final voice in voices)
        voice.restart ? 0.0 : previous[voice.step]?.phase ?? 0.0,
    ];
    _attackFramesLeft = [
      for (final voice in voices)
        voice.restart
            ? _attackFrames
            : previous[voice.step]?.attackFramesLeft ?? _attackFrames,
    ];
    if (!_isPlaying) {
      _isPlaying = true;
      FlutterPcmSound.setFeedCallback(_onFeed);
      _onFeed(0);
    }
  }

  void _onFeed(int remainingFrames) {
    if (!_isPlaying) return;
    _fillReferenceTone(_feedBuffer);
    _feedTone(_feedBuffer);
  }

  void _feedTone(Int16List samples) {
    // Fire-and-forget: the plugin calls back for more when it drains. A failed
    // feed just means silence, so swallow it rather than raising an unhandled
    // async error from an audio callback.
    FlutterPcmSound.feed(PcmArrayInt16(bytes: samples.buffer.asByteData()))
        .catchError((_) {});
  }

  void _fillReferenceTone(Int16List samples, {bool releasing = false}) {
    for (final entry in _instrumentVoices.entries) {
      var buffer = _instrumentBuffers[entry.key];
      if (buffer == null || buffer.length != samples.length) {
        buffer = _instrumentBuffers[entry.key] = Float32List(samples.length);
      }
      entry.value.render(buffer);
    }
    final scale = _amplitude / _phases.length;
    for (int i = 0; i < samples.length; i++) {
      var value = 0.0;
      for (var voice = 0; voice < _phases.length; voice++) {
        final remaining = _attackFramesLeft[voice];
        final progress = 1 - remaining / _attackFrames;
        final step = _phaseSteps[voice];
        value += progress *
            (_instrumentBuffers[step]?[i] ??
                referenceTone.sample(_phases[voice], step));
        if (remaining > 0) _attackFramesLeft[voice]--;
        _phases[voice] += _phaseSteps[voice];
        if (_phases[voice] > 2 * math.pi) _phases[voice] -= 2 * math.pi;
      }
      final gain = releasing ? 1 - i / (samples.length - 1) : 1.0;
      final pcm = gain * scale * value;
      samples[i] = pcm.isFinite ? pcm.clamp(-32767, 32767).toInt() : 0;
    }
  }

  @override
  void stopNote() {
    _toneGeneration++;
    if (_isPlaying && !_disposed) {
      // Append to the queued audio at the next oscillator sample. Flushes
      // or timer-driven stops can cut the waveform at an arbitrary phase.
      final tail =
          Int16List((_sampleRate * referenceToneReleaseSeconds).round());
      _fillReferenceTone(tail, releasing: true);
      _feedTone(tail);
    }
    _isPlaying = false;
    _phaseSteps = const [];
    _phases = const [];
    _attackFramesLeft = const [];
    _instrumentVoices.clear();
    _instrumentBuffers.clear();
  }

  @override
  bool get supportsPracticeAudio =>
      Platform.isIOS || Platform.isAndroid || Platform.isMacOS;

  @override
  Future<void> playPracticeAudio(PracticeRecording recording,
      {int startSample = 0}) async {
    stopNote();
    stopPracticeAudio();
    if (!recording.containsSample(startSample)) return;
    final request = ++_recordingGeneration;
    await init();
    if (_disposed || request != _recordingGeneration) return;
    if (!_isInitialized) throw StateError('PCM playback is unavailable');
    final completion = Completer<void>();
    final chunks = recording.chunksFrom(startSample).iterator;
    _recordedPlayback = completion;
    void feed(int queued) {
      if (!identical(_recordedPlayback, completion)) return;
      if (chunks.moveNext()) {
        // The native plugin sends the entire ByteBuffer, including the end
        // of a backing block. Give it only the bytes of this chunk.
        final bytes = Uint8List.fromList(chunks.current);
        FlutterPcmSound.feed(PcmArrayInt16(bytes: ByteData.sublistView(bytes)))
            .catchError((Object error, StackTrace stack) {
          if (!identical(_recordedPlayback, completion)) return;
          completion.completeError(error, stack);
          stopPracticeAudio();
        });
      } else if (queued == 0) {
        _finishPracticeAudio();
      }
    }

    FlutterPcmSound.setFeedCallback(feed);
    feed(0);
    return completion.future;
  }

  @override
  void stopPracticeAudio() {
    _recordingGeneration++;
    if (_recordedPlayback == null) return;
    _finishPracticeAudio();
    // Drop queued audio as well as future feeds. Set up output again only on
    // demand, so this cleanup cannot change the microphone's audio session.
    _isInitialized = false;
    _outputSetup = null;
    _outputRelease = _releaseOutput();
  }

  void _finishPracticeAudio() {
    final completion = _recordedPlayback;
    if (completion == null) return;
    _recordedPlayback = null;
    FlutterPcmSound.setFeedCallback(null);
    if (!completion.isCompleted) completion.complete();
  }

  @override
  void dispose() {
    _disposed = true;
    stopPracticeAudio();
    stopNote();
    if (_outputSetup != null || _outputRelease == null) {
      unawaited(_releaseOutput());
    }
  }

  Future<void> _releaseOutput() async {
    try {
      await FlutterPcmSound.release();
    } catch (_) {
      // Some platforms have no PCM output plugin.
    }
  }

  @override
  bool get supportsMetronomeAudio => supportsPracticeAudio;

  @override
  void playMetronomeClick(MetronomeClick click) {
    if (_disposed) return;
    final request = ++_clickGeneration;
    void feed() {
      if (_disposed || !_isInitialized || request != _clickGeneration) return;
      unawaited(FlutterPcmSound.feed(_clickBuffers[click]!).catchError((_) {}));
    }

    if (_isInitialized) {
      feed();
    } else {
      unawaited(init().then((_) => feed()));
    }
  }

  @override
  void stopMetronomeClicks() => _clickGeneration++;

  static ToneGeneratorService create() => ToneGeneratorService();
}
