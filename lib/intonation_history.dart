import 'dart:collection';
import 'dart:math' as math;

import 'monophonic_transcription.dart';
import 'note_intonation.dart';
import 'pitch_frame.dart';
import 'practice_pitch_measurements.dart';
import 'transcription.dart';
import 'tuner_core.dart';

typedef SampleInterval = ({int start, int end});

/// One recognized note and the median measured deviation during its isolated
/// portion. Times and pitch observations use the same capture sample clock.
class PracticedNote {
  final int midi;
  final int program;
  final int start;
  final int end;
  final int velocity;
  final ({double note, double onset})? attack;
  final double? cents;
  final int? measurementWindowSamples;
  final int _observations;

  const PracticedNote(this.midi, this.program, this.start, this.end, this.cents,
      this._observations,
      {this.velocity = 0, this.attack, this.measurementWindowSamples});

  String get name => noteNameForMidi(midi);
  bool get isPercussion => program == 128;
}

class IntonationHistory {
  IntonationHistory({this.pitchWindowSamples = pitchWindowSize})
      : assert(pitchWindowSamples > 0);

  final int pitchWindowSamples;
  static const _sampleRate = BasicPitchGeometry.sampleRate * 2;
  static const _attackGuard = _sampleRate ~/ 50;
  static const _historyLimit = 24;
  // Ten minutes of 1,024-sample hops at 44.1 kHz.
  static const _takeFrameLimit = 26000;
  final pitchTrace = TakePitchTrace(capacity: _takeFrameLimit);
  final _pitch = Queue<PitchObservation>();
  final _contour = <PitchObservation>[];
  final _shortContour = <PitchObservation>[];
  final _lowBassContour = <PitchObservation>[];
  final _notes = <PracticedNote>[];
  final _archived = <PracticedNote>[];
  final _recentArchived = <PracticedNote>[];
  final _modelCoverage = <SampleInterval>[];
  final _uncertainPitch = <SampleInterval>[];
  int _modelCoveredSamples = 0;

  bool get isNotEmpty =>
      _notes.any((note) => !note.isPercussion) || _recentArchived.isNotEmpty;

  List<PracticedNote> get timedEvents => _ordered([..._archived, ..._notes]);

  List<PracticedNote> get notes =>
      timedEvents.where((note) => !note.isPercussion).toList();

  List<SampleInterval> get modelCoverage => List.unmodifiable(_modelCoverage);
  int get modelCoveredSamples => _modelCoveredSamples;
  bool get hasUncertainPitch => _uncertainPitch.isNotEmpty;
  List<SampleInterval> get uncertainPitch => List.unmodifiable(_uncertainPitch);
  Iterable<PitchObservation> get pitchObservations =>
      UnmodifiableListView(_contour);
  Iterable<PitchObservation> get shortPitchObservations =>
      UnmodifiableListView(_shortContour);
  Iterable<PitchObservation> get lowBassPitchObservations =>
      UnmodifiableListView(_lowBassContour);

  List<PracticedNote> notesBetween(int start, int end) => _ordered([
        for (final group in [_archived, _notes])
          for (final note in group)
            if (!note.isPercussion && note.start < end && note.end > start)
              note,
      ]);

  List<SampleInterval> uncertainPitchBetween(int start, int end) {
    final first = _firstAfter(_uncertainPitch, start, (span) => span.end);
    final result = <SampleInterval>[];
    for (var i = first; i < _uncertainPitch.length; i++) {
      final span = _uncertainPitch[i];
      if (span.start >= end) break;
      result.add(span);
    }
    return result;
  }

  Iterable<PracticedNote> get recentNotes {
    final recent = _ordered([
      ..._recentArchived,
      ..._notes.where((note) => !note.isPercussion),
    ]);
    return recent.skip(math.max(0, recent.length - _historyLimit));
  }

  static List<PracticedNote> _ordered(List<PracticedNote> notes) =>
      notes..sort((a, b) => a.start.compareTo(b.start));

  void clear() {
    pitchTrace.clear();
    _pitch.clear();
    _contour.clear();
    _shortContour.clear();
    _lowBassContour.clear();
    _notes.clear();
    _archived.clear();
    _recentArchived.clear();
    _modelCoverage.clear();
    _uncertainPitch.clear();
    _modelCoveredSamples = 0;
  }

  void addPitch(int end, int midi, double cents) {
    // Cover a full inference window plus time for the inference to finish.
    while (_pitch.isNotEmpty && _pitch.first.end < end - 6 * _sampleRate) {
      _pitch.removeFirst();
    }
    if (cents.isFinite && cents.abs() <= 50) {
      final observation = (end: end, midi: midi, cents: cents);
      _pitch.add(observation);
      // The app samples once per 1024 samples and caps a take at 10 minutes.
      if (_contour.length < _takeFrameLimit) _contour.add(observation);
    }
  }

  void addShortPitch(int end, int midi, double cents) {
    if (midi >= shortNoteLowestMidi) {
      _addFallbackPoint(_shortContour, end, midi, cents);
    }
  }

  void addBassShortPitch(int end, int midi, double cents) {
    if (midi >= bassShortNoteLowestMidi) {
      _addFallbackPoint(_shortContour, end, midi, cents);
    }
  }

  void addLowBassPitch(int end, int midi, double cents) {
    if (midi >= lowBassLowestMidi && midi < bassShortNoteLowestMidi) {
      _addFallbackPoint(_lowBassContour, end, midi, cents);
    }
  }

  void _addFallbackPoint(
      List<PitchObservation> contour, int end, int midi, double cents) {
    if (cents.isFinite &&
        cents.abs() <= 50 &&
        contour.length < _takeFrameLimit) {
      contour.add((end: end, midi: midi, cents: cents));
    }
  }

  ({
    List<PitchObservation> contour,
    NoteIntonation? measurements,
    int windowSamples,
  }) review(PracticedNote note,
      {required int hopSamples,
      required double tolerance,
      List<PracticedNote>? scoreNotes}) {
    final (contour, windowSamples) =
        _noteContour(note, _overlaps(scoreNotes ?? notes));
    return (
      contour: contour,
      windowSamples: windowSamples,
      measurements: NoteIntonation.measure(
        contour,
        noteStart: note.start,
        noteEnd: note.end,
        sampleRate: _sampleRate,
        hopSamples: hopSamples,
        windowSamples: windowSamples,
        tolerance: tolerance,
      ),
    );
  }

  /// Update the score colors and labels with the whole measured note once
  /// capture stops. Live estimates use the short rolling pitch buffer.
  void finalizeCenters() {
    final overlaps = _overlaps(notes);
    for (final group in [_archived, _notes]) {
      for (var i = 0; i < group.length; i++) {
        group[i] = _measureCenter(group[i], overlaps);
      }
    }
    final recent =
        _ordered(_archived.where((note) => !note.isPercussion).toList());
    _recentArchived
      ..clear()
      ..addAll(recent.skip(math.max(0, recent.length - _historyLimit)));
  }

  /// Measure revised note boundaries against the original capture contour.
  /// The supplied notes determine overlaps, and neither list is changed.
  List<PracticedNote> measureNoteCenters(List<PracticedNote> revisedNotes) {
    final overlaps =
        _overlaps(revisedNotes.where((note) => !note.isPercussion));
    return [for (final note in revisedNotes) _measureCenter(note, overlaps)];
  }

  PracticedNote measureNoteCenter(
      PracticedNote note, List<PracticedNote> scoreNotes) {
    return _measureCenter(note, _overlaps(scoreNotes));
  }

  PracticedNote _measureCenter(
      PracticedNote note, List<SampleInterval> overlaps) {
    if (note.isPercussion) return note;
    final (points, windowSamples) = _noteContour(note, overlaps);
    final cents = NoteIntonation.center(points);
    return PracticedNote(
        note.midi, note.program, note.start, note.end, cents, points.length,
        velocity: note.velocity,
        attack: note.attack,
        measurementWindowSamples:
            cents != null && windowSamples != pitchWindowSize
                ? windowSamples
                : null);
  }

  (List<PitchObservation>, int) _noteContour(
      PracticedNote note, List<SampleInterval> overlaps) {
    final primary =
        _isolatedPoints(note, overlaps, _contour, pitchWindowSamples);
    if (primary.length < NoteIntonation.minObservations) {
      final isLowBass = note.midi < bassShortNoteLowestMidi;
      final contour = isLowBass ? _lowBassContour : _shortContour;
      final windowSamples =
          isLowBass ? lowBassPitchWindowSamples : shortNotePitchWindowSamples;
      final shorter = _isolatedPoints(note, overlaps, contour, windowSamples);
      if (shorter.length >= NoteIntonation.minObservations) {
        return (shorter, windowSamples);
      }
    }
    return (primary, pitchWindowSamples);
  }

  List<PitchObservation> _isolatedPoints(
      PracticedNote note,
      List<SampleInterval> overlaps,
      List<PitchObservation> contour,
      int windowSamples) {
    final earliest = note.start + _attackGuard + windowSamples;
    final first = _firstAfter(contour, earliest - 1, (p) => p.end);
    var overlap = _firstAfter(overlaps, note.start, (p) => p.end);
    final points = <PitchObservation>[];
    for (var i = first; i < contour.length; i++) {
      final p = contour[i];
      if (p.end > note.end) break;
      if (p.midi != note.midi) continue;
      final start = p.end - windowSamples;
      while (overlap < overlaps.length && overlaps[overlap].end <= start) {
        overlap++;
      }
      if (overlap == overlaps.length || overlaps[overlap].start >= p.end) {
        points.add(p);
      }
    }
    return points;
  }

  /// Half-open intervals with at least two recognized pitched notes.
  static List<SampleInterval> _overlaps(Iterable<PracticedNote> notes) {
    final changes = SplayTreeMap<int, int>();
    for (final note in notes) {
      changes.update(note.start, (count) => count + 1, ifAbsent: () => 1);
      changes.update(note.end, (count) => count - 1, ifAbsent: () => -1);
    }
    final result = <({int start, int end})>[];
    int? start;
    var sounding = 0;
    for (final change in changes.entries) {
      sounding += change.value;
      if (sounding >= 2) {
        start ??= change.key;
      } else if (start != null) {
        result.add((start: start, end: change.key));
        start = null;
      }
    }
    return result;
  }

  static int _firstAfter<T>(List<T> items, int sample, int Function(T) end) {
    var low = 0;
    var high = items.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (end(items[mid]) <= sample) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  void addSoloSpan(SoloSpan span,
      {required int sampleRate, int offset = 0, bool provisional = false}) {
    if (span.end <= span.start) return;
    final midi = span.midi;
    if (midi == null) {
      if (!provisional && span.kind == SoloSpanKind.uncertain) {
        _uncertainPitch
            .add((start: span.start + offset, end: span.end + offset));
      }
      return;
    }
    addWindow(
      [NoteEvent(0, (span.end - span.start) * 1000 / sampleRate, midi, 127)],
      start: span.start + offset,
      end: span.end + offset,
    );
  }

  void addWindow(List<NoteEvent> events,
      {required int start,
      required int end,
      int midiShift = 0,
      int captureStart = 0,
      bool model = false}) {
    final realStart = math.max(start, captureStart);
    if (end <= realStart) return;
    if (model) _addModelCoverage(realStart, end);

    // Future windows start at or after this one. Finished notes can stay
    // out of the rolling event matcher while remaining in the full score.
    final finished = _notes.where((note) => note.end <= realStart).toList();
    if (finished.isNotEmpty) {
      _archived.addAll(finished);
      _recentArchived.addAll(finished.where((note) => !note.isPercussion));
      _ordered(_recentArchived);
      if (_recentArchived.length > _historyLimit) {
        _recentArchived.removeRange(0, _recentArchived.length - _historyLimit);
      }
      _notes.removeWhere((note) => note.end <= realStart);
    }
    final recognized = <PracticedNote>[];
    for (final event in events) {
      if (!event.onMs.isFinite || !event.offMs.isFinite) continue;
      final rawOn = start + (event.onMs * _sampleRate / 1000).round();
      final on = math.max(realStart, rawOn);
      final off =
          math.min(end, start + (event.offMs * _sampleRate / 1000).round());
      if (off > on) {
        recognized.add(PracticedNote(
            event.isPercussion ? event.midi : event.midi - midiShift,
            event.program,
            on,
            off,
            null,
            0,
            velocity: event.velocity,
            attack: rawOn == on ? event.attack : null));
      }
    }
    recognized.sort((a, b) => a.start.compareTo(b.start));

    final updated = <PracticedNote>[];
    for (final note in recognized) {
      final samples = <double>[];
      for (final pitch in _pitch) {
        if (note.isPercussion || pitch.end > note.end) break;
        final pitchStart = pitch.end - pitchWindowSamples;
        if (pitch.midi != note.midi || pitchStart < note.start + _attackGuard) {
          continue;
        }
        final overlaps = recognized.any((other) =>
            !identical(note, other) &&
            !other.isPercussion &&
            other.start < pitch.end &&
            other.end > pitchStart);
        if (!overlaps) samples.add(pitch.cents);
      }
      samples.sort();
      final middle = samples.length ~/ 2;
      final median = samples.length < NoteIntonation.minObservations
          ? null
          : (samples[middle] + samples[(samples.length - 1) ~/ 2]) / 2;

      // Rolling inference windows see the same sounding note more than once.
      // Only merge overlapping events and match each previous event once, so
      // repeated strikes in a window stay separate.
      PracticedNote? previous;
      var bestOverlap = 0;
      for (final candidate in _notes) {
        if (candidate.midi != note.midi || candidate.program != note.program) {
          continue;
        }
        final overlap = math.min<int>(candidate.end, note.end) -
            math.max<int>(candidate.start, note.start);
        if (overlap > bestOverlap) {
          previous = candidate;
          bestOverlap = overlap;
        }
      }
      _notes.remove(previous);

      final keepPrevious = previous != null &&
          previous.start < start &&
          previous._observations > samples.length;
      final previousAttack = previous != null &&
          (previous.start < note.start ||
              (previous.start == note.start && previous.attack != null));
      updated.add(PracticedNote(
        note.midi,
        note.program,
        math.min(note.start, previous?.start ?? note.start),
        note.end,
        keepPrevious ? previous.cents : median,
        keepPrevious ? previous._observations : samples.length,
        velocity: previousAttack ? previous.velocity : note.velocity,
        attack: previousAttack ? previous.attack : note.attack,
        measurementWindowSamples:
            keepPrevious ? previous.measurementWindowSamples : null,
      ));
    }
    _notes.addAll(updated);
  }

  // Successful windows arrive in capture order. The final window can share
  // the same left edge as the last preview when the take is short.
  void _addModelCoverage(int start, int end) {
    if (_modelCoverage.isNotEmpty && _modelCoverage.last.end >= start) {
      final last = _modelCoverage.removeLast();
      _modelCoveredSamples -= last.end - last.start;
      start = math.min(start, last.start);
      end = math.max(end, last.end);
    }
    _modelCoverage.add((start: start, end: end));
    _modelCoveredSamples += end - start;
  }
}
