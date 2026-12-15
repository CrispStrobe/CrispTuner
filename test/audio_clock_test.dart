import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_stub.dart';
import 'package:flutter_tuner/band_limited_resampler.dart';
import 'package:flutter_tuner/crispasr_notes.dart';
import 'package:flutter_tuner/tuner_core.dart';
import 'package:flutter_tuner/transcription.dart';

void main() {
  test('capture clock accepts integral rates and rejects invalid ones', () {
    expect(readCaptureSampleRate(44100), 44100);
    expect(readCaptureSampleRate(48000), 48000);
    for (final rate in [44100.5, 0, double.nan, double.infinity]) {
      expect(() => readCaptureSampleRate(rate), throwsStateError);
    }
  });

  test(
      'streamed conversion matches a complete window at capture and model rates',
      () {
    final input =
        Float64List.fromList(List.generate(2049, (i) => math.sin(i / 7)));
    for (final (source, target) in [
      (48000, 44100),
      (22050, 16000),
      (44100, 48000),
      (44100, 44100),
    ]) {
      final converter = BandLimitedResampler(source, target);
      final batch = converter.convert(input);
      final stream = converter.stream();
      final streamed = <double>[];
      var offset = 0;
      for (final count in [0, 1, 0, 106, 23, 1, 1918]) {
        streamed.addAll(
            stream.add(Float64List.sublistView(input, offset, offset + count)));
        offset += count;
      }
      streamed.addAll(stream.finish());
      expect(streamed, batch, reason: '$source Hz → $target Hz');
      expect(streamed.length, input.length * target ~/ source);
      expect(stream.finish(), isEmpty);
      expect(() => stream.add([1]), throwsStateError);
    }
  });

  test('model resampling retains in-band pitch and rejects aliased energy', () {
    Float64List tone(double hz) => Float64List.fromList(List.generate(
          22050,
          (i) => math.sin(2 * math.pi * hz * i / 22050),
        ));
    final wanted = toModelRate(tone(1000), 16000);
    final rejected = toModelRate(tone(9600), 16000);
    expect(wanted.length, 16000);
    expect(rejected.length, 16000);
    var error = 0.0;
    var alias = 0.0;
    for (var i = 100; i < 15900; i++) {
      final expected = math.sin(2 * math.pi * 1000 * i / 16000);
      error = math.max(error, (wanted[i] - expected).abs());
      alias = math.max(alias, rejected[i].abs());
    }
    expect(error, lessThan(0.001));
    expect(alias, lessThan(0.001)); // At least 60 dB of stopband rejection.
    expect(
        toModelRate(Float64List.fromList([0.25, -0.5]), 22050), [0.25, -0.5]);
  });

  test('identical analysis windows and timestamps for arbitrary callbacks', () {
    final input = Float64List.fromList(List.generate(25, (i) => i.toDouble()));
    List<List<double>> run(List<int> chunks) {
      final scheduler = SampleWindowScheduler(windowSize: 8, hopSize: 3);
      final frames = <List<double>>[];
      var offset = 0;
      for (final count in chunks) {
        scheduler.add(Float64List.sublistView(input, offset, offset + count),
            (end, window) => frames.add([end.toDouble(), ...window]));
        offset += count;
      }
      expect(scheduler.samplesReceived, 25);
      return frames;
    }

    final whole = run([25]);
    expect(whole.map((frame) => frame.first), [8, 11, 14, 17, 20, 23]);
    for (final frame in whole) {
      final end = frame.first.toInt();
      expect(frame.sublist(1), input.sublist(end - 8, end));
    }
    expect(run([1, 0, 7, 2, 1, 14]), whole);
    expect(run(List.filled(25, 1)), whole);
  });

  test('reset discards previous samples and restarts the sample clock', () {
    final scheduler = SampleWindowScheduler(windowSize: 4, hopSize: 2);
    final frames = <List<double>>[];
    void collect(int end, Float64List window) =>
        frames.add([end.toDouble(), ...window]);
    scheduler.add([1, 2, 3], collect);
    expect(frames, isEmpty);
    scheduler.clear();
    scheduler.add([10, 11, 12, 13, 14], collect);
    expect(frames, [
      [4, 10, 11, 12, 13]
    ]);
    scheduler.add([15], collect);
    expect(frames.last, [6, 12, 13, 14, 15]);
  });

  test('halfband keeps phase and samples across odd callback partitions', () {
    final input = Float64List.fromList(List.generate(103, (i) => (i % 7) / 7));
    final expected = Halfband().process(input);
    final streamed = Halfband();
    final actual = <double>[];
    var offset = 0;
    for (final count in [1, 2, 7, 19, 1, 73]) {
      actual.addAll(streamed
          .process(Float64List.sublistView(input, offset, offset + count)));
      offset += count;
    }
    expect(actual, expected);
    expect(actual.length, 51);
    streamed.reset();
    expect(streamed.process(input), expected);
  });
}
