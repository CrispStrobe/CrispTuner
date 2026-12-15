// SPDX-License-Identifier: MPL-2.0
import 'package:crisp_notation/crisp_notation.dart';

import 'intonation_history.dart';
import 'practice_score.dart';

enum AdventSong { lasstUns, oDu, leise }

/// Melody only. Source editions and CC0 notices are listed in README.
Score buildAdventScore(AdventSong song) {
  if (song == AdventSong.leise) {
    const bars = [
      [(59, 4), (59, 2), (57, 2), (59, 2), (57, 2)],
      [(55, 12)],
      [(55, 4), (52, 2), (55, 2), (54, 2), (52, 2)],
      [(50, 12)],
      [(57, 2), (55, 2), (57, 2), (60, 2), (59, 2), (57, 2)],
      [(55, 12)],
      [(57, 3), (52, 1), (52, 2), (54, 2), (52, 2), (54, 2)],
      [(55, 12)],
    ];
    var id = 0;
    return Score(
      clef: Clef.bass,
      keySignature: const KeySignature(1),
      timeSignature: const TimeSignature(6, 8),
      tempo: const Tempo(60, beatUnit: DurationBase.quarter, dots: 1),
      measures: [
        for (final bar in bars)
          Measure([
            for (final (midi, length) in bar)
              NoteElement(
                pitches: [Pitch.fromMidi(midi)],
                duration: switch (length) {
                  1 => NoteDuration.sixteenth,
                  2 => NoteDuration.eighth,
                  3 => const NoteDuration(DurationBase.eighth, dots: 1),
                  4 => NoteDuration.quarter,
                  _ => const NoteDuration(DurationBase.half, dots: 1),
                },
                id: 'advent-${id++}',
              ),
          ]),
      ],
    );
  }
  const lasstUns = [
    [(57, 4), (57, 4), (57, 2), (59, 2), (57, 2), (55, 2)],
    [(54, 4), (54, 4), (54, 4), (0, 4)],
    [(55, 4), (55, 4), (55, 2), (57, 2), (55, 2), (54, 2)],
    [(52, 4), (52, 4), (52, 4), (0, 4)],
    [(50, 4), (52, 4), (54, 4), (55, 4)],
    [(57, 3), (57, 1), (57, 2), (57, 2), (57, 8)],
    [(62, 4), (57, 4), (57, 2), (59, 2), (57, 2), (55, 2)],
    [(54, 4), (52, 4), (57, 8)],
    [(62, 4), (57, 4), (57, 2), (59, 2), (57, 2), (55, 2)],
    [(54, 4), (52, 4), (50, 8)],
  ];
  // First stanza of the CC0 soprano track, down one octave. Start and length
  // are in sixteenths, with the MIDI performance's articulation removed.
  const oDu = [
    (0, 57, 8),
    (8, 59, 8),
    (16, 57, 6),
    (22, 55, 2),
    (24, 54, 4),
    (28, 55, 4),
    (32, 57, 8),
    (40, 59, 8),
    (48, 57, 6),
    (54, 55, 2),
    (56, 54, 4),
    (60, 55, 4),
    (64, 57, 8),
    (72, 57, 8),
    (80, 59, 8),
    (88, 61, 4),
    (92, 62, 4),
    (96, 61, 8),
    (104, 59, 8),
    (112, 57, 12),
    (128, 52, 6),
    (134, 54, 2),
    (136, 52, 4),
    (140, 54, 4),
    (144, 55, 6),
    (150, 57, 2),
    (152, 55, 8),
    (160, 54, 6),
    (166, 55, 2),
    (168, 54, 4),
    (172, 55, 4),
    (176, 57, 6),
    (182, 59, 2),
    (184, 57, 8),
    (192, 62, 4),
    (196, 61, 4),
    (200, 59, 4),
    (204, 57, 4),
    (208, 62, 4),
    (212, 59, 4),
    (216, 57, 4),
    (220, 55, 4),
    (224, 54, 8),
    (232, 52, 8),
    (240, 50, 12),
  ];
  const samplesPerStep = 11025;
  final notes = <PracticedNote>[];
  void add(int start, int pitch, int length) {
    if (pitch != 0) {
      notes.add(PracticedNote(pitch, -1, start * samplesPerStep,
          (start + length) * samplesPerStep, null, 0));
    }
  }

  if (song == AdventSong.lasstUns) {
    var start = 0;
    for (final bar in lasstUns) {
      for (final (midi, length) in bar) {
        add(start, midi, length);
        start += length;
      }
    }
  } else {
    for (final (start, midi, length) in oDu) {
      add(start, midi, length);
    }
  }
  return engravePracticeScore(notes,
          tempo: 60, showCents: false, formatCents: (_) => '')
      .score
      .copyWith(keySignature: const KeySignature(2), tempo: const Tempo(60));
}
