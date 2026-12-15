// ignore_for_file: avoid_web_libraries_in_flutter, non_constant_identifier_names

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'audio_service_stub.dart' as stub;
import 'metronome_audio.dart';
import 'band_limited_resampler.dart';
import 'practice_recording.dart';
import 'reference_tone.dart';
import 'reference_instrument.dart';
import 'tuner_core.dart' show pcmToFloat;
export 'audio_service_stub.dart' show AudioInputDevice;

@JS('AudioContext')
@staticInterop
class AudioContext {
  external factory AudioContext([JSObject? options]);
}

extension AudioContextExtension on AudioContext {
  external double get sampleRate;
  external double get currentTime;
  external String get state;
  external JSPromise<JSAny?> resume();
  external web.AudioBuffer createBuffer(
      int numberOfChannels, int length, double sampleRate);
  external web.AudioBufferSourceNode createBufferSource();
  external AnalyserNode createAnalyser();
  external MediaStreamAudioSourceNode createMediaStreamSource(web.MediaStream stream);
  external ScriptProcessorNode createScriptProcessor(int bufferSize, int numberOfInputChannels, int numberOfOutputChannels);
  external OscillatorNode createOscillator();
  external GainNode createGain();
  external JSObject createPeriodicWave(JSFloat32Array real, JSFloat32Array imag,
      JSObject constraints);
  external AudioDestinationNode get destination;
  external JSPromise close();
  external AudioWorklet get audioWorklet;
}

@JS()
@staticInterop
class AudioWorklet {}

extension AudioWorkletExtension on AudioWorklet {
  external JSPromise addModule(String moduleURL);
}

@JS('AudioWorkletNode')
@staticInterop
class AudioWorkletNode {
  external factory AudioWorkletNode(AudioContext context, String name);
}

extension AudioWorkletNodeExtension on AudioWorkletNode {
  external MessagePort get port;
  external void connect(JSObject destination);
  external void disconnect();
}

@JS()
@staticInterop
class MessagePort {}

extension MessagePortExtension on MessagePort {
  external set onmessage(JSFunction? handler);
}

@JS()
@staticInterop
class MessageEvent {}

extension MessageEventExtension on MessageEvent {
  external JSObject get data;
}

@JS()
@staticInterop
class AnalyserNode {}

extension AnalyserNodeExtension on AnalyserNode {
  external set fftSize(int value);
  external void connect(JSObject destination);
  external void disconnect();
}

@JS()
@staticInterop
class MediaStreamAudioSourceNode {}

extension MediaStreamAudioSourceNodeExtension on MediaStreamAudioSourceNode {
  external void connect(JSObject destination);
  external void disconnect();
}

@JS()
@staticInterop
class ScriptProcessorNode {}

extension ScriptProcessorNodeExtension on ScriptProcessorNode {
  external set onaudioprocess(JSFunction? handler);
  external void connect(JSObject destination);
  external void disconnect();
}

@JS()
@staticInterop
class AudioProcessingEvent {}

extension AudioProcessingEventExtension on AudioProcessingEvent {
  external AudioBuffer get inputBuffer;
}

@JS()
@staticInterop
class AudioBuffer {}

extension AudioBufferExtension on AudioBuffer {
  external JSFloat32Array getChannelData(int channel);
}

@JS()
@staticInterop
class OscillatorNode {}

extension OscillatorNodeExtension on OscillatorNode {
  external set type(String value);
  external void setPeriodicWave(JSObject wave);
  external AudioParam get frequency;
  external void connect(JSObject destination);
  external void disconnect();
  external void start();
  external void stop([double when]);
  external set onended(JSFunction? callback);
}

@JS()
@staticInterop
class GainNode {}

extension GainNodeExtension on GainNode {
  external AudioParam get gain;
  external void connect(JSObject destination);
  external void disconnect();
}

@JS()
@staticInterop
class AudioParam {}

extension AudioParamExtension on AudioParam {
  external set value(num val);
  external void setValueAtTime(double value, double time);
  external void cancelScheduledValues(double time);
  external void linearRampToValueAtTime(double value, double time);
}

@JS()
@staticInterop
class AudioDestinationNode {}

class AudioService implements stub.AudioService {
  web.MediaStream? _stream;
  AudioContext? _audioContext;
  MediaStreamAudioSourceNode? _microphone;
  AudioWorkletNode? _workletNode;
  ScriptProcessorNode? _scriptProcessor;
  AnalyserNode? _analyser;
  Function(Uint8List)? _onData;
  StreamingResampler? _captureResampler;

  @override
  Future<void> init() async {}

  @override
  Future<bool> hasPermission() async {
    try {
      final constraints = web.MediaStreamConstraints(audio: true.toJS);
      final mediaDevices = web.window.navigator.mediaDevices;
      _stream = await mediaDevices.getUserMedia(constraints).toDart;

      if (_stream != null) {
        final tracks = _stream!.getTracks().toDart;
        for (var track in tracks) {
          track.stop();
        }
        _stream = null;
      }

      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<List<stub.AudioInputDevice>> listInputDevices() async {
    try {
      // Need permission first to get labels
      final mediaDevices = web.window.navigator.mediaDevices;
      final jsDevices = (await mediaDevices.enumerateDevices().toDart).toDart;
      final devices = <stub.AudioInputDevice>[];
      for (final d in jsDevices) {
        if (d.kind == 'audioinput') {
          final id = d.deviceId;
          final label = d.label.isNotEmpty
              ? d.label
              : 'Microphone ${id.length > 8 ? '(${id.substring(0, 8)}...)' : ''}';
          devices.add(stub.AudioInputDevice(id: id, label: label));
        }
      }
      return devices;
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> startListening(Function(Uint8List) onData, {String? deviceId}) async {
    _onData = onData;

    try {
      // Request music input rather than speech enhancement. These are
      // preferences, not exact constraints, except for the chosen device.
      final audioConstraint = <String, Object>{
        'echoCancellation': false,
        'noiseSuppression': false,
        'autoGainControl': false,
        if (deviceId != null) 'deviceId': {'exact': deviceId},
      }.jsify()!;
      final constraints = web.MediaStreamConstraints(audio: audioConstraint);
      final mediaDevices = web.window.navigator.mediaDevices;
      _stream = await mediaDevices.getUserMedia(constraints).toDart;

      // Prefer Web Audio's conversion. If the context requires a different
      // clock, convert its samples before sending them to the analysis path.
      try {
        _audioContext = AudioContext(
            {'sampleRate': stub.captureSampleRate}.jsify()! as JSObject);
      } catch (_) {
        _audioContext = AudioContext();
      }
      final rate = stub.readCaptureSampleRate(_audioContext!.sampleRate);
      _captureResampler = rate == stub.captureSampleRate
          ? null
          : BandLimitedResampler(rate, stub.captureSampleRate).stream();

      _microphone = _audioContext!.createMediaStreamSource(_stream!);

      // Try AudioWorkletNode first (modern, low-latency)
      if (await _tryStartWorklet()) {
        return;
      }

      // Fallback to deprecated ScriptProcessorNode
      _startScriptProcessor();
    } catch (_) {
      // Do not leak a microphone or claim to listen on failed startup.
      await stopListening();
      rethrow;
    }
  }

  /// Attempt to set up AudioWorkletNode. Returns true on success.
  Future<bool> _tryStartWorklet() async {
    try {
      final worklet = _audioContext!.audioWorklet;
      await worklet.addModule('pcm_processor.js').toDart;

      _workletNode = AudioWorkletNode(_audioContext!, 'pcm-processor');

      _workletNode!.port.onmessage = ((JSObject event) {
        try {
          final msgEvent = event as MessageEvent;
          final jsData = msgEvent.data;
          // The worklet posts a Uint8Array — read it via JSUint8Array interop
          final jsTyped = jsData as JSUint8Array;
          final bytes = jsTyped.toDart;
          if (_captureResampler == null) {
            _onData?.call(bytes);
          } else {
            _publishSamples(pcmToFloat(bytes));
          }
        } catch (_) {
          // Worklet message processing error
        }
      }).toJS;

      _microphone!.connect(_workletNode! as JSObject);
      // Connect to destination to keep the audio graph alive
      _workletNode!.connect(_audioContext!.destination as JSObject);

      return true;
    } catch (_) {
      // Disarm a partially constructed worklet before falling back.
      final node = _workletNode;
      _workletNode = null;
      if (node != null) {
        node.port.onmessage = null;
        node.disconnect();
      }
      return false;
    }
  }

  /// Legacy fallback using deprecated ScriptProcessorNode.
  void _startScriptProcessor() {
    _analyser = _audioContext!.createAnalyser();
    _analyser!.fftSize = 2048;

    _microphone!.connect(_analyser! as JSObject);

    _scriptProcessor = _audioContext!.createScriptProcessor(4096, 1, 1);

    _scriptProcessor!.onaudioprocess = ((JSObject event) {
      try {
        final audioEvent = event as AudioProcessingEvent;
        final inputBuffer = audioEvent.inputBuffer;
        final float32 = inputBuffer.getChannelData(0).toDart;

        _publishSamples(float32);
      } catch (e) {
        // Audio process callback error
      }
    }).toJS;

    _analyser!.connect(_scriptProcessor! as JSObject);
    _scriptProcessor!.connect(_audioContext!.destination as JSObject);
  }

  void _publishSamples(List<double> input) {
    final samples = _captureResampler?.add(input) ?? input;
    if (samples.isEmpty) return;
    final pcm = ByteData(samples.length * 2);
    for (var i = 0; i < samples.length; i++) {
      final value = (samples[i] * 32768).clamp(-32768, 32767).round();
      pcm.setInt16(i * 2, value, Endian.little);
    }
    _onData?.call(pcm.buffer.asUint8List());
  }

  @override
  Future<void> stopListening() async {
    _onData = null;
    _captureResampler = null;
    try {
      if (_workletNode != null) {
        _workletNode!.port.onmessage = null;
        _workletNode!.disconnect();
        _workletNode = null;
      }

      if (_scriptProcessor != null) {
        _scriptProcessor!.onaudioprocess = null;
        _scriptProcessor!.disconnect();
        _scriptProcessor = null;
      }

      if (_analyser != null) {
        _analyser!.disconnect();
        _analyser = null;
      }

      if (_microphone != null) {
        _microphone!.disconnect();
        _microphone = null;
      }

      if (_stream != null) {
        final tracks = _stream!.getTracks().toDart;
        for (var track in tracks) {
          track.stop();
        }
        _stream = null;
      }

      if (_audioContext != null) {
        await _audioContext!.close().toDart;
        _audioContext = null;
      }
    } catch (e) {
      // Failed to stop web audio
    }
  }

  @override
  void dispose() {
    stopListening();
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
  AudioContext? _audioContext;
  final _notes = <double, ({GainNode envelope, double started, void Function(double) stop})>{};

  @override
  ReferenceTone referenceTone = ReferenceTone.sine;

  @override
  ReferenceInstrument? referenceInstrument;
  GainNode? _gainNode;
  web.HTMLAudioElement? _recordedAudio;
  String? _recordedAudioUrl;
  Completer<void>? _recordedPlayback;
  final _clickBuffers = <MetronomeClick, web.AudioBuffer>{};
  web.AudioBufferSourceNode? _clickSource;

  @override
  Future<void> init() async {
    try {
      _audioContext = AudioContext();
    } catch (e) {
      // Failed to initialize tone generator
    }
  }

  @override
  void playNote(double frequency) => playChord([frequency]);

  @override
  void playChord(List<double> frequencies, {Set<double>? attacks}) {
    final context = _audioContext;
    if (context == null) return;
    final pitches = frequencies.where((hz) => hz.isFinite && hz > 0).toSet();
    if (pitches.isEmpty) return;
    stopPracticeAudio();
    try {
      if (context.state == 'suspended') {
        unawaited(context.resume().toDart.then<void>((_) {}, onError: (_) {}));
      }
      final gain = _gainNode ?? context.createGain();
      if (_gainNode == null) {
        _gainNode = gain;
        gain.connect(context.destination as JSObject);
      }
      gain.gain.value = 0.3 / pitches.length;
      final released = [
        for (final pitch in _notes.keys)
          if (!pitches.contains(pitch) ||
              attacks == null ||
              attacks.contains(pitch))
            pitch,
      ];
      for (final pitch in released) {
        _releaseNote(_notes.remove(pitch)!);
      }
      for (final pitch in pitches) {
        if (_notes.containsKey(pitch)) continue;
        final instrument = referenceInstrument;
        final envelope = context.createGain();
        final now = context.currentTime;
        envelope.gain.setValueAtTime(0, now);
        envelope.gain.linearRampToValueAtTime(1, now + referenceToneAttackSeconds);
        envelope.connect(gain as JSObject);
        final stop = instrument == null
            ? _startOscillator(context, envelope, pitch)
            : _startInstrument(context, envelope,
                instrument.start(pitch, context.sampleRate.round()));
        _notes[pitch] = (envelope: envelope, started: now, stop: stop);
      }
    } catch (_) {
      stopNote();
    }
  }

  void Function(double) _startOscillator(
      AudioContext context, GainNode envelope, double pitch) {
    final oscillator = context.createOscillator();
    if (referenceTone == ReferenceTone.organ) {
      oscillator.setPeriodicWave(context.createPeriodicWave(
        Float32List(3).toJS,
        Float32List.fromList([0, 1 / 1.35, .35 / 1.35]).toJS,
        {'disableNormalization': true}.jsify()! as JSObject,
      ));
    } else {
      oscillator.type = referenceTone.name;
    }
    oscillator.frequency.value = pitch;
    oscillator.connect(envelope as JSObject);
    oscillator.start();
    return (end) {
      oscillator.onended = ((web.Event _) {
        oscillator.onended = null;
        oscillator.disconnect();
        envelope.disconnect();
      }).toJS;
      oscillator.stop(end);
    };
  }

  void Function(double) _startInstrument(AudioContext context,
      GainNode envelope, ReferenceInstrumentVoice voice) {
    final sources = <web.AudioBufferSourceNode>{};
    final frames = (context.sampleRate * .04).round();
    final blockTime = frames / context.sampleRate;
    final pcm = Float32List(frames);
    var next = context.currentTime;

    void queue() {
      if (context.state == 'closed') return;
      final now = context.currentTime;
      next = math.max(now, next);
      while (next < now + 2 * blockTime) {
        voice.render(pcm);
        final source = context.createBufferSource();
        sources.add(source);
        source.buffer = context.createBuffer(1, frames, context.sampleRate)
          ..copyToChannel(pcm.toJS, 0);
        source.connect(envelope as web.AudioNode);
        source.onended = ((web.Event _) {
          sources.remove(source);
          source.onended = null;
          source.disconnect();
        }).toJS;
        source.start(next);
        next += blockTime;
      }
    }

    queue();
    final timer = Timer.periodic(const Duration(milliseconds: 25), (_) => queue());
    return (end) {
      timer.cancel();
      for (final source in sources) {
        source.stop(end);
      }
      // Disconnection happens after the gain ramp and scheduled source stops.
      Timer(const Duration(milliseconds: 60), envelope.disconnect);
    };
  }

  @override
  void stopNote() {
    for (final note in _notes.values) {
      _releaseNote(note);
    }
    _notes.clear();
  }

  void _releaseNote(
      ({GainNode envelope, double started, void Function(double) stop}) note) {
    final context = _audioContext;
    if (context == null) return;
    final now = context.currentTime;
    final end = now + referenceToneReleaseSeconds;
    final gain = note.envelope.gain;
    final current = ((now - note.started) / referenceToneAttackSeconds).clamp(0.0, 1.0);
    gain.cancelScheduledValues(now);
    gain.setValueAtTime(current, now);
    gain.linearRampToValueAtTime(0, end);
    note.stop(end);
  }

  @override
  bool get supportsPracticeAudio => true;

  @override
  Future<void> playPracticeAudio(PracticeRecording recording,
      {int startSample = 0}) async {
    stopNote();
    stopPracticeAudio();
    if (!recording.containsSample(startSample)) return;
    final blob = web.Blob(
      [
        recording
            .waveHeader(stub.captureSampleRate, startSample: startSample)
            .toJS,
        for (final chunk in recording.chunksFrom(startSample)) chunk.toJS,
      ].toJS,
      web.BlobPropertyBag(type: 'audio/wav'),
    );
    final url = web.URL.createObjectURL(blob);
    final player = web.HTMLAudioElement();
    final completion = Completer<void>();
    _recordedAudio = player;
    _recordedAudioUrl = url;
    _recordedPlayback = completion;
    void fail(Object error, [StackTrace? stack]) {
      if (!identical(_recordedPlayback, completion)) return;
      completion.completeError(error, stack);
      stopPracticeAudio();
    }

    player
      ..onended = ((web.Event _) {
        if (identical(_recordedPlayback, completion)) stopPracticeAudio();
      }).toJS
      ..onerror = ((web.Event _) {
        fail(StateError('Could not decode recording'));
      }).toJS
      ..src = url;
    unawaited(player.play().toDart.then<void>((_) {}, onError: fail));
    return completion.future;
  }

  @override
  void stopPracticeAudio() {
    final completion = _recordedPlayback;
    final player = _recordedAudio;
    final url = _recordedAudioUrl;
    _recordedPlayback = null;
    _recordedAudio = null;
    _recordedAudioUrl = null;
    if (player != null) {
      player
        ..onended = null
        ..onerror = null
        ..pause()
        ..removeAttribute('src')
        ..load();
    }
    if (url != null) web.URL.revokeObjectURL(url);
    if (completion != null && !completion.isCompleted) completion.complete();
  }

  @override
  void dispose() {
    stopMetronomeClicks();
    _clickBuffers.clear();
    stopPracticeAudio();
    stopNote();
    if (_audioContext != null) {
      try {
        _audioContext!.close();
      } catch (_) {
        // AudioContext close may fail if already closed
      }
      _audioContext = null;
    }
  }

  @override
  bool get supportsMetronomeAudio => _audioContext != null;

  @override
  void playMetronomeClick(MetronomeClick click) {
    final context = _audioContext;
    if (context == null) return;
    stopMetronomeClicks();
    try {
      if (context.state == 'suspended') {
        unawaited(context.resume().toDart.then<void>((_) {}, onError: (_) {}));
      }
      final buffer = _clickBuffers.putIfAbsent(click, () {
        final rate = context.sampleRate.round();
        final samples = metronomeClickSamples(click, rate);
        return context.createBuffer(1, samples.length, context.sampleRate)
          ..copyToChannel(samples.toJS, 0);
      });
      final source = context.createBufferSource();
      _clickSource = source;
      source
        ..buffer = buffer
        ..connect(context.destination as web.AudioNode)
        ..onended = ((web.Event _) {
          if (_clickSource == source) stopMetronomeClicks();
        }).toJS
        ..start();
    } catch (_) {
      stopMetronomeClicks();
    }
  }

  @override
  void stopMetronomeClicks() {
    final source = _clickSource;
    if (source == null) return;
    _clickSource = null;
    source.onended = null;
    source.disconnect();
  }

  static ToneGeneratorService create() => ToneGeneratorService();
}
