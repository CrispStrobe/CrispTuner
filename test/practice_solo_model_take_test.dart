// SPDX-License-Identifier: MPL-2.0

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/practice_solo_model_take.dart';
import 'package:flutter_tuner/transcription.dart';

void main() {
  const hop = BasicPitchGeometry.frameHop * 2;
  const bins = BasicPitchGeometry.noteBins;
  final head = Float32List(BasicPitchGeometry.frames * bins);
  for (var frame = 0; frame < BasicPitchGeometry.frames; frame++) {
    head[frame * bins + 51 - BasicPitchGeometry.lowestMidi] = .86;
  }
  final heads = (note: head, onset: Float32List(head.length));

  test('paused same-pitch attacks stay separate with late model windows', () {
    for (final boundary in [hop * 8, hop * 9 + 1]) {
      const resumedLength = hop * 9;
      final take = PracticeSoloModelTake(sampleLimit: 44100, sampleRate: 44100);
      take.addAudio(Float64List(boundary), segmentStart: 0);
      take.endSegment(0);
      take.addAudio(Float64List(resumedLength), segmentStart: boundary);
      take.endSegment(boundary);

      void archive(int segmentStart, int length) {
        final modeled = length - length.remainder(2);
        final end = segmentStart + modeled;
        take.addWindow(heads,
            windowStart: end - 2 * BasicPitchGeometry.windowSamples,
            captureStart: segmentStart,
            captureEnd: end,
            segmentStart: segmentStart,
            midiShift: 1);
      }

      // The first window may finish while another segment already exists.
      archive(boundary, resumedLength);
      archive(0, boundary);
      expect(take.hasData, isTrue);
      final result = take.decode(boundary + resumedLength);
      expect(result.notes.map((note) => (note.midi, note.start, note.end)), [
        (50, 0, boundary - boundary.remainder(2)),
        (50, boundary, boundary + resumedLength),
      ]);
      expect(result.coverage, [
        if (boundary.isOdd) (start: 0, end: boundary - 1),
        (start: boundary.isOdd ? boundary : 0, end: boundary + resumedLength),
      ]);
    }
  });

  test('coverage tracks valid silent heads, gaps and exact sample limits', () {
    final take = PracticeSoloModelTake(sampleLimit: 44100, sampleRate: 44100);
    take.addAudio(Float32List(9 * hop), segmentStart: 0);
    final silence = Float32List(head.length);

    void add(int start, int end, Float32List note) {
      take.addWindow((note: note, onset: silence),
          windowStart: 0,
          captureStart: start,
          captureEnd: end,
          segmentStart: 0,
          midiShift: 0);
    }

    add(1, 2 * hop + 10, silence);
    add(2 * hop, 2 * hop + 20, silence);
    add(3 * hop, 5 * hop, Float32List(0));
    add(5 * hop, 9 * hop + 10, silence);

    final result = take.decode(8 * hop + 10);
    expect(result.notes, isEmpty);
    expect(result.coverage, [
      (start: hop, end: 2 * hop + 20),
      (start: 5 * hop, end: 8 * hop + 10),
    ]);
  });
}
