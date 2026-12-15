import 'dart:math' as math;
import 'dart:typed_data';

import 'fft_real.dart';
import 'pitch_frame.dart';

/// Causal evidence for a new bow stroke on a held pitch. Broad bands limit
/// sensitivity to individual harmonics moving between bins during vibrato.
class BowAttackDetector {
  static const _size = 1024;
  static const _bandEdges = [250, 500, 1000, 2000, 4000, 8000];
  static const _firstAttackBand = 3; // 1 kHz and up

  late final _spectrum = RealSpectrum(_size);
  late final _signal = Float64List(_size);
  late final _hann = Float64List.fromList(List.generate(
      _size, (i) => 0.5 - 0.5 * math.cos(2 * math.pi * i / (_size - 1))));
  final _bands = Float64List(_bandEdges.length);
  final _previous = Float64List(_bandEdges.length);
  bool _hasPrevious = false;
  double _previousPower = 0;
  double _fluxFloor = 0;
  double _periodicity = 0;

  void clear() {
    _hasPrevious = false;
    _previousPower = 0;
    _fluxFloor = 0;
    _periodicity = 0;
  }

  /// Detect positive spectral flux normalized by the frame's total energy.
  /// Require corroborating energy or periodicity evidence for moderate flux.
  bool observe(PitchFrame frame, List<double> samples, double centerPower) {
    final take = math.min(_size, samples.length);
    final start = (samples.length - take) ~/ 2;
    for (var i = 0; i < _size; i++) {
      _signal[i] = i < take ? samples[start + i] * _hann[i] : 0;
    }
    _spectrum.transform(_signal);
    _bands.fillRange(0, _bands.length, 0);

    final spectrum = _spectrum.complex;
    var total = 0.0;
    var band = 0;
    final binHz = frame.sampleRate / _size;
    for (var bin = 1; bin < _size ~/ 2; bin++) {
      final hz = bin * binHz;
      while (band < _bandEdges.length && hz >= _bandEdges[band]) {
        band++;
      }
      if (band == _bandEdges.length) break;
      final re = spectrum[bin * 2];
      final im = spectrum[bin * 2 + 1];
      final energy = re * re + im * im;
      total += energy;
      _bands[band] += energy;
    }
    var flux = 0.0;
    for (var i = 0; i < _bands.length; i++) {
      final normalized = total > 0 ? _bands[i] / total : 0.0;
      if (_hasPrevious && i >= _firstAttackBand) {
        flux += math.max(0, normalized - _previous[i]);
      }
      _previous[i] = normalized;
    }

    final confidence = frame.voiced ? frame.confidence : 0.0;
    final periodicityDip = confidence + 0.10 < _periodicity;
    final energyRise = centerPower >= _previousPower * 1.4;
    final attack = _hasPrevious &&
        centerPower >= _previousPower * 0.7 &&
        flux >= math.max(0.08, 4 * _fluxFloor) &&
        (periodicityDip || energyRise || flux >= 0.20);
    _fluxFloor = 0.88 * _fluxFloor + 0.12 * flux;
    _periodicity =
        _hasPrevious ? 0.8 * _periodicity + 0.2 * confidence : confidence;
    _previousPower = centerPower;
    _hasPrevious = true;
    return attack;
  }
}
