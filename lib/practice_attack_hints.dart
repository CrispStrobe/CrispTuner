// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;

import 'intonation_history.dart';
import 'transcription.dart';
import 'tuner_core.dart';

const _maxLead = 4 * practicePitchHopSamples;
const _pitchSupport = 2 * practicePitchHopSamples;
const _minSplit = 4 * practicePitchHopSamples;
const _splitOnsetThreshold = 0.6;

typedef AppliedPracticeAttack = ({
  PracticedNote hint,
  int modelEndNeeded,
  double onsetThreshold,
});

/// For finished-take review. A model attack can move an upcoming DSP note's
/// onset earlier or split a sustained DSP note of the same pitch. Only DSP
/// can establish a pitch or the end of the last part of the note.
///
/// Both input streams are sorted by capture sample. Model events derived
/// from sustain alone are excluded even when the predicted pitch is right.
List<PracticedNote> applyPracticeAttackHints(
    List<PracticedNote> solo, List<PracticedNote> model,
    {void Function(AppliedPracticeAttack)? onApplied}) {
  final onsetThreshold = const BasicPitchDecoder().onsetThreshold;
  final hintsByPitch = <int, List<PracticedNote>>{};
  for (final note in model) {
    final attack = note.attack;
    if (attack != null &&
        attack.onset >= onsetThreshold &&
        !note.isPercussion) {
      (hintsByPitch[note.midi] ??= []).add(note);
    }
  }

  final used = <PracticedNote>{};
  final anchored = <PracticedNote>[];
  for (final note in solo) {
    final hints = hintsByPitch[note.midi] ?? const [];
    final previous = anchored.lastOrNull;
    final earliest = previous == null
        ? note.start - _maxLead
        : math.min(previous.end, previous.start + _pitchSupport);
    final first =
        _firstHintAtOrAfter(hints, math.max(earliest, note.start - _maxLead));
    PracticedNote? anchor;
    for (var i = first; i < hints.length; i++) {
      final hint = hints[i];
      if (hint.start > note.start) break;
      if (hint.end >= note.start + _pitchSupport &&
          note.end >= note.start + _pitchSupport &&
          !used.contains(hint)) {
        anchor = hint;
      }
    }
    if (anchor == null) {
      anchored.add(note);
      continue;
    }
    used.add(anchor);
    if (anchor.start == note.start) {
      anchored.add(note);
      continue;
    }
    onApplied?.call((
      hint: anchor,
      modelEndNeeded: note.start + _pitchSupport,
      onsetThreshold: onsetThreshold,
    ));
    if (previous != null && previous.end > anchor.start) {
      anchored[anchored.length - 1] =
          _span(previous, previous.start, anchor.start);
    }
    anchored.add(_span(note, anchor.start, note.end));
  }

  final output = <PracticedNote>[];
  for (final note in anchored) {
    final hints = hintsByPitch[note.midi] ?? const [];
    var start = note.start;
    final first = _firstHintAtOrAfter(hints, start + _minSplit);
    for (var i = first; i < hints.length; i++) {
      final hint = hints[i];
      if (hint.start > note.end - _minSplit) break;
      if (hint.start - start < _minSplit ||
          hint.attack!.onset < _splitOnsetThreshold ||
          used.contains(hint)) {
        continue;
      }
      onApplied?.call((
        hint: hint,
        modelEndNeeded: hint.start + 1,
        onsetThreshold: _splitOnsetThreshold,
      ));
      output.add(_span(note, start, hint.start));
      start = hint.start;
    }
    output.add(start == note.start ? note : _span(note, start, note.end));
  }
  return output;
}

int _firstHintAtOrAfter(List<PracticedNote> hints, int sample) {
  var low = 0;
  var high = hints.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (hints[middle].start < sample) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

// These spans are for timing assessment. Intonation would need to be
// remeasured after a boundary changed before using them in score review.
PracticedNote _span(PracticedNote source, int start, int end) =>
    PracticedNote(source.midi, source.program, start, end, null, 0,
        velocity: source.velocity);
