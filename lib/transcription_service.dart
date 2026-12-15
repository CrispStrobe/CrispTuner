/// Runs Basic Pitch off the UI thread, and says plainly where it cannot run.
///
/// Inference costs roughly half a second per two-second window on a native
/// core (`bench/REPORT.md` §10.1), which is fine for a transcription display
/// updating once or twice a second and completely unacceptable on the thread
/// drawing the needle. So it lives in an isolate, loaded once and fed
/// windows.
///
/// On the web there are no isolates for this kind of work, and the numeric
/// cost is tens of times higher under dart2js besides (the measurement behind
/// `fft_real.dart`). Rather than ship a mode that freezes a browser tab,
/// [TranscriptionService.isSupported] is false there and the UI says so.
library;

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:onnx_runtime_dart/onnx_runtime_dart.dart';

import 'basic_pitch_inference.dart';
import 'cpu_count.dart';
import 'transcription.dart';
import 'transcription_backend.dart';

export 'basic_pitch_inference.dart' show kContourHead, kNoteHead, kOnsetHead;
export 'transcription.dart' show BasicPitchOverlapTrimming;

/// Where the model ships.
const String kBasicPitchAsset = 'assets/models/basic_pitch.onnx';

/// Worker isolates the inference pool spawns, for [cpuCount] cores.
///
/// `onnx_runtime_dart` ships a pool — `parallelize(poolConv:)` fans each
/// convolution out across isolates by output-row band — and this app did not
/// use it. Two CI runs, one arm per process, median of three
/// (`bench/REPORT.md` §19, §23):
///
/// | | single | 2 workers | 4 workers |
/// | --- | --- | --- | --- |
/// | Apple Silicon | 353 / 266 ms | **174 / 164** | 159 / 175 |
/// | x86-64 Linux | 208 / 229 | **148 / 163** | 143 / 179 |
/// | x86-64 Windows | 222 / 212 | **164 / 167** | 153 / 150 |
///
/// **The pool is the win; the worker count is not.** Four was faster on all
/// three machines in the first run and slower on two of three in the second
/// — six comparisons, three each way. So two is chosen for costing less to
/// reach the same place: half the isolates and half the weight replication.
/// The first run alone would have argued for four, which is why this says
/// two.
///
/// Zero means do not pool at all. On a single-core machine a worker cannot
/// run in parallel with the isolate that is waiting for it, so it pays the
/// per-conv message copy for nothing — strictly worse than not pooling, and
/// the one case where the core count genuinely changes the answer.
int poolWorkersFor(int cores) => cores <= 1 ? 0 : 2;

class TranscriptionService implements BasicPitchTraceBackend {
  /// Apply selective release to the timed score events.
  BasicPitchOverlapTrimming overlapTrimming;

  /// Use strong onset evidence to recover weak note starts in the score.
  bool assistScoreAttacks;

  TranscriptionService(
      {this.overlapTrimming = BasicPitchOverlapTrimming.off,
      this.assistScoreAttacks = false});

  @override
  String get id => 'basic-pitch-onnx';

  @override
  String get displayName => 'Basic Pitch (on-device)';

  @override
  bool get isAvailable => isSupported;

  @override
  int get inputSampleRate => BasicPitchGeometry.sampleRate;

  @override
  int get windowSamples => BasicPitchGeometry.windowSamples;

  /// Whether this platform can run the mode at all.
  ///
  /// Not a capability check on the device — a statement about the platform.
  /// See the library comment: dart2js makes this numeric work tens of times
  /// slower, and there is no isolate to hide it in.
  static bool get isSupported => !kIsWeb;

  Isolate? _isolate;
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  Completer<TranscriptionResult>? _pending;
  bool _starting = false;

  @override
  bool get isRunning => _toWorker != null;

  /// Load the model and start the worker. Safe to call twice.
  @override
  Future<void> start() async {
    if (_toWorker != null || _starting) return;
    if (!isSupported) {
      throw UnsupportedError(
          'transcription needs an isolate and native numeric speed; '
          'see TranscriptionService.isSupported');
    }
    _starting = true;
    try {
      final model = await rootBundle.load(kBasicPitchAsset);
      final bytes =
          model.buffer.asUint8List(model.offsetInBytes, model.lengthInBytes);

      final ready = Completer<SendPort>();
      _fromWorker = ReceivePort();
      _fromWorker!.listen((message) {
        if (message is SendPort) {
          ready.complete(message);
        } else if (message is TranscriptionResult) {
          _pending?.complete(message);
          _pending = null;
        } else if (message is _WorkerError) {
          _pending?.completeError(StateError(message.message));
          _pending = null;
        }
      });

      _isolate = await Isolate.spawn(
        _workerMain,
        _WorkerStart(_fromWorker!.sendPort, bytes),
        debugName: 'basic-pitch',
      );
      _toWorker = await ready.future;
    } finally {
      _starting = false;
    }
  }

  /// Transcribe one window of **22.05 kHz** audio, exactly
  /// [BasicPitchGeometry.windowSamples] long.
  ///
  /// Returns null if an inference is already in flight: this mode is
  /// deliberately drop-latest rather than queueing, because a queue of stale
  /// windows is the thing that makes a slow device feel broken.
  @override
  Future<TranscriptionResult>? transcribe(Float64List window,
      {bool includeActivations = false, bool includeNoteHeads = false}) {
    final port = _toWorker;
    if (port == null || _pending != null) return null;
    final completer = Completer<TranscriptionResult>();
    _pending = completer;
    port.send(_WorkerWindow(
      Float64List.fromList(window),
      overlapTrimming: overlapTrimming,
      assistScoreAttacks: assistScoreAttacks,
      includeActivations: includeActivations,
      includeNoteHeads: includeNoteHeads,
    ));
    return completer.future;
  }

  @override
  Future<void> stop() async {
    _toWorker?.send(null);
    _toWorker = null;
    _fromWorker?.close();
    _fromWorker = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _pending?.complete(TranscriptionResult.empty);
    _pending = null;
  }
}

class _WorkerStart {
  final SendPort reply;
  final Uint8List model;
  const _WorkerStart(this.reply, this.model);
}

class _WorkerError {
  final String message;
  const _WorkerError(this.message);
}

class _WorkerWindow {
  final Float64List audio;
  final BasicPitchOverlapTrimming overlapTrimming;
  final bool assistScoreAttacks;
  final bool includeActivations;
  final bool includeNoteHeads;
  const _WorkerWindow(this.audio,
      {required this.overlapTrimming,
      required this.assistScoreAttacks,
      required this.includeActivations,
      required this.includeNoteHeads});
}

/// The isolate body: load the model once, then answer windows.
void _workerMain(_WorkerStart start) {
  final inbox = ReceivePort();
  start.reply.send(inbox.sendPort);

  OnnxModel? model;
  bool pooled = false;
  // Stateful, unlike the decoder it wraps: hysteresis has to remember which
  // notes were sounding when the previous window ended, or a note whose
  // activation dips across a window boundary is reported as two notes.
  final tracker = LiveNoteTracker();

  inbox.listen((message) async {
    if (message == null) {
      model?.dispose();
      inbox.close();
      return;
    }
    if (message is! _WorkerWindow) return;
    final stopwatch = Stopwatch()..start();
    try {
      final m = model ??= OnnxModel.fromBytes(start.model);
      if (!pooled) {
        // Once, on the first window: spawning the pool costs isolate
        // startup and weight replication, so it is not worth doing before
        // we know a window is actually coming. A failure here is not fatal
        // — the single-isolate path is the same answer, only slower.
        pooled = true;
        try {
          final workers = poolWorkersFor(cpuCount);
          if (workers > 0) {
            await m.parallelize(workers: workers, poolConv: true);
          }
        } catch (_) {
          // Keep going unpooled rather than failing the mode.
        }
      }

      BasicPitchActivations? activations;
      BasicPitchNoteHeads? noteHeads;
      final overlapThreshold = message.overlapTrimming.threshold;
      final decoded = await decodeBasicPitchWindow(
        m,
        tracker,
        message.audio,
        eventDecoder: overlapThreshold != null || message.assistScoreAttacks
            ? BasicPitchDecoder(
                overlapSustainThreshold: overlapThreshold,
                onsetAssistNoteFloor: message.assistScoreAttacks ? .35 : null,
                startOnsetThreshold: message.assistScoreAttacks ? .65 : null,
              )
            : null,
        onActivations: message.includeNoteHeads && !message.includeActivations
            ? (note, onset) => noteHeads = (
                  note: Float32List.fromList(note),
                  onset: Float32List.fromList(onset)
                )
            : null,
        onFullActivations: message.includeActivations
            ? (note, onset, contour) => activations = (
                  note: Float32List.fromList(note),
                  onset: Float32List.fromList(onset),
                  contour: Float32List.fromList(contour),
                )
            : null,
      );
      stopwatch.stop();
      start.reply.send(TranscriptionResult(decoded.notes, stopwatch.elapsed,
          events: decoded.events,
          basicPitchScoreSettings: (
            overlapTrimming: message.overlapTrimming,
            assistAttacks: message.assistScoreAttacks,
          ),
          activations: activations,
          noteHeads: noteHeads));
    } catch (e) {
      start.reply.send(_WorkerError('$e'));
    }
  });
}
