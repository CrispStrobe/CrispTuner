// SPDX-License-Identifier: MPL-2.0
import 'dart:math' as math;
import 'dart:typed_data';

/// Windowed-sinc conversion with a shared filter table for repeated windows.
/// Output sample zero is centered on input sample zero. Each complete
/// conversion emits floor(input length * output rate / input rate) samples.
class BandLimitedResampler {
  BandLimitedResampler(this.inputRate, this.outputRate) {
    if (inputRate <= 0 || outputRate <= 0) {
      throw ArgumentError('Sample rates must be positive');
    }
    final cutoff = math.min(1.0, outputRate / inputRate) * 0.94;
    _radius = (24 / cutoff).ceil();
    final period = outputRate ~/ inputRate.gcd(outputRate);
    _phaseCount = math.min(period, 1024);
    _filters = List.generate(_phaseCount, (phase) {
      final fraction = phase / _phaseCount;
      final taps = Float64List(2 * _radius);
      var sum = 0.0;
      for (var i = 0; i < taps.length; i++) {
        final x = i - _radius + 1 - fraction;
        final angle = math.pi * x / _radius;
        final window =
            0.42 + 0.5 * math.cos(angle) + 0.08 * math.cos(2 * angle);
        final sinc =
            x == 0 ? cutoff : math.sin(math.pi * cutoff * x) / (math.pi * x);
        taps[i] = sinc * window;
        sum += taps[i];
      }
      for (var i = 0; i < taps.length; i++) {
        taps[i] /= sum;
      }
      return taps;
    }, growable: false);
  }

  final int inputRate;
  final int outputRate;
  late final int _radius;
  late final int _phaseCount;
  late final List<Float64List> _filters;

  Float32List convert(List<double> input) {
    if (inputRate == outputRate) return Float32List.fromList(input);
    return _render(input, 0, input.length, 0, _count(input.length));
  }

  StreamingResampler stream() => StreamingResampler._(this);

  int _count(int inputCount) => inputCount * outputRate ~/ inputRate;

  Float32List _render(
      List<double> samples, int first, int end, int from, int to) {
    final output = Float32List(to - from);
    for (var i = from; i < to; i++) {
      final position = i * inputRate;
      final center = position ~/ outputRate;
      final phase = (position % outputRate) * _phaseCount ~/ outputRate;
      final taps = _filters[phase];
      final start = center - _radius + 1;
      var sum = 0.0;
      for (var tap = 0; tap < taps.length; tap++) {
        final index = (start + tap).clamp(0, end - 1) - first;
        sum += taps[tap] * samples[index];
      }
      output[i - from] = sum;
    }
    return output;
  }
}

/// Preserves filter history and fractional phase across arbitrary input chunks.
/// Call [finish] to emit the final samples using edge extension. The stream
/// holds only the samples needed to filter the next chunk.
class StreamingResampler {
  StreamingResampler._(this._converter);

  final BandLimitedResampler _converter;
  final _buffer = <double>[];
  int _first = 0;
  int _written = 0;
  bool _finished = false;

  Float32List add(List<double> input) {
    if (_finished) throw StateError('Resampler already finished');
    if (_converter.inputRate == _converter.outputRate) {
      return Float32List.fromList(input);
    }
    _buffer.addAll(input);
    final end = _first + _buffer.length;
    final ready = math.max(0, end - _converter._radius);
    // An output is ready only when its rightmost input tap has arrived.
    final readyOutputs =
        (ready * _converter.outputRate + _converter.inputRate - 1) ~/
            _converter.inputRate;
    final output =
        _through(math.min(readyOutputs, _converter._count(end)), end);
    final nextCenter = _written * _converter.inputRate ~/ _converter.outputRate;
    final keepFrom = (nextCenter - _converter._radius + 1).clamp(_first, end);
    _buffer.removeRange(0, keepFrom - _first);
    _first = keepFrom;
    return output;
  }

  Float32List finish() {
    if (_finished) return Float32List(0);
    _finished = true;
    final end = _first + _buffer.length;
    final output = _through(_converter._count(end), end);
    _buffer.clear();
    return output;
  }

  Float32List _through(int to, int end) {
    final output = _converter._render(_buffer, _first, end, _written, to);
    _written = to;
    return output;
  }
}
