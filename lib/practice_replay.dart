import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'intonation_history.dart';

/// Plays score notes on the capture clock. Only one timer is
/// queued, regardless of take length.
class PracticeReplay {
  Timer? _timer;
  final _clock = Stopwatch();
  int _segmentStart = 0;
  int _segmentEnd = 0;
  int _sampleRate = 0;

  /// Follow the same note and gap boundaries used to schedule the tones.
  int? get positionSamples => !_clock.isRunning
      ? null
      : math.min(
          _segmentEnd,
          _segmentStart + _clock.elapsedMicroseconds * _sampleRate ~/ 1000000,
        );

  /// An [endSample] after the last note keeps playback silent until that point.
  void start(
    List<PracticedNote> notes, {
    required int sampleRate,
    int? startSample,
    int? endSample,
    bool loop = false,
    required void Function(Set<PracticedNote>, List<PracticedNote> attacks)
        play,
    required void Function() silence,
    required void Function() onDone,
  }) {
    stop();
    final changes = SplayTreeMap<int,
        ({List<PracticedNote> start, List<PracticedNote> end})>();
    for (final note in notes) {
      final start = math.max(note.start, startSample ?? note.start);
      if (note.end <= start) continue;
      changes.putIfAbsent(start, () => (start: [], end: [])).start.add(note);
      changes.putIfAbsent(note.end, () => (start: [], end: [])).end.add(note);
    }
    if (changes.isEmpty) return;
    if (startSample != null) {
      changes.putIfAbsent(startSample, () => (start: [], end: []));
    }
    if (endSample != null && endSample > changes.lastKey()!) {
      changes[endSample] = (start: [], end: []);
    }

    _sampleRate = sampleRate;
    var ordered = changes.entries.iterator..moveNext();
    final sounding = <PracticedNote>{};

    Duration delay(int samples) =>
        Duration(microseconds: (samples * 1000000 / sampleRate).round());

    void playNext() {
      final current = ordered.current;
      for (final note in current.value.end) {
        sounding.remove(note);
      }
      sounding.addAll(current.value.start);
      if (!ordered.moveNext()) {
        if (loop) {
          ordered = changes.entries.iterator..moveNext();
          playNext();
          return;
        }
        silence();
        stop();
        onDone();
        return;
      }
      final next = ordered.current.key;
      _trackSegment(current.key, next);
      if (sounding.isEmpty) {
        silence();
      } else {
        play(sounding, current.value.start);
      }
      _timer = Timer(delay(next - current.key), playNext);
    }

    playNext();
  }

  void _trackSegment(int start, int end) {
    _segmentStart = start;
    _segmentEnd = end;
    _clock
      ..reset()
      ..start();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _clock.stop();
  }
}
