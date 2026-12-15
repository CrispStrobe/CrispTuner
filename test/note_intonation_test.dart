import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/note_intonation.dart';

const rate = 44100;
const hop = 1024;
const window = 4096;

NoteIntonation? measure(List<PitchObservation> points, int frames,
        {double tolerance = 5}) =>
    NoteIntonation.measure(
      points,
      noteStart: 0,
      noteEnd: frames * hop + window,
      sampleRate: rate,
      hopSamples: hop,
      windowSamples: window,
      tolerance: tolerance,
    );

PitchObservation point(int frame, double cents) =>
    (end: window + frame * hop, midi: 50, cents: cents);

void main() {
  test('reports spread, drift and measured time against the chosen tolerance',
      () {
    final points = [
      for (var i = 0; i < 30; i++) point(i, i < 15 ? 0 : 8),
    ];
    final stats = measure(points, 30)!;
    expect(stats.centerCents, 4);
    expect(stats.spreadCents, 8);
    expect(stats.driftCents, 8);
    expect(stats.inTuneFraction, .5);
    expect(stats.measuredSeconds, 30 * hop / rate);
    expect(stats.stableAfterSeconds, (window ~/ 2 - hop ~/ 2) / rate);
    expect(measure(points, 30, tolerance: 10)!.inTuneFraction, 1);
    expect(stats.vibrato, isNull);
  });

  test('unmeasured gaps break a stable hold and stay out of measured time', () {
    final points = [
      for (final frame in [0, 1, 2, 4, 5, 6, 8, 9]) point(frame, 0),
    ];
    final stats = measure(points, 10)!;
    expect(stats.inTuneFraction, 1);
    expect(stats.measuredSeconds, 8 * hop / rate);
    expect(stats.stableAfterSeconds, isNull);
    expect(measure(points.take(2).toList(), 10), isNull);
  });

  test('identifies vibrato in a continuous contour after removing drift', () {
    final points = [
      for (var i = 0; i < 65; i++)
        point(i, 20 * math.sin(2 * math.pi * 5 * i * hop / rate) + i * .12),
    ];
    final stats = measure(points, 65)!;
    expect(stats.vibrato?.rateHz, closeTo(5, .15));
    expect(stats.vibrato?.widthCents, closeTo(38, 4));
    final gapped = [for (var i = 0; i < points.length; i += 2) points[i]];
    expect(measure(gapped, 65)!.vibrato, isNull);
  });
}
