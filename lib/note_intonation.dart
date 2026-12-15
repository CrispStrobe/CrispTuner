import 'dart:math' as math;

typedef PitchObservation = ({int end, int midi, double cents});

typedef VibratoEstimate = ({double rateHz, double widthCents});

/// Statistics from the measured, isolated part of a recognized note.
class NoteIntonation {
  static const minObservations = 3;
  final double centerCents;
  final double spreadCents;
  final double measuredSeconds;
  final double inTuneFraction;
  final double? driftCents;
  final double? stableAfterSeconds;
  final VibratoEstimate? vibrato;

  const NoteIntonation._({
    required this.centerCents,
    required this.spreadCents,
    required this.measuredSeconds,
    required this.inTuneFraction,
    required this.driftCents,
    required this.stableAfterSeconds,
    required this.vibrato,
  });

  static double? center(List<PitchObservation> points) =>
      centerOfCents(points.map((point) => point.cents));

  static double? centerOfCents(Iterable<double> cents) {
    final sorted = cents.toList();
    return sorted.length < minObservations
        ? null
        : _percentile(sorted..sort(), 0.5);
  }

  /// Each observation represents one analysis hop. Gaps contribute neither
  /// to in-tune time nor to the consecutive samples needed for stability.
  static NoteIntonation? measure(
    List<PitchObservation> points, {
    required int noteStart,
    required int noteEnd,
    required int sampleRate,
    required int hopSamples,
    required int windowSamples,
    required double tolerance,
  }) {
    if (points.length < minObservations) return null;
    final sorted = _sortedCents(points);
    final firstThird = noteStart + (noteEnd - noteStart) ~/ 3;
    final lastThird = noteEnd - (noteEnd - noteStart) ~/ 3;
    final early = <double>[];
    final late = <double>[];
    var longestStart = 0;
    var longestEnd = 0;
    var runStart = 0;
    var stableRun = 0;
    var within = 0;
    double? stableAfter;
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final contiguous = i > 0 && point.end - points[i - 1].end == hopSamples;
      if (!contiguous) {
        runStart = i;
        stableRun = 0;
      }
      if (i - runStart > longestEnd - longestStart) {
        longestStart = runStart;
        longestEnd = i;
      }
      final center = point.end - windowSamples ~/ 2;
      if (center <= firstThird) early.add(point.cents);
      if (center >= lastThird) late.add(point.cents);
      if (point.cents.abs() <= tolerance) {
        within++;
        stableRun++;
        if (stableAfter == null && stableRun * hopSamples >= sampleRate / 10) {
          final first = points[i - stableRun + 1].end - windowSamples ~/ 2;
          stableAfter =
              math.max(0, first - hopSamples ~/ 2 - noteStart) / sampleRate;
        }
      } else {
        stableRun = 0;
      }
    }
    return NoteIntonation._(
      centerCents: _percentile(sorted, 0.5),
      spreadCents: _percentile(sorted, 0.9) - _percentile(sorted, 0.1),
      measuredSeconds: points.length * hopSamples / sampleRate,
      inTuneFraction: within / points.length,
      driftCents: early.length >= 3 && late.length >= 3
          ? _percentile(late..sort(), 0.5) - _percentile(early..sort(), 0.5)
          : null,
      stableAfterSeconds: stableAfter,
      vibrato:
          _vibrato(points, longestStart, longestEnd, sampleRate / hopSamples),
    );
  }
}

List<double> _sortedCents(List<PitchObservation> points) =>
    [for (final p in points) p.cents]..sort();

double _percentile(List<double> sorted, double fraction) {
  final position = (sorted.length - 1) * fraction;
  final index = position.floor();
  final upper = sorted[position.ceil()];
  return sorted[index] + (upper - sorted[index]) * (position - index);
}

/// A cycle must repeat at least three times in a contiguous region after
/// removing a linear trend. The width is the detrended 10th-to-90th span.
VibratoEstimate? _vibrato(
    List<PitchObservation> points, int start, int end, double framesPerSecond) {
  final count = end - start + 1;
  if (count < (framesPerSecond * 0.5).ceil()) return null;

  final meanIndex = (count - 1) / 2;
  var sum = 0.0;
  var covariance = 0.0;
  var variance = 0.0;
  for (var i = 0; i < count; i++) {
    final cents = points[start + i].cents;
    final offset = i - meanIndex;
    sum += cents;
    covariance += cents * offset;
    variance += offset * offset;
  }
  final mean = sum / count;
  final slope = covariance / variance;
  final detrended = [
    for (var i = 0; i < count; i++)
      points[start + i].cents - mean - slope * (i - meanIndex),
  ];
  final sorted = List<double>.of(detrended)..sort();
  final width = _percentile(sorted, 0.9) - _percentile(sorted, 0.1);
  if (width < 10) return null;

  final minLag = math.max(2, (framesPerSecond / 9).floor());
  final maxLag = math.min((framesPerSecond / 3).ceil(), count ~/ 3);
  if (minLag > maxLag) return null;
  final correlations = [
    for (var lag = minLag - 1; lag <= maxLag + 1; lag++)
      _correlation(detrended, lag),
  ];
  for (var i = 1; i < correlations.length - 1; i++) {
    final left = correlations[i - 1];
    final peak = correlations[i];
    final right = correlations[i + 1];
    if (peak < 0.7 || peak <= left || peak < right) continue;
    final correction = (left - right) / (2 * (left - 2 * peak + right));
    final rate = framesPerSecond / (minLag + i - 1 + correction);
    if (rate >= 3 && rate <= 9) return (rateHz: rate, widthCents: width);
  }
  return null;
}

double _correlation(List<double> values, int lag) {
  var cross = 0.0;
  var first = 0.0;
  var second = 0.0;
  for (var i = lag; i < values.length; i++) {
    final a = values[i - lag];
    final b = values[i];
    cross += a * b;
    first += a * a;
    second += b * b;
  }
  return first == 0 || second == 0 ? 0 : cross / math.sqrt(first * second);
}
