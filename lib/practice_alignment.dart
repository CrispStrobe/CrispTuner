// SPDX-License-Identifier: MPL-2.0

import 'package:crisp_notation/crisp_notation.dart';

import 'intonation_history.dart';
import 'practice_note_alignment.dart';
import 'practice_reference.dart' show PracticeNoteRange;

export 'practice_note_alignment.dart'
    show ComparisonKind, ComparisonRow, ReferenceNote, alignPracticeNotes;

typedef ReferenceCue = ({Score score, String noteId});
typedef ReferencePlayback = ({List<ReferenceNote> notes, double endSeconds});
typedef ComparisonInput = ({
  Score score,
  List<PracticedNote> notes,
  int sampleRate,
  List<SampleInterval>? modelCoverage,
  bool expandRepeats,
  PracticeNoteRange? range,
});

bool hasPlaybackMarks(Score score) => score.measures.any((bar) =>
    bar.startRepeat ||
    bar.endRepeat ||
    bar.volta != null ||
    bar.navigation != null ||
    bar.measureRepeat != null);

/// A solo line in concert pitch, following the selected playback order.
/// Tied fragments share one attack. Grace notes and rests have no attack.
/// [sourceAttacks] maps written note IDs to their first attack in that order.
List<ReferenceNote>? referenceMelody(Score written,
        {bool expandRepeats = true,
        List<ReferenceCue>? cues,
        Map<String, int>? sourceAttacks}) =>
    referencePlayback(written,
            expandRepeats: expandRepeats,
            cues: cues,
            sourceAttacks: sourceAttacks)
        ?.notes;

/// The solo melody and the end of its written playback order, including rests.
ReferencePlayback? referencePlayback(Score written,
    {bool expandRepeats = true,
    List<ReferenceCue>? cues,
    Map<String, int>? sourceAttacks}) {
  final score = written.atConcertPitch();
  final order = _measureOrder(score, expandRepeats);
  if (order.length > practiceReferenceNoteLimit) return null;

  // Resolve the written tempo and meter before unfolding. A jump restores
  // the settings in effect at its destination, even if a later bar changed
  // them without a matching mark at the destination.
  var bpm = score.tempo?.quarterBpm ?? 120.0;
  var meter = score.timeSignature;
  var clef = score.clef;
  var key = score.keySignature;
  final settings = <({
    double bpm,
    TimeSignature? meter,
    int source,
    Clef clef,
    KeySignature key,
  })>[];
  for (final (index, bar) in score.measures.indexed) {
    bpm = bar.tempoChange?.quarterBpm ?? bpm;
    meter = bar.timeChange ?? meter;
    clef = bar.clefChange ?? clef;
    key = bar.keyChange ?? key;
    final back = expandRepeats ? bar.measureRepeat : null;
    settings.add((
      bpm: bpm,
      meter: meter,
      clef: clef,
      key: key,
      source:
          back != null && back <= index ? settings[index - back].source : index,
    ));
    for (final change in bar.inlineClefs) {
      clef = change.clef;
    }
  }

  final notes = <ReferenceNote>[];
  PlaybackNote? previous;
  int? previousBar;
  var tiesForward = false;
  var elapsed = 0.0;
  for (final index in order) {
    final setting = settings[index];
    final source = score.measures[setting.source];
    final notesById = <String, NoteElement>{};
    final sourceIds = <String, String>{};
    // The playback API only emits elements with IDs. Local IDs also keep
    // unnamed rests in the timeline, including a rest at the end of a bar.
    List<MusicElement> mark(List<MusicElement> voice) {
      final marked = <MusicElement>[];
      for (final element in voice) {
        switch (element) {
          case NoteElement():
            final id = 'note${notesById.length}';
            if (element.id case final sourceId? when sourceAttacks != null) {
              sourceIds[id] = sourceId;
            }
            final note = element.copyWith(id: id);
            notesById[id] = note;
            marked.add(note);
          case RestElement():
            marked.add(RestElement(element.duration,
                id: 'rest', hidden: element.hidden));
        }
      }
      return marked;
    }

    final measure = source.measureRepeat == null
        ? source.copyWith(
            elements: mark(source.elements),
            voice2: mark(source.voice2),
            voice3: mark(source.voice3),
            voice4: mark(source.voice4),
            timeChange: setting.meter,
          )
        : Measure(const [], timeChange: setting.meter);
    final bar = Score(clef: score.clef, measures: [measure]);
    Score? cueScore;
    final timeline = playbackTimeline(bar, expandRepeats: false);
    final secondsPerWhole = 240 / setting.bpm;
    var barLength = Fraction.zero;
    PlaybackNote? inBar;
    for (final event in timeline) {
      if (event.end > barLength) barLength = event.end;
      if (event.isRest || event.duration.numerator == 0) continue;
      final element = notesById[event.elementId];
      if (element == null || element.pitches.length != 1) return null;
      if (inBar != null && event.start < inBar.end) return null;
      final midi = element.pitches.single.midiNumber;
      final start = elapsed + event.start.toDouble() * secondsPerWhole;
      final end = elapsed + event.end.toDouble() * secondsPerWhole;
      if (!start.isFinite || !end.isFinite || end <= start) return null;
      final sequential =
          inBar != null || (previousBar != null && index == previousBar + 1);
      if (tiesForward &&
          sequential &&
          previous != null &&
          (start - notes.last.end).abs() < 1e-8 &&
          event.voice == previous.voice &&
          notes.last.midi == midi) {
        notes.last = (midi: midi, start: notes.last.start, end: end);
      } else {
        if (notes.length == practiceReferenceNoteLimit) return null;
        notes.add((midi: midi, start: start, end: end));
        if (cues != null) {
          cueScore ??= Score(
            clef: setting.clef,
            keySignature: setting.key,
            timeSignature: setting.meter,
            measures: [
              Measure(
                measure.elements,
                voice2: measure.voice2,
                voice3: measure.voice3,
                voice4: measure.voice4,
                inlineClefs: measure.inlineClefs,
              ),
            ],
          );
          cues.add((score: cueScore, noteId: event.elementId));
        }
      }
      if (sourceIds[event.elementId] case final id?) {
        sourceAttacks!.putIfAbsent(id, () => notes.length - 1);
      }
      inBar = previous = event;
      tiesForward = element.tieToNext;
    }
    final meterLength = setting.meter?.toFraction();
    if (meterLength != null) {
      if (source.multiRest case final count?) {
        barLength = meterLength * Fraction(count, 1);
      } else if (barLength == Fraction.zero) {
        barLength = meterLength;
      }
    }
    elapsed += barLength.toDouble() * secondsPerWhole;
    // A silent bar interrupts any tie from the previous occurrence.
    if (inBar == null) tiesForward = false;
    previousBar = index;
  }
  if (notes.isEmpty) return null;
  return (
    notes: notes,
    endSeconds: elapsed.isFinite ? elapsed : notes.last.end
  );
}

List<int> _measureOrder(Score score, bool expandRepeats) {
  if (!expandRepeats || !hasPlaybackMarks(score)) {
    return [for (var index = 0; index < score.measures.length; index++) index];
  }
  // The notation library exposes measure indices on timeline events. Give
  // each measure an identifiable rest so even an empty jump target appears.
  final probe = Score(clef: score.clef, measures: [
    for (final bar in score.measures)
      Measure(
        const [RestElement(NoteDuration.whole, id: 'measure')],
        startRepeat: bar.startRepeat,
        endRepeat: bar.endRepeat,
        volta: bar.volta,
        voltaNumbers: bar.voltaNumbers,
        navigation: bar.navigation,
      ),
  ]);
  return [
    for (final event in playbackTimeline(probe)) event.measureIndex,
  ];
}

List<ComparisonRow>? comparePracticeTake(ComparisonInput input) {
  final expected =
      referenceMelody(input.score, expandRepeats: input.expandRepeats);
  if (expected == null) return null;
  final range = input.range;
  final start = range?.startIndex ?? 0;
  final end = range?.endIndex ?? expected.length - 1;
  if (start < 0 || end < start || end >= expected.length) return null;
  return alignPracticeNotes(
      range == null ? expected : expected.sublist(start, end + 1), input.notes,
      sampleRate: input.sampleRate, modelCoverage: input.modelCoverage);
}
