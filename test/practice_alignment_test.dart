// SPDX-License-Identifier: MPL-2.0

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/intonation_history.dart';
import 'package:flutter_tuner/practice_alignment.dart';

List<ReferenceNote> _melody(List<int> pitches) => [
      for (final (index, midi) in pitches.indexed)
        (midi: midi, start: index.toDouble(), end: index + 0.5),
    ];

PracticedNote _played(int midi, int ms, {double? cents}) =>
    PracticedNote(midi, -1, ms, ms + 100, cents, 0);

void main() {
  test('aligns an extra attack, substitution and missed note in order', () {
    final result = alignPracticeNotes(
      _melody([50, 52, 53, 55, 57, 59, 60]),
      [
        _played(50, 400),
        _played(52, 1250),
        _played(48, 1690),
        _played(54, 2100),
        _played(55, 2980),
        _played(59, 4550),
        _played(60, 5280),
      ],
      sampleRate: 1000,
    )!;
    expect(result.map((row) => row.kind), [
      ComparisonKind.matched,
      ComparisonKind.matched,
      ComparisonKind.added,
      ComparisonKind.substituted,
      ComparisonKind.matched,
      ComparisonKind.missed,
      ComparisonKind.matched,
      ComparisonKind.matched,
    ]);
  });

  test('reports an onset relative to changing local tempo and retains cents',
      () {
    final take = [
      _played(50, 430),
      _played(52, 1430),
      _played(53, 2430, cents: -8.5),
      _played(55, 3230),
      _played(57, 3980),
      _played(59, 4680),
    ];
    final rows = alignPracticeNotes(
      _melody([50, 52, 53, 55, 57, 59]),
      take,
      sampleRate: 1000,
    )!;
    expect(rows.every((row) => row.kind == ComparisonKind.matched), isTrue);
    expect(rows[2].onsetErrorSeconds, closeTo(0.1, 0.000001));
    expect(rows[2].played, same(take[2]));
    expect(rows[2].played!.cents, -8.5);
    expect(rows.first.onsetErrorSeconds, isNull);
    expect(rows.last.onsetErrorSeconds, isNull);
  });

  test('a distant attack during a rest does not replace a missed note', () {
    const melody = [
      (midi: 50, start: 0.0, end: 0.5),
      (midi: 52, start: 1.0, end: 1.5),
      (midi: 53, start: 4.0, end: 4.5),
    ];
    final take = [_played(50, 300), _played(61, 3100), _played(53, 4300)];
    final rows = alignPracticeNotes(melody, take, sampleRate: 1000)!;
    expect(rows.where((row) => row.expected?.midi == 52).single.kind,
        ComparisonKind.missed);
    expect(rows.where((row) => row.played?.midi == 61).single.kind,
        ComparisonKind.added);
    final covered = alignPracticeNotes(
      [
        melody.first,
        (midi: 52, start: 1.0, end: 3.0),
        melody.last,
      ],
      take,
      sampleRate: 1000,
    )!;
    expect(covered.where((row) => row.expected?.midi == 52).single.kind,
        ComparisonKind.substituted);
  });

  test('a skipped model interval leaves an expected attack unassessed', () {
    final result = alignPracticeNotes(
      _melody([50, 52, 53]),
      [_played(50, 500), _played(53, 2500)],
      sampleRate: 1000,
      modelCoverage: [(start: 0, end: 1000), (start: 2000, end: 3000)],
    )!;
    expect(result[1].kind, ComparisonKind.unassessed);
  });

  test('compares duration against the local pulse and skips uncovered spans',
      () {
    final melody = _melody([50, 52, 53]);
    final notes = [
      _played(50, 400),
      const PracticedNote(52, -1, 1500, 1950, null, 0),
      _played(53, 2800),
    ];
    final rows = alignPracticeNotes(melody, notes, sampleRate: 1000)!;
    expect(rows[1].onsetErrorSeconds, closeTo(-0.1, 0.000001));
    expect(rows[1].durationErrorSeconds, closeTo(-0.15, 0.000001));
    expect(rows.first.durationErrorSeconds, isNull);
    final incomplete = alignPracticeNotes(
      melody,
      notes,
      sampleRate: 1000,
      modelCoverage: [(start: 0, end: 2000), (start: 2100, end: 3000)],
    )!;
    expect(incomplete[1].onsetErrorSeconds, closeTo(-0.1, 0.000001));
    expect(incomplete[1].durationErrorSeconds, isNull);
  });

  test('repeats restore the tempo and preserve rests without element IDs', () {
    NoteElement note(int midi) => NoteElement(
        pitches: [Pitch.fromMidi(midi)], duration: NoteDuration.quarter);
    final score = Score(
      clef: Clef.bass,
      tempo: const Tempo(60),
      timeSignature: const TimeSignature(2, 4),
      measures: [
        Measure([note(50), const RestElement(NoteDuration.quarter)],
            startRepeat: true),
        Measure([note(52)], endRepeat: true, tempoChange: const Tempo(120)),
        Measure([note(53)]),
      ],
    );
    final played = referenceMelody(score)!;
    expect(played.map((note) => note.midi), [50, 52, 50, 52, 53]);
    expect(played.map((note) => note.start), [0, 2, 2.5, 4.5, 5]);
    expect(played.map((note) => note.end), [1, 2.5, 3.5, 5, 5.5]);
    expect(referenceMelody(score, expandRepeats: false)!.map((n) => n.midi),
        [50, 52, 53]);
  });

  test('takes alternate endings and follows Da Capo al Fine', () {
    Measure bar(int midi,
            {bool start = false,
            bool end = false,
            int? volta,
            NavigationMark? navigation}) =>
        Measure([
          NoteElement(
              id: 'midi-$midi',
              pitches: [Pitch.fromMidi(midi)],
              duration: NoteDuration.quarter)
        ],
            startRepeat: start,
            endRepeat: end,
            volta: volta,
            navigation: navigation);
    final score = Score(clef: Clef.bass, measures: [
      bar(50, start: true),
      bar(52, end: true, volta: 1),
      bar(53, volta: 2),
    ]);
    final starts = <String, int>{};
    expect(referenceMelody(score, sourceAttacks: starts)!.map((n) => n.midi),
        [50, 52, 50, 53]);
    expect(starts, {'midi-50': 0, 'midi-52': 1, 'midi-53': 3});
    expect(
        referenceMelody(score.copyWith(measures: [
          bar(50, navigation: NavigationMark.fine),
          bar(52, navigation: NavigationMark.daCapoAlFine),
          bar(53),
        ]))!
            .map((n) => n.midi),
        [50, 52, 50]);
  });

  test('reference playback keeps ending rests outside the melody attacks', () {
    final score = Score(
      clef: Clef.bass,
      tempo: const Tempo(60),
      timeSignature: const TimeSignature(2, 4),
      measures: [
        Measure([
          NoteElement(
              pitches: [Pitch.fromMidi(50)], duration: NoteDuration.quarter),
          const RestElement(NoteDuration.quarter),
        ]),
        Measure(const []),
      ],
    );
    final playback = referencePlayback(score)!;
    expect(playback.notes, [(midi: 50, start: 0.0, end: 1.0)]);
    expect(playback.endSeconds, 4);
    expect(referenceMelody(score), playback.notes);
  });

  test('keeps the timing of repeated notes around a missing attack', () {
    final result = alignPracticeNotes(
      _melody([48, 50, 50, 50, 52]),
      [
        _played(48, 300),
        _played(50, 1300),
        _played(50, 3300),
        _played(52, 4300),
      ],
      sampleRate: 1000,
    )!;
    expect(
        result.map((row) => row.played?.start), [300, 1300, null, 3300, 4300]);
    expect(result[2].kind, ComparisonKind.missed);
  });

  test('ties combine across barlines and retain separately bowed repeats', () {
    NoteElement note(String id, {bool ties = false}) => NoteElement(
          id: id,
          pitches: [Pitch.fromMidi(50)],
          duration: NoteDuration.quarter,
          tieToNext: ties,
        );
    final score = Score(
      clef: Clef.bass,
      tempo: const Tempo(60),
      timeSignature: const TimeSignature(1, 4),
      measures: [
        Measure([note('a', ties: true)]),
        Measure([note('b')]),
        Measure([note('c')]),
      ],
    );
    final starts = <String, int>{};
    expect(referenceMelody(score, sourceAttacks: starts), [
      (midi: 50, start: 0.0, end: 2.0),
      (midi: 50, start: 2.0, end: 3.0),
    ]);
    expect(starts, {'a': 0, 'b': 0, 'c': 1});
  });

  test('chords and oversized edit matrices are outside the solo comparison',
      () {
    final score = Score(clef: Clef.bass, measures: [
      Measure([
        NoteElement(
          id: 'a',
          pitches: [Pitch.fromMidi(48), Pitch.fromMidi(55)],
          duration: NoteDuration.quarter,
        )
      ]),
    ]);
    expect(referenceMelody(score), isNull);
    expect(
      alignPracticeNotes(_melody(List.filled(1500, 50)),
          List.generate(1500, (index) => _played(50, index * 1000)),
          sampleRate: 1000),
      isNull,
    );
  });
}
