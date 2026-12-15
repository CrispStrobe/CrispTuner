// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;
import 'dart:typed_data';

import 'fft_real.dart';
import 'pitch_frame.dart' show practiceSilencePower;
import 'tuner_core.dart' show SampleWindowScheduler;

typedef PracticeOnsetCheck = int? Function(
    int modelSample, int earliestSample, int latestSample);

/// Short-window positive spectral flux. The detector never assigns pitch.
class PracticeAudioAttacks {
  const PracticeAudioAttacks(this.samples);

  final List<int> samples;
  static const hop = 256;

  factory PracticeAudioAttacks.detect(List<double> audio, int sampleRate) {
    final tracker = PracticeAudioAttackTracker(sampleRate);
    tracker.add(audio);
    return tracker.finish();
  }

  static bool _isPeak(List<double> scores, int index) {
    const radius = 2;
    for (var i = math.max(0, index - radius);
        i < math.min(scores.length, index + radius + 1);
        i++) {
      if (scores[i] > scores[index] ||
          (i < index && scores[i] == scores[index])) {
        return false;
      }
    }
    return true;
  }

  PracticeOnsetCheck check({required int toleranceSamples, bool snap = false}) {
    return (modelSample, earliestSample, latestSample) {
      final first = math.max(modelSample - toleranceSamples, earliestSample);
      final last = math.min(modelSample + toleranceSamples, latestSample);
      int? closest;
      for (final sample in between(first, last)) {
        if (closest == null ||
            (sample - modelSample).abs() < (closest - modelSample).abs()) {
          closest = sample;
        }
      }
      return closest == null ? null : (snap ? closest : modelSample);
    };
  }

  Iterable<int> between(int first, int last) sync* {
    var low = 0;
    var high = samples.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (samples[middle] < first) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    for (var i = low; i < samples.length && samples[i] <= last; i++) {
      yield samples[i];
    }
  }
}

/// Measures the same centered windows as the file replay without keeping
/// earlier PCM. Segments are independent when the microphone restarts.
class PracticeAudioAttackTracker {
  PracticeAudioAttackTracker(int sampleRate)
      : _bins = math.min(_window ~/ 2, (8000 * _window / sampleRate).ceil()) {
    _resetSegment();
  }

  static const _window = 1024;
  static const _hop = PracticeAudioAttacks.hop;
  static final _padding = Float64List(_window ~/ 2);
  static final _hann = Float64List.fromList(List.generate(
      _window, (i) => .5 - .5 * math.cos(2 * math.pi * i / (_window - 1))));

  final int _bins;
  final _spectrum = RealSpectrum(_window);
  final _signal = Float64List(_window);
  late final _previous = Float64List(_bins);
  final _scores = <double>[];
  final _peaks = <int>[];
  late SampleWindowScheduler _scheduler;
  var _segmentStart = 0;
  var _segmentLength = 0;
  var _floor = 0.0;
  var _previousMagnitude = 0.0;

  void _resetSegment() {
    _scheduler = SampleWindowScheduler(windowSize: _window, hopSize: _hop);
    _scores.clear();
    _previous.fillRange(0, _bins, 0);
    _floor = _previousMagnitude = 0;
    _scheduler.add(_padding, _observe);
  }

  void add(List<double> samples) {
    _segmentLength += samples.length;
    _scheduler.add(samples, _observe);
  }

  void _observe(int end, Float64List window) {
    final center = end - _window;
    if (center >= _segmentLength) return;
    var power = 0.0;
    for (var i = 0; i < _window; i++) {
      final value = window[i];
      _signal[i] = value * _hann[i];
      power += value * value;
    }
    _spectrum.transform(_signal);
    final complex = _spectrum.complex;
    var flux = 0.0;
    var magnitude = 0.0;
    for (var bin = 1; bin < _bins; bin++) {
      final real = complex[2 * bin];
      final imaginary = complex[2 * bin + 1];
      final current = math.sqrt(real * real + imaginary * imaginary);
      flux += math.max(0, current - _previous[bin]);
      magnitude += current;
      _previous[bin] = current;
    }
    final novelty = power / _window < practiceSilencePower || magnitude == 0
        ? 0.0
        : flux / math.max(magnitude, _previousMagnitude);
    _scores.add(novelty - math.max(.06, 1.8 * _floor));
    _floor = .9 * _floor + .1 * novelty;
    _previousMagnitude = magnitude;
  }

  void endSegment() {
    if (_segmentLength == 0) return;
    _scheduler.add(_padding, _observe);
    for (var i = 0; i < _scores.length; i++) {
      if (_scores[i] > 0 && PracticeAudioAttacks._isPeak(_scores, i)) {
        _peaks.add(_segmentStart + i * _hop);
      }
    }
    _segmentStart += _segmentLength;
    _segmentLength = 0;
    _resetSegment();
  }

  PracticeAudioAttacks finish() {
    endSegment();
    return PracticeAudioAttacks(List.of(_peaks));
  }
}
