// SPDX-License-Identifier: MPL-2.0

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/cello_exercises.dart';
import 'package:flutter_tuner/cello_fingering.dart';
import 'package:flutter_tuner/practice_alignment.dart';
import 'package:flutter_tuner/tunings.dart';

void main() {
  test('double bass scores are written an octave above E–A–D–G targets', () {
    const bass = Instrument.doubleBass;
    final open = buildBowedExercise(bass, CelloExercise.openStrings);
    expect(open.clef, Clef.bass);
    expect(scoreMidiPitches(open), [40, 45, 50, 55, 50, 45, 40]);
    expect(referenceMelody(open)!.map((note) => note.midi),
        [28, 33, 38, 43, 38, 33, 28]);
    final scale = buildBowedExercise(bass, CelloExercise.cMajor);
    expect(scale.keySignature.fifths, 1);
    expect(referenceMelody(scale)!.take(8).map((note) => note.midi),
        [31, 33, 35, 36, 38, 40, 42, 43]);
    final raised = bowedWrittenScore(transposePracticeScore(scale, 2), bass);
    expect(raised.keySignature.fifths, 3);
    expect(referenceMelody(raised)!.first.midi, 33);
    for (final exercise in CelloExercise.values) {
      final score = buildBowedExercise(bass, exercise);
      expect(
          referenceMelody(score)!
              .every((note) => bowedFingering(bass, note.midi) != null),
          isTrue,
          reason: exercise.name);
    }
    expect([
      for (var midi = 28; midi <= 33; midi++) bowedFingering(bass, midi)?.finger
    ], [
      0,
      1,
      1,
      2,
      4,
      0
    ]);
    expect(bowedFingering(bass, 27), isNull);
    expect(bowedFingering(bass, 48), isNull);
  });

  test('violin and viola exercises use their own clefs and open strings', () {
    for (final (instrument, clef, strings, majorFifths) in [
      (Instrument.violin, Clef.treble, [55, 62, 69, 76], 1),
      (Instrument.viola, Clef.alto, [48, 55, 62, 69], 0),
    ]) {
      final open = buildBowedExercise(instrument, CelloExercise.openStrings);
      expect(open.clef, clef);
      final notes = referenceMelody(open)!;
      expect(notes.take(4).map((note) => note.midi), strings);
      expect(notes.map((note) => bowedFingering(instrument, note.midi)?.finger),
          everyElement(0));
      final scale = buildBowedExercise(instrument, CelloExercise.cMajor);
      expect(scale.keySignature.fifths, majorFifths);
      expect(referenceMelody(scale)!.take(8).map((note) => note.midi), [
        for (final degree in [0, 2, 4, 5, 7, 9, 11, 12]) strings.first + degree
      ]);
      for (final exercise in CelloExercise.values) {
        final score = buildBowedExercise(instrument, exercise);
        final melody = referenceMelody(score)!;
        expect(
            score.measures.every((bar) => bar.totalDuration == Fraction(1, 1)),
            isTrue);
        expect(
            melody
                .every((note) => bowedFingering(instrument, note.midi) != null),
            isTrue,
            reason: exercise.name);
      }
    }
  });

  test('first-position fingering distinguishes low and high fingers', () {
    const violin = Instrument.violin;
    expect(bowedFingering(violin, 55)?.finger, 0); // open G3
    for (final (offset, finger) in [
      (1, 1),
      (2, 1),
      (3, 2),
      (4, 2),
      (5, 3),
      (6, 3)
    ]) {
      final fingering = bowedFingering(violin, 55 + offset)!;
      expect(fingering.finger, finger);
      expect(fingering.openString, 55);
    }
    expect(bowedFingering(violin, 62)?.finger, 0); // open D4
    expect(bowedFingering(violin, 83)?.finger, 4); // B5 on E
    expect(bowedFingering(violin, 84), isNull);
    expect(bowedFingering(Instrument.viola, 76)?.openString, 69); // E5 on A
    expect(bowedFingering(Instrument.viola, 47), isNull);
  });

  test('every cello exercise is a complete bass-clef solo score', () {
    for (final exercise in CelloExercise.values) {
      final score = buildCelloExercise(exercise);
      expect(score.clef, Clef.bass, reason: exercise.name);
      expect(score.timeSignature, const TimeSignature(4, 4));
      expect(score.tempo?.quarterBpm, 60);
      expect(
        score.measures.map((bar) => bar.totalDuration),
        everyElement(Fraction(1, 1)),
        reason: exercise.name,
      );
      expect(referenceMelody(score), isNotEmpty, reason: exercise.name);
    }
  });

  test('open strings and first-position scales use the intended cello pitches',
      () {
    List<int> pitches(CelloExercise exercise) => referenceMelody(
          buildCelloExercise(exercise),
        )!
            .map((note) => note.midi)
            .toList();

    expect(pitches(CelloExercise.openStrings), [36, 43, 50, 57, 50, 43, 36]);
    expect(pitches(CelloExercise.cMajor),
        [36, 38, 40, 41, 43, 45, 47, 48, 47, 45, 43, 41, 40, 38, 36]);
    expect(pitches(CelloExercise.dMajor),
        [50, 52, 54, 55, 57, 59, 61, 62, 61, 59, 57, 55, 54, 52, 50]);
    expect(buildCelloExercise(CelloExercise.dMajor).keySignature.fifths, 2);
  });

  test('repeated bows are separate attacks and sustained notes include rests',
      () {
    final bows =
        referenceMelody(buildCelloExercise(CelloExercise.repeatedBows))!;
    expect(bows, hasLength(32));
    expect(bows.take(8).map((note) => note.midi), everyElement(50));
    expect(bows.take(8).map((note) => note.start),
        List.generate(8, (index) => index / 2));
    final sustained =
        referenceMelody(buildCelloExercise(CelloExercise.sustainedNotes))!;
    expect(sustained.map((note) => note.start), [0, 8, 16, 24]);
    expect(sustained.map((note) => note.end), [4, 12, 20, 28]);
  });

  test('minor scales keep their intended degrees when transposed', () {
    const natural = [0, 2, 3, 5, 7, 8, 10];
    const harmonic = [0, 2, 3, 5, 7, 8, 11];
    const melodicAscent = [0, 2, 3, 5, 7, 9, 11];
    for (final (exercise, ascent, descent) in [
      (CelloExercise.aMinor, natural, natural),
      (CelloExercise.aHarmonicMinor, harmonic, harmonic),
      (CelloExercise.aMelodicMinor, melodicAscent, natural),
    ]) {
      final source = buildCelloExercise(exercise);
      for (var shift = -6; shift <= 5; shift++) {
        final root = exercise.scaleTonic! + shift;
        final notes = referenceMelody(transposePracticeScore(source, shift))!;
        expect(
            notes.map((note) => note.midi),
            [
              for (final offset in ascent) root + offset,
              root + 12,
              for (final offset in descent.reversed) root + offset,
            ],
            reason: '${exercise.name} at shift $shift');
        expect(notes.map((note) => celloFingering(note.midi)),
            everyElement(isNotNull));
      }
    }
  });
}
