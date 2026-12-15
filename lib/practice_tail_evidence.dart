// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;
import 'dart:typed_data';

import 'intonation_history.dart';
import 'transcription.dart';

/// Interior pitch evidence from chronological Basic Pitch windows. Store
/// MIDI sets on the capture clock without keeping audio or model heads.
class PracticeTailEvidence {
  PracticeTailEvidence(int sampleLimit, {bool requireAgreement = false})
      : _latest = Uint32List(_frameAtOrAfter(sampleLimit) * _words),
        _earlier = requireAgreement
            ? Uint32List(_frameAtOrAfter(sampleLimit) * _words)
            : null;

  static const _hop = BasicPitchGeometry.frameHop * 2;
  static const _edgeGuard = 3 * _hop;
  static const _words = 4;
  static const _rate = BasicPitchGeometry.sampleRate * 2;

  final Uint32List _latest;
  final Uint32List? _earlier;
  bool _hasData = false;
  bool get hasData => _hasData;

  static int _frameAtOrAfter(int sample) => (sample + _hop - 1) ~/ _hop;

  void addWindow(List<NoteEvent> events,
      {required int windowStart,
      required int captureStart,
      required int captureEnd,
      int midiShift = 0}) {
    final realStart = math.max(0, math.max(windowStart, captureStart));
    final first = _frameAtOrAfter(realStart + _edgeGuard);
    final end = math.min(
        _latest.length ~/ _words, _frameAtOrAfter(captureEnd - _edgeGuard));
    if (end <= first) return;

    _hasData = true;
    _earlier?.setRange(first * _words, end * _words, _latest, first * _words);
    _latest.fillRange(first * _words, end * _words, 0);
    for (final event in events) {
      final midi = event.midi - midiShift;
      if (event.isPercussion ||
          !event.onMs.isFinite ||
          !event.offMs.isFinite ||
          midi < 0 ||
          midi > 127) {
        continue;
      }
      final start = windowStart + (event.onMs * _rate / 1000).round();
      final stop = windowStart + (event.offMs * _rate / 1000).round();
      final from = math.max(first, _frameAtOrAfter(start));
      final to = math.min(end, _frameAtOrAfter(stop));
      final bit = 1 << (midi % 32);
      for (var frame = from; frame < to; frame++) {
        _latest[frame * _words + midi ~/ 32] |= bit;
      }
    }
  }

  /// Shorten a tail only when newer interior evidence continuously supports
  /// a competing pitch and there is earlier support for the archived note.
  List<PracticedNote> trim(List<PracticedNote> notes, {int minFrames = 3}) {
    final earlier = _earlier;
    bool supportsTail(int frame, int midi) {
      if (_contains(_latest, frame, midi)) return false;
      if (earlier != null && _contains(earlier, frame, midi)) return false;
      final offset = frame * _words;
      for (var i = 0; i < _words; i++) {
        if ((_latest[offset + i] & (earlier?[offset + i] ?? 0xffffffff)) != 0) {
          return true;
        }
      }
      return false;
    }

    PracticedNote trimNote(PracticedNote note) {
      if (note.isPercussion || note.midi < 0 || note.midi > 127) return note;
      final first = _frameAtOrAfter(note.start);
      final end = _frameAtOrAfter(note.end);
      if (end > _latest.length ~/ _words) return note;
      var cut = end;
      while (cut > first && supportsTail(cut - 1, note.midi)) {
        cut--;
      }
      if (end - cut < minFrames || cut == first) return note;
      for (var frame = first; frame < cut; frame++) {
        if (_contains(_latest, frame, note.midi)) {
          return PracticedNote(
              note.midi, note.program, note.start, cut * _hop, null, 0,
              velocity: note.velocity, attack: note.attack);
        }
      }
      return note;
    }

    return notes.map(trimNote).toList();
  }

  static bool _contains(Uint32List values, int frame, int midi) =>
      (values[frame * _words + midi ~/ 32] & (1 << (midi % 32))) != 0;
}

List<PracticedNote> trimPracticeScoreTails(
        (PracticeTailEvidence, List<PracticedNote>) input) =>
    input.$1.trim(input.$2);
