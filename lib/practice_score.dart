import 'dart:math' as math;

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter/material.dart' hide Step;

import 'intonation_history.dart';
import 'theme.dart';
import 'transcription.dart';

// Quantize in sixteenths. The chosen quarter-note tempo sets their length.
const _sampleRate = BasicPitchGeometry.sampleRate * 2;
const _durations = [
  (16, NoteDuration.whole),
  (12, NoteDuration(DurationBase.half, dots: 1)),
  (8, NoteDuration.half),
  (6, NoteDuration(DurationBase.quarter, dots: 1)),
  (4, NoteDuration.quarter),
  (3, NoteDuration(DurationBase.eighth, dots: 1)),
  (2, NoteDuration.eighth),
  (1, NoteDuration.sixteenth),
];

Iterable<int> get practiceScoreDurationSteps =>
    _durations.reversed.map((entry) => entry.$1);

/// One sixteenth-note grid shared by score engraving and duration edits.
class PracticeScoreGrid {
  const PracticeScoreGrid({required this.origin, required this.tempo});

  final int origin;
  final int tempo;

  int step(int sample) =>
      ((sample - origin) * tempo * 4 / (_sampleRate * 60)).round();

  int sampleAt(int step) =>
      origin + (step * _sampleRate * 60 / (tempo * 4)).round();

  int endStep(PracticedNote note) =>
      math.max(step(note.start) + 1, step(note.end));
}

typedef PracticeScore = ({
  Score score,
  Map<String, List<PracticedNote>> notesById,
});

const practiceMeters = [
  TimeSignature(2, 2),
  TimeSignature(2, 4),
  TimeSignature(3, 4),
  TimeSignature(4, 4),
  TimeSignature(5, 4),
  TimeSignature(3, 8),
  TimeSignature(6, 8),
  TimeSignature(7, 8),
  TimeSignature(9, 8),
  TimeSignature(12, 8),
];

const practiceClefs = [Clef.bass, Clef.tenor, Clef.alto, Clef.treble];

class PracticeNotation {
  const PracticeNotation({
    this.meter = TimeSignature.fourFour,
    this.fifths = 0,
    this.clef,
  });

  factory PracticeNotation.fromReference(Score score) {
    final first = score.measures.firstOrNull;
    final meter = first?.timeChange ?? score.timeSignature;
    final clef = first?.clefChange ?? score.clef;
    return PracticeNotation(
      meter: practiceMeters.contains(meter) ? meter! : TimeSignature.fourFour,
      fifths: (first?.keyChange ?? score.keySignature).fifths,
      clef: practiceClefs.contains(clef) ? clef : null,
    );
  }

  final TimeSignature meter;
  final int fifths;
  final Clef? clef;
}

/// Suggest a diatonic spelling from the recognized notes' sounding time.
/// Relative major and minor share a signature, so no mode is inferred.
int? suggestPracticeKeySignature(Iterable<PracticedNote> notes) {
  final durationByPitchClass = List.filled(12, 0);
  var total = 0;
  for (final note in notes) {
    final duration = note.end - note.start;
    if (note.isPercussion || duration <= 0) continue;
    durationByPitchClass[note.midi % 12] += duration;
    total += duration;
  }
  if (total == 0) return null;

  int? bestSignature;
  var best = 0;
  var runnerUp = 0;
  var bestPitchClasses = 0;
  // Use one spelling per pitch-class set. At six accidentals either
  // spelling is equally short, so use sharps for the suggestion.
  for (var fifths = -5; fifths <= 6; fifths++) {
    final tonic = fifths * 7;
    var match = 0;
    var pitchClasses = 0;
    for (final interval in const [0, 2, 4, 5, 7, 9, 11]) {
      final duration = durationByPitchClass[(tonic + interval) % 12];
      match += duration;
      if (duration > 0) pitchClasses++;
    }
    if (match > best) {
      runnerUp = best;
      best = match;
      bestSignature = fifths;
      bestPitchClasses = pitchClasses;
    } else {
      runnerUp = math.max(runnerUp, match);
    }
  }
  // Require six distinct scale tones, 90% in-scale time and a clear lead.
  if (bestPitchClasses < 6 ||
      best * 100 < total * 90 ||
      (best - runnerUp) * 100 < total * 8) {
    return null;
  }
  return bestSignature;
}

Pitch _spellPitch(int midi, KeySignature key) {
  for (final step in Step.values) {
    final alter = key.alterFor(step);
    final naturalC = midi - step.semitonesFromC - alter;
    if (naturalC % 12 == 0) {
      return Pitch(step, alter: alter, octave: naturalC ~/ 12 - 1);
    }
  }
  final pitch = Pitch.fromMidi(midi);
  if (key.fifths >= 0 || pitch.alter == 0) return pitch;
  final naturalAbove = Pitch.fromMidi(midi + 1);
  return Pitch(naturalAbove.step, alter: -1, octave: naturalAbove.octave);
}

PracticeScore engravePracticeScore(
  List<PracticedNote> notes, {
  required int tempo,
  required bool showCents,
  required String Function(double) formatCents,
  PracticeNotation notation = const PracticeNotation(),
  Set<PracticedNote> excludedNotes = const {},
}) {
  if (!practiceMeters.contains(notation.meter)) {
    throw ArgumentError.value(notation.meter, 'notation.meter');
  }
  final stepsPerBar = notation.meter.beats * 16 ~/ notation.meter.beatUnit;
  final key = KeySignature(notation.fifths);
  final writtenPitches = <int, Pitch>{};
  Pitch writtenPitch(int midi) =>
      writtenPitches.putIfAbsent(midi, () => _spellPitch(midi, key));
  final writtenNotes = notes.where((note) => !excludedNotes.contains(note));
  final orderedPitches = [for (final note in writtenNotes) note.midi]..sort();
  final clef = notation.clef ??
      (orderedPitches.isNotEmpty &&
              orderedPitches[orderedPitches.length ~/ 2] < 60
          ? Clef.bass
          : Clef.treble);
  final grid =
      PracticeScoreGrid(origin: notes.firstOrNull?.start ?? 0, tempo: tempo);

  final attacks = <int, List<PracticedNote>>{};
  final releases = <int, List<PracticedNote>>{};
  for (final note in writtenNotes) {
    final start = grid.step(note.start);
    final end = grid.endStep(note);
    (attacks[start] ??= []).add(note);
    (releases[end] ??= []).add(note);
  }
  final boundaries = {...attacks.keys, ...releases.keys}.toList()..sort();
  final active = <PracticedNote>{};
  final measures = <Measure>[];
  final annotations = <Annotation>[];
  final notesById = <String, List<PracticedNote>>{};
  final bar = <MusicElement>[];
  var position = 0;
  var nextId = 0;
  final previouslyLabelled = <PracticedNote>{};

  void emit(List<PracticedNote> sounding, int end) {
    final pitches = sounding.map((note) => note.midi).toSet().toList()..sort();
    while (position < end) {
      final room = stepsPerBar - position % stepsPerBar;
      final available = math.min(end - position, room);
      final (length, duration) =
          _durations.firstWhere((entry) => entry.$1 <= available);
      if (sounding.isEmpty) {
        bar.add(RestElement(duration));
      } else {
        final id = 'note-${nextId++}';
        bar.add(NoteElement(
          pitches: pitches.map(writtenPitch).toList(),
          duration: duration,
          id: id,
          tieToNext: position + length < end,
        ));
        notesById[id] = sounding;
        if (showCents) {
          final labels = [
            for (final note in sounding)
              if (note.cents != null && previouslyLabelled.add(note))
                sounding.length == 1
                    ? formatCents(note.cents!)
                    : '${writtenPitch(note.midi)} ${formatCents(note.cents!)}',
          ];
          if (labels.isNotEmpty) {
            annotations.add(Annotation(id, labels.join(' · '),
                placement: AnnotationPlacement.below));
          }
        }
      }
      position += length;
      if (position % stepsPerBar == 0) {
        measures.add(Measure(List.of(bar)));
        bar.clear();
      }
    }
  }

  for (final boundary in boundaries) {
    emit(active.toList(), boundary);
    active.removeAll(releases[boundary] ?? const []);
    active.addAll(attacks[boundary] ?? const []);
  }
  if (bar.isNotEmpty) {
    emit(const [], position + stepsPerBar - position % stepsPerBar);
  }
  return (
    score: Score(
      clef: clef,
      timeSignature: notation.meter,
      keySignature: key,
      tempo: Tempo(tempo.toDouble(), printed: false),
      measures: measures,
      annotations: annotations,
    ),
    notesById: notesById,
  );
}

class PracticeScoreView extends StatelessWidget {
  final PracticeScore practice;
  final TunerPalette palette;
  final int inTuneCents;
  final void Function(List<PracticedNote>) onNoteTap;

  const PracticeScoreView({
    super.key,
    required this.practice,
    required this.palette,
    required this.inTuneCents,
    required this.onNoteTap,
  });

  Color _chordInk(List<PracticedNote> notes) {
    final colors = notes
        .map((note) => palette.noteIntonationColor(note.cents, inTuneCents))
        .toSet();
    return colors.length == 1 ? colors.single : palette.textSecondary;
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surfaceStrong,
          border: Border.all(color: palette.outline),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: MultiSystemView(
            score: practice.score,
            staffSpace: 11,
            systemGap: 3,
            theme: CrispNotationTheme(
              staffColor: palette.textPrimary,
              noteColor: palette.textPrimary,
              textFontFamily:
                  Theme.of(context).textTheme.bodyMedium?.fontFamily ??
                      'Roboto',
            ),
            elementColors: practice.notesById.map(
              (id, sounding) => MapEntry(id, _chordInk(sounding)),
            ),
            onElementTap: (id) {
              final sounding = practice.notesById[id];
              if (sounding != null) onNoteTap(sounding);
            },
          ),
        ),
      );
}
