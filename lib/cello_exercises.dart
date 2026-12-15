// SPDX-License-Identifier: MPL-2.0

import 'package:crisp_notation/crisp_notation.dart';

import 'cello_fingering.dart';
import 'tunings.dart';

enum CelloExercise {
  openStrings,
  cMajor(36),
  dMajor(50),
  aMinor(45),
  aHarmonicMinor(45),
  aMelodicMinor(45),
  intervals,
  stringCrossings,
  repeatedBows,
  sustainedNotes;

  const CelloExercise([this.scaleTonic]);

  final int? scaleTonic;
}

/// Sounding scale tonic, or the open string the interval exercise returns to.
int bowedExerciseTonic(Instrument instrument, CelloExercise exercise) {
  if (instrument == Instrument.doubleBass) {
    return switch (exercise) {
      CelloExercise.cMajor => 31, // G1
      CelloExercise.dMajor => 33, // A1
      CelloExercise.aMinor ||
      CelloExercise.aHarmonicMinor ||
      CelloExercise.aMelodicMinor =>
        28, // E1
      _ => 38, // D2
    };
  }
  return (exercise.scaleTonic ?? 50) + bowedExerciseShift(instrument);
}

Score buildBowedExercise(Instrument instrument, CelloExercise exercise) {
  if (instrument == Instrument.doubleBass) {
    final fifths = switch (exercise) {
      CelloExercise.cMajor => 1,
      CelloExercise.dMajor => 3,
      CelloExercise.aMinor ||
      CelloExercise.aHarmonicMinor ||
      CelloExercise.aMelodicMinor =>
        1,
      CelloExercise.intervals => 2,
      _ => 0,
    };
    return bowedWrittenScore(
        _buildExercise(exercise, bowedOpenStrings(instrument),
            bowedExerciseTonic(instrument, exercise), fifths),
        instrument);
  }
  final cello = buildCelloExercise(exercise);
  final shift = bowedExerciseShift(instrument);
  if (shift == 0) return cello;
  final score = transposePracticeScore(cello, shift);
  final key = exercise.scaleTonic != null || exercise == CelloExercise.intervals
      ? score.keySignature
      : const KeySignature(0);
  return score.copyWith(
    clef: instrument == Instrument.violin ? Clef.treble : Clef.alto,
    keySignature: key,
  );
}

/// Original solo exercises for standard cello tuning and first position.
Score buildCelloExercise(CelloExercise exercise) => _buildExercise(
      exercise,
      bowedOpenStrings(Instrument.cello),
      exercise.scaleTonic ?? 50,
      exercise == CelloExercise.dMajor || exercise == CelloExercise.intervals
          ? 2
          : 0,
    );

Score _buildExercise(
    CelloExercise exercise, List<int> strings, int tonic, int fifths) {
  final [low, lower, upper, high] = strings;
  const quarter = NoteDuration.quarter;
  const half = NoteDuration.half;
  const whole = NoteDuration.whole;
  const eighth = NoteDuration.eighth;

  const major = [0, 2, 4, 5, 7, 9, 11];
  const naturalMinor = [0, 2, 3, 5, 7, 8, 10];
  const harmonicMinor = [0, 2, 3, 5, 7, 8, 11];
  const ascendingMelodic = [0, 2, 3, 5, 7, 9, 11];
  List<int> scale(List<int> ascent, [List<int>? descent]) {
    return [
      for (final offset in ascent) tonic + offset,
      tonic + 12,
      for (final offset in (descent ?? ascent).reversed) tonic + offset,
    ];
  }

  final (pitches, duration) = switch (exercise) {
    CelloExercise.openStrings => (
        [low, lower, upper, high, upper, lower, low],
        half
      ),
    CelloExercise.cMajor || CelloExercise.dMajor => (scale(major), quarter),
    CelloExercise.aMinor => (scale(naturalMinor), quarter),
    CelloExercise.aHarmonicMinor => (scale(harmonicMinor), quarter),
    CelloExercise.aMelodicMinor => (
        scale(ascendingMelodic, naturalMinor),
        quarter
      ),
    CelloExercise.intervals => (
        [
          for (final offset in [2, 4, 5, 7, 7, 5, 4, 2]) ...[
            tonic,
            tonic + offset
          ]
        ],
        quarter
      ),
    CelloExercise.stringCrossings => (
        [
          for (final (a, b) in [
            (low, lower),
            (lower, upper),
            (upper, high)
          ]) ...[a, b, a, b, b, a, b, a],
        ],
        quarter
      ),
    CelloExercise.repeatedBows => (
        [
          for (final string in [upper, high, lower, low])
            ...List.filled(8, string)
        ],
        eighth
      ),
    CelloExercise.sustainedNotes => ([upper, high, lower, low], whole),
  };
  final length = duration.toFraction();
  final count = length.denominator ~/ length.numerator;
  final measures = <Measure>[];
  for (var start = 0; start < pitches.length; start += count) {
    measures.add(Measure([
      for (var i = start; i < start + count; i++)
        if (i < pitches.length)
          NoteElement(
            id: 'exercise-$i',
            pitches: [Pitch.fromMidi(pitches[i])],
            duration: duration,
          )
        else
          RestElement(duration),
    ]));
    if (exercise == CelloExercise.sustainedNotes &&
        start + count < pitches.length) {
      measures.add(const Measure([RestElement(whole)]));
    }
  }
  return Score(
    clef: Clef.bass,
    timeSignature: const TimeSignature(4, 4),
    keySignature: KeySignature(fifths),
    tempo: const Tempo(60),
    measures: List.unmodifiable(measures),
  );
}
