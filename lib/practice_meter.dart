// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;

import 'intonation_history.dart';
import 'pitch_frame.dart';
import 'transcription.dart';
import 'tuner_core.dart' show pitchWindowSize;

typedef SuggestedPracticeMeter = ({int beats, int beatUnit});

/// Reads the RMS envelope from the take trace for free-take review.
class PracticeMeterEvidence {
  const PracticeMeterEvidence(this._frames);

  static const _sampleRate = BasicPitchGeometry.sampleRate * 2;
  static const _meters = [
    (meter: (beats: 2, beatUnit: 4), eighths: 4, pulses: [0, 2]),
    (meter: (beats: 3, beatUnit: 4), eighths: 6, pulses: [0, 2, 4]),
    (meter: (beats: 4, beatUnit: 4), eighths: 8, pulses: [0, 2, 4, 6]),
    (meter: (beats: 6, beatUnit: 8), eighths: 6, pulses: [0, 3]),
  ];

  final List<TakePitchFrame> _frames;

  /// Look for a single grouping with recurring downbeats at [tempo].
  /// The score grid starts at the first event, so the first attack must
  /// support the same downbeat pattern as the rest of the take.
  SuggestedPracticeMeter? suggest(
    List<PracticedNote> notes, {
    required int origin,
    required int tempo,
  }) {
    if (_frames.isEmpty || notes.length < 6) return null;
    final eighthSamples = _sampleRate * 30 / tempo;
    final accents = <int, double>{};
    var fitted = 0;
    var last = 0;
    for (final note in notes) {
      final at = (note.start - origin) / eighthSamples;
      final slot = at.round();
      if ((at - slot).abs() > 0.30) continue;
      fitted++;
      final rms = _attackLevel(note, eighthSamples);
      if (rms <= 0) continue;
      accents.update(slot, (previous) => math.max(previous, rms),
          ifAbsent: () => rms);
      last = math.max(last, slot);
    }
    if (fitted * 5 < notes.length * 4) return null;

    SuggestedPracticeMeter? suggestion;
    for (final candidate in _meters) {
      var assessable = 0;
      var accented = 0;
      for (var start = 0;
          start + candidate.pulses.last <= last;
          start += candidate.eighths) {
        assessable++;
        final complete = candidate.pulses
            .every((pulse) => accents.containsKey(start + pulse));
        var strongestOther = 0.0;
        for (var step = 1; step < candidate.eighths; step++) {
          strongestOther = math.max(strongestOther, accents[start + step] ?? 0);
        }
        final strong = complete && accents[start]! >= strongestOther * 1.25;
        if (start == 0 && !strong) break;
        if (strong) accented++;
      }
      if (assessable < 3 || accented * 5 < assessable * 4) continue;
      if (suggestion != null) return null;
      suggestion = candidate.meter;
    }
    return suggestion;
  }

  /// The first half-eighth of the isolated note. A level window must
  /// lie inside the note so energy from an adjacent attack is excluded.
  double _attackLevel(PracticedNote note, double eighthSamples) {
    final firstCenter = note.start + pitchWindowSize ~/ 2;
    final lastCenter = math.min(note.end - pitchWindowSize ~/ 2,
        firstCenter + (eighthSamples / 2).round());
    if (lastCenter < firstCenter) return 0;
    var low = 0;
    var high = _frames.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (_frames[middle].centerSample < firstCenter) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    var peak = 0.0;
    for (var i = low; i < _frames.length; i++) {
      final frame = _frames[i];
      if (frame.centerSample > lastCenter) break;
      final rms = frame.analysis.rms;
      if (rms.isFinite) peak = math.max(peak, rms);
    }
    return peak;
  }
}
