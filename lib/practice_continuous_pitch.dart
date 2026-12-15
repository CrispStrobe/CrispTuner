// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;
import 'dart:typed_data';

import 'intonation_history.dart';
import 'transcription.dart';
import 'practice_audio_attacks.dart';

/// Put overlapping model outputs onto one capture-clock grid. At each
/// timestamp, keep the window with the most context on its shorter side.
class PracticeContinuousPitch {
  PracticeContinuousPitch(this.captureSamples, {bool growOnDemand = false})
      : _context = Int32List(growOnDemand ? 0 : _ceilFrame(captureSamples)),
        _coveredThrough =
            Int32List(growOnDemand ? 0 : _ceilFrame(captureSamples)),
        _notes = growOnDemand
            ? Float32List(0)
            : Float64List(_ceilFrame(captureSamples) * _bins),
        _onsets = growOnDemand
            ? Float32List(0)
            : Float64List(_ceilFrame(captureSamples) * _bins) {
    _context.fillRange(0, _context.length, -1);
  }

  static const _hop = BasicPitchGeometry.frameHop * 2;
  static const _rate = BasicPitchGeometry.sampleRate * 2;
  static const _bins = BasicPitchGeometry.noteBins;
  static const _minOnset = .35;
  static int _ceilFrame(int sample) => (sample / _hop).ceil();
  static double _framePosition(double ms) => ms * _rate / (1000 * _hop);
  static int _frameAt(double ms) => _framePosition(ms).round();

  final int captureSamples;
  Int32List _context;
  Int32List _coveredThrough;
  List<double> _notes;
  List<double> _onsets;
  bool _hasData = false;

  bool get hasData => _hasData;

  void addWindow({
    required int windowStart,
    required int captureStart,
    required int captureEnd,
    required List<double> notes,
    required List<double> onsets,
  }) {
    final first = math.max(0, _ceilFrame(captureStart));
    final end = math.min(_ceilFrame(captureSamples), _ceilFrame(captureEnd));
    final firstSource = _ceilFrame(captureStart - windowStart);
    final endSource = math.min(
        BasicPitchGeometry.frames, _ceilFrame(captureEnd - windowStart));
    if (first >= end ||
        firstSource >= endSource ||
        notes.length != BasicPitchGeometry.frames * _bins ||
        onsets.length != notes.length) {
      return;
    }
    _ensureCapacity(end);
    _hasData = true;
    for (var frame = first; frame < end; frame++) {
      final sample = frame * _hop;
      final source = ((sample - windowStart) / _hop)
          .round()
          .clamp(firstSource, endSource - 1);
      final context = math.min(sample - captureStart, captureEnd - sample);
      // Another window can cover more of this cell even if its heads lose
      // the context comparison.
      _coveredThrough[frame] = math.max(
          _coveredThrough[frame], math.min(captureEnd, sample + _hop));
      if (context < _context[frame]) continue;
      _context[frame] = context;
      _notes.setRange(
          frame * _bins, (frame + 1) * _bins, notes, source * _bins);
      _onsets.setRange(
          frame * _bins, (frame + 1) * _bins, onsets, source * _bins);
    }
  }

  void _ensureCapacity(int frames) {
    final old = _context.length;
    if (frames <= old) return;
    final capacity =
        math.min(_ceilFrame(captureSamples), math.max(frames, old * 2));
    _context = Int32List(capacity)
      ..setRange(0, old, _context)
      ..fillRange(old, capacity, -1);
    _coveredThrough = Int32List(capacity)..setRange(0, old, _coveredThrough);
    _notes = Float32List(capacity * _bins)..setRange(0, old * _bins, _notes);
    _onsets = Float32List(capacity * _bins)..setRange(0, old * _bins, _onsets);
  }

  /// Half-open capture ranges supported by at least one activation frame.
  List<SampleInterval> coverage({int? endSample}) {
    final end = math.min(endSample ?? captureSamples, captureSamples);
    final frames = math.min(_ceilFrame(end), _coveredThrough.length);
    final ranges = <SampleInterval>[];
    for (var frame = 0; frame < frames; frame++) {
      final start = frame * _hop;
      final stop = math.min(end, _coveredThrough[frame]);
      if (stop <= start) continue;
      if (ranges.isNotEmpty && ranges.last.end == start) {
        ranges.last = (start: ranges.last.start, end: stop);
      } else {
        ranges.add((start: start, end: stop));
      }
    }
    return ranges;
  }

  List<PracticedNote> decode(BasicPitchDecoder decoder,
      {bool refineOnsets = false,
      PracticeOnsetCheck? checkOnset,
      int? maxAddedOverlapFrames,
      double? weakReleaseThreshold,
      int? endSample}) {
    assert(maxAddedOverlapFrames == null || maxAddedOverlapFrames >= 0);
    final end = math.min(endSample ?? captureSamples, captureSamples);
    final frames = math.min(_ceilFrame(end), _context.length);
    final events = <NoteEvent>[];
    LiveNoteTracker(decoder: decoder)
        .track(_notes, _onsets, frames: frames, events: events);
    final decoded = refineOnsets
        ? _refineOnsets(events, decoder, checkOnset, maxAddedOverlapFrames)
        : events;
    if (weakReleaseThreshold != null) {
      _refineReleases(decoded, decoder, weakReleaseThreshold);
    }
    final history = IntonationHistory();
    history.addWindow(decoded, start: 0, end: end);
    return history.notes;
  }

  /// Anchor an already decoded solo note to a nearby audio attack. The
  /// peak can lead the pitch detector, but cannot add a note or overlap.
  List<PracticedNote> anchorSoloStarts(
      List<PracticedNote> notes, PracticeAudioAttacks attacks,
      {required double minimumActivation}) {
    const minLead = 2 * _hop;
    const maxLead = 8 * _hop;
    var previousEnd = 0;
    final anchored = <PracticedNote>[];
    for (final note in notes) {
      anchored.add(_anchorSoloStart(
          note,
          attacks,
          math.max(previousEnd, note.start - maxLead),
          note.start - minLead,
          minimumActivation));
      previousEnd = math.max(previousEnd, note.end);
    }
    return anchored;
  }

  PracticedNote _anchorSoloStart(
    PracticedNote note,
    PracticeAudioAttacks attacks,
    int earliest,
    int latest,
    double minimumActivation,
  ) {
    if (earliest > latest) return note;
    for (var frame = (note.start - 1) ~/ _hop;
        frame >= earliest ~/ _hop;
        frame--) {
      if (_context[frame] >= 0) continue;
      earliest = (frame + 1) * _hop;
      break;
    }
    final beforeStart = _ceilFrame(note.start);
    final bin = note.midi - BasicPitchGeometry.lowestMidi;
    int? selected;
    for (final sample in attacks.between(earliest, latest)) {
      var supported = 0;
      final first = _ceilFrame(sample);
      for (var frame = first;
          frame < math.min(first + 4, beforeStart);
          frame++) {
        if (_notes[frame * _bins + bin] >= minimumActivation) supported++;
      }
      if (minimumActivation == 0 || supported >= 2) selected = sample;
    }
    return selected == null
        ? note
        : PracticedNote(note.midi, note.program, selected, note.end, null, 0,
            velocity: note.velocity, attack: note.attack);
  }

  List<NoteEvent> _refineOnsets(
      List<NoteEvent> events,
      BasicPitchDecoder decoder,
      PracticeOnsetCheck? checkOnset,
      int? maxAddedOverlapFrames) {
    const maxLeadFrames = 6;
    events.sort((a, b) => a.onMs.compareTo(b.onMs));
    final occupied =
        maxAddedOverlapFrames == null ? null : Uint8List(_context.length);
    if (occupied != null) {
      for (final event in events) {
        occupied.fillRange(_frameAt(event.onMs), _frameAt(event.offMs), 1);
      }
    }
    final previousEnds = <int, int>{};
    final refined = <NoteEvent>[];
    for (final event in events) {
      final bin = event.midi - BasicPitchGeometry.lowestMidi;
      final start = _frameAt(event.onMs);
      final limit =
          math.max(start - maxLeadFrames, previousEnds[event.midi] ?? 0);
      var earliest = start;
      var overlapFrames = 0;
      while (earliest > limit) {
        final frame = earliest - 1;
        if (_context[frame] < 0 ||
            _notes[frame * _bins + bin] < decoder.sustainThreshold) {
          break;
        }
        // The same-pitch release limit excludes a previous occurrence of
        // this note. Occupied frames here belong to other pitches.
        if (occupied != null && occupied[frame] != 0) {
          if (overlapFrames == maxAddedOverlapFrames) break;
          overlapFrames++;
        }
        earliest--;
      }
      var best = start;
      var startSample = start * _hop;
      var strength = _onsets[start * _bins + bin];
      for (var frame = start - 1; frame >= earliest; frame--) {
        final at = frame * _bins + bin;
        final onset = _onsets[at];
        if (onset >= _minOnset && onset > strength) {
          final sample = checkOnset == null
              ? frame * _hop
              : checkOnset(frame * _hop, earliest * _hop, start * _hop - 1);
          if (sample == null) continue;
          best = frame;
          startSample = sample;
          strength = onset;
        }
      }
      previousEnds[event.midi] = _frameAt(event.offMs);
      occupied?.fillRange(startSample ~/ _hop, start, 1);
      refined.add(best == start
          ? event
          : NoteEvent(
              startSample * 1000 / _rate,
              event.offMs,
              event.midi,
              event.velocity,
              event.program,
              (note: _notes[best * _bins + bin], onset: strength)));
    }
    return refined;
  }

  void _refineReleases(
      List<NoteEvent> events, BasicPitchDecoder decoder, double weakThreshold) {
    const minTailFrames = 2;
    const maxTailFrames = 6;
    events.sort((a, b) => a.onMs.compareTo(b.onMs));
    final active = <int>[];
    for (final (index, attack) in events.indexed) {
      active.removeWhere((i) => events[i].offMs <= attack.onMs);
      if ((attack.attack?.onset ?? 0) >= _minOnset) {
        final attackBin = attack.midi - BasicPitchGeometry.lowestMidi;
        // A snapped onset may sit between frames. Start with the first
        // model frame at or after the attack, allowing for roundoff.
        final attackFrame = (_framePosition(attack.onMs) - 1e-8).ceil();
        for (final i in active) {
          final held = events[i];
          if (held.midi == attack.midi ||
              held.onMs >= attack.onMs ||
              held.offMs > attack.offMs) {
            continue;
          }
          final heldBin = held.midi - BasicPitchGeometry.lowestMidi;
          final end = _frameAt(held.offMs);
          final minimumEnd = (_framePosition(held.onMs) - 1e-8).ceil() +
              decoder.minEventFrames;
          final earliest =
              math.max(attackFrame, math.max(end - maxTailFrames, minimumEnd));
          var cut = end;
          while (cut > earliest) {
            final at = (cut - 1) * _bins;
            final old = _notes[at + heldBin];
            final next = _notes[at + attackBin];
            if (old > weakThreshold ||
                next < math.max(old, decoder.sustainThreshold)) {
              break;
            }
            cut--;
          }
          if (end - cut < minTailFrames) continue;
          events[i] = NoteEvent(
              held.onMs,
              BasicPitchGeometry.frameSeconds(cut) * 1000,
              held.midi,
              held.velocity,
              held.program,
              held.attack);
        }
      }
      active.add(index);
    }
  }

  double get frameCoverage => _context.isEmpty
      ? 0
      : _context.where((context) => context >= 0).length / _context.length;
}
