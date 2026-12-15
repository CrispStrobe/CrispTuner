// SPDX-License-Identifier: MPL-2.0
import 'package:crisp_notation/crisp_notation.dart';

import 'tuner_core.dart' show midiForNoteName, noteNameForMidi;
import 'tunings.dart';

typedef BowedFingering = ({int openString, int finger, bool thumb});
typedef CelloFingering = BowedFingering;
const celloStrings = [36, 43, 50, 57];
const bowedPracticeInstruments = [
  Instrument.cello,
  Instrument.violin,
  Instrument.viola,
  Instrument.doubleBass,
];

List<int> bowedOpenStrings(Instrument instrument) => [
      for (final name in tuningFor(instrument, 'standard').strings)
        midiForNoteName(name)!,
    ];

final _bowedOpenStrings = {
  for (final instrument in bowedPracticeInstruments)
    instrument: bowedOpenStrings(instrument),
};

int bowedExerciseShift(Instrument instrument) {
  final strings = _bowedOpenStrings[instrument];
  if (strings == null) throw ArgumentError.value(instrument, 'instrument');
  return strings.first - celloStrings.first;
}

/// Standard-tuning fingering for violin, viola and double bass.
/// Prefer the next open string when it has the target pitch.
BowedFingering? bowedFingering(Instrument instrument, int midi) {
  if (instrument == Instrument.cello) return celloFingering(midi);
  final strings = _bowedOpenStrings[instrument];
  if (strings == null) return null;
  final fingers = instrument == Instrument.doubleBass
      ? const [0, 1, 1, 2, 4]
      : const [0, 1, 1, 2, 2, 3, 3, 4];
  for (final string in strings.reversed) {
    final offset = midi - string;
    if (offset < 0 || offset >= fingers.length) continue;
    return (
      openString: string,
      finger: fingers[offset],
      thumb: false,
    );
  }
  return null;
}

/// A suggested standard-tuning fingering. Prefer open strings and first
/// position. For shifts, show the pitch under finger one as a landmark.
CelloFingering? celloFingering(int midi) {
  for (final string in celloStrings.reversed) {
    final offset = midi - string;
    if (offset == 0) {
      return (openString: string, finger: 0, thumb: false);
    }
    if (offset >= 1 && offset <= 6) {
      return (
        openString: string,
        finger: (offset - 1).clamp(1, 4),
        thumb: false
      );
    }
  }
  final offset = midi - 57;
  if (offset < 1 || offset > 24) return null;
  // Above the beginner range, use a stopped first finger as the landmark
  // on the A string. Above its octave harmonic, use thumb-position 1.
  return (openString: 57, finger: 1, thumb: offset > 12);
}

String bowedStringName(BowedFingering fingering) =>
    noteNameForMidi(fingering.openString);

Score bowedWrittenScore(Score concert, Instrument instrument) =>
    instrument == Instrument.doubleBass
        ? concert.atWrittenPitch(const Transposition(Interval.perfectOctave))
        : concert;

Score transposePracticeScore(Score source, int semitones) {
  var result = source.atConcertPitch();
  if (semitones == 0) return result;
  final steps = semitones.abs();
  for (var octave = 0; octave < steps ~/ 12; octave++) {
    result =
        result.transposedBy(Interval.perfectOctave, descending: semitones < 0);
  }
  final remainder = steps % 12;
  if (remainder == 0) return result;
  Score? preferred;
  var spellingCost = 1 << 30;
  for (var number = 1; number <= 8; number++) {
    final perfect = number == 1 || number == 4 || number == 5 || number == 8;
    for (final quality in [
      if (perfect)
        IntervalQuality.perfect
      else ...[IntervalQuality.major, IntervalQuality.minor],
      IntervalQuality.augmented,
      IntervalQuality.diminished,
    ]) {
      final interval = Interval(quality, number);
      if (interval.semitones != remainder) continue;
      try {
        final candidate =
            result.transposedBy(interval, descending: semitones < 0);
        final doubles = candidate.measures
            .expand((bar) => bar.voices)
            .expand((voice) => voice)
            .whereType<NoteElement>()
            .expand((note) => note.pitches)
            .where((pitch) => pitch.alter.abs() == 2);
        final cost = candidate.keySignature.fifths.abs() + 2 * doubles.length;
        if (cost < spellingCost) {
          preferred = candidate;
          spellingCost = cost;
        }
      } on ArgumentError {
        // Try the enharmonic interval if this spelling would need a triple accidental.
      }
    }
  }
  if (preferred != null) return preferred;
  List<MusicElement> move(List<MusicElement> voice) => [
        for (final element in voice)
          if (element is NoteElement)
            element.copyWith(pitches: [
              for (final pitch in element.pitches)
                Pitch.fromMidi(pitch.midiNumber + semitones.sign * remainder),
            ])
          else
            element,
      ];
  return result.copyWith(measures: [
    for (final bar in result.measures)
      bar.copyWith(
          elements: move(bar.elements),
          voice2: move(bar.voice2),
          voice3: move(bar.voice3),
          voice4: move(bar.voice4)),
  ]);
}

Iterable<int> scoreMidiPitches(Score score) sync* {
  for (final bar in score.measures) {
    for (final voice in bar.voices) {
      for (final note in voice.whereType<NoteElement>()) {
        yield* note.pitches.map((pitch) => pitch.midiNumber);
      }
    }
  }
}

/// Preserve existing marks and use full per-pitch annotations for chords.
Score withBowedFingerings(Score score, Instrument instrument,
    String Function(BowedFingering) label, String unsupported) {
  return score.copyWith(annotations: [
    ...score.annotations,
    for (final measure in score.measures)
      for (final voice in measure.voices)
        for (final note in voice.whereType<NoteElement>())
          if (note.id case final id?)
            Annotation(
              id,
              note.pitches.map((pitch) {
                final fingering = bowedFingering(instrument, pitch.midiNumber);
                return fingering == null ? unsupported : label(fingering);
              }).join(' / '),
              placement: AnnotationPlacement.below,
            ),
  ]);
}
