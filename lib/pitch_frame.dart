import 'dart:collection';
import 'dart:math' as math;

import 'detectors.dart';

const practiceSilencePower = 0.000001;

/// Mean-square power of the hop at the center of a pitch analysis window.
double centeredHopPower(List<double> window, int hopSamples) {
  final span = math.min(hopSamples, window.length);
  final first = (window.length - span) ~/ 2;
  var power = 0.0;
  for (var index = first; index < first + span; index++) {
    power += window[index] * window[index];
  }
  return power / span;
}

/// One pitch analysis on the capture clock, before the display gate or median.
class PitchFrame {
  final int startSample;
  final int endSample;
  final int sampleRate;
  final double? rawHz;
  final double? refinedHz;
  final bool voiced;
  final double confidence;
  final double rms;

  const PitchFrame._({
    required this.startSample,
    required this.endSample,
    required this.sampleRate,
    required this.rawHz,
    required this.refinedHz,
    required this.voiced,
    required this.confidence,
    required this.rms,
  });

  /// The center of the half-open analysis window on the capture clock.
  double get timeSeconds => (startSample + endSample) / (2 * sampleRate);
}

/// One analysis frame in take coordinates, with the detector and display
/// gate that were active when it was recorded.
class TakePitchFrame {
  const TakePitchFrame({
    required this.analysis,
    required this.offset,
    required this.segmentStart,
    required this.detector,
    required this.acceptedForTuning,
  });

  final PitchFrame analysis;
  final int offset;
  final int segmentStart;
  final DetectorKind detector;
  final bool acceptedForTuning;

  int get startSample => analysis.startSample + offset;
  int get endSample => analysis.endSample + offset;
  int get centerSample => (startSample + endSample) ~/ 2;
}

/// Retains the analysis of a bounded practice take without retaining PCM.
class TakePitchTrace {
  TakePitchTrace({required this.capacity});

  final int capacity;
  final _frames = <TakePitchFrame>[];

  bool get isNotEmpty => _frames.isNotEmpty;
  List<TakePitchFrame> get frames => UnmodifiableListView(_frames);

  void add(
    PitchFrame frame, {
    required DetectorKind detector,
    required bool acceptedForTuning,
    int offset = 0,
    int segmentStart = 0,
  }) {
    if (_frames.length >= capacity) return;
    _frames.add(TakePitchFrame(
      analysis: frame,
      offset: offset,
      segmentStart: segmentStart,
      detector: detector,
      acceptedForTuning: acceptedForTuning,
    ));
  }

  void clear() => _frames.clear();
}

/// Receives one frame for every scheduled analysis, including rejected frames.
/// A session may outlive this rolling buffer, so consumers should use the
/// returned frame as it arrives if they need to keep a longer analysis.
class PitchFrameBuffer {
  PitchFrameBuffer({this.capacity = 256}) {
    if (capacity <= 0) throw ArgumentError.value(capacity, 'capacity');
  }

  final int capacity;
  final _frames = Queue<PitchFrame>();

  List<PitchFrame> get frames => List.unmodifiable(_frames);

  PitchFrame add(
    List<double> samples, {
    required int endSample,
    required int sampleRate,
    required PitchEstimate estimate,
    required double refinedHz,
  }) {
    if (samples.isEmpty || endSample < samples.length || sampleRate <= 0) {
      throw ArgumentError('Invalid pitch analysis window or sample rate');
    }
    double? validFrequency(double hz) => hz.isFinite && hz > 0 ? hz : null;
    var power = 0.0;
    for (final sample in samples) {
      power += sample * sample;
    }
    final frame = PitchFrame._(
      startSample: endSample - samples.length,
      endSample: endSample,
      sampleRate: sampleRate,
      rawHz: validFrequency(estimate.frequency),
      refinedHz: validFrequency(refinedHz),
      voiced: estimate.pitched,
      confidence: estimate.probability,
      rms: math.sqrt(power / samples.length),
    );
    if (_frames.length == capacity) _frames.removeFirst();
    _frames.addLast(frame);
    return frame;
  }

  void clear() => _frames.clear();
}
