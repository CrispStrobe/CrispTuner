import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_stub.dart';
import 'package:flutter_tuner/tuner_core.dart';
import 'package:flutter_tuner/transcription.dart';

void main() {
  test('capture clock rejects a mismatched context', () {
    expect(() => verifyCaptureSampleRate(44100), returnsNormally);
    for (final rate in [48000, 96000, 0, double.nan]) {
      expect(() => verifyCaptureSampleRate(rate), throwsStateError);
    }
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
    expect(frames, [[4, 10, 11, 12, 13]]);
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
      actual.addAll(streamed.process(
          Float64List.sublistView(input, offset, offset + count)));
      offset += count;
    }
    expect(actual, expected);
    expect(actual.length, 51);
    streamed.reset();
    expect(streamed.process(input), expected);
  });
}
