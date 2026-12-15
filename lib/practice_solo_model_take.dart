// SPDX-License-Identifier: MPL-2.0

import 'intonation_history.dart';
import 'practice_audio_attacks.dart';
import 'practice_continuous_pitch.dart';
import 'practice_solo_decoder.dart';
import 'transcription.dart';

typedef PracticeSoloModelResult = ({
  List<PracticedNote> notes,
  List<SampleInterval> coverage,
});

class PracticeSoloModelTake {
  PracticeSoloModelTake({required this.sampleLimit, required this.sampleRate});

  final int sampleLimit;
  final int sampleRate;
  final _segments = <int, _SoloModelCaptureSegment>{};

  bool get hasData =>
      _segments.values.any((segment) => segment.timeline.hasData);

  void addAudio(List<double> samples, {required int segmentStart}) {
    if (samples.isEmpty) return;
    final segment = _segments.putIfAbsent(
        segmentStart,
        () => _SoloModelCaptureSegment(
            sampleLimit: sampleLimit - segmentStart, sampleRate: sampleRate));
    segment.addAudio(samples);
  }

  void endSegment(int segmentStart) => _segments[segmentStart]?.endAudio();

  // A result from the stop drain can arrive after this segment has ended.
  // Its capture-clock start still addresses the original segment.
  void addWindow(BasicPitchNoteHeads heads,
      {required int windowStart,
      required int captureStart,
      required int captureEnd,
      required int segmentStart,
      required int midiShift}) {
    final segment = _segments[segmentStart];
    if (segment == null) return;
    segment.midiShift = midiShift;
    segment.timeline.addWindow(
        windowStart: windowStart - segmentStart,
        captureStart: captureStart - segmentStart,
        captureEnd: captureEnd - segmentStart,
        notes: heads.note,
        onsets: heads.onset);
  }

  PracticeSoloModelResult decode(int endSample) {
    final notes = <PracticedNote>[];
    final coverage = <SampleInterval>[];
    for (final MapEntry(key: start, value: segment) in _segments.entries) {
      final end = segment.limitSamples(endSample - start);
      notes.addAll(segment.decode(start, end));
      for (final range in segment.timeline.coverage(endSample: end)) {
        final rangeStart = start + range.start;
        final rangeEnd = start + range.end;
        if (coverage.isNotEmpty && coverage.last.end == rangeStart) {
          coverage.last = (start: coverage.last.start, end: rangeEnd);
        } else {
          coverage.add((start: rangeStart, end: rangeEnd));
        }
      }
    }
    return (notes: notes, coverage: coverage);
  }
}

class _SoloModelCaptureSegment {
  _SoloModelCaptureSegment({required int sampleLimit, required int sampleRate})
      : timeline = PracticeContinuousPitch(sampleLimit, growOnDemand: true),
        _tracker = PracticeAudioAttackTracker(sampleRate);

  final PracticeContinuousPitch timeline;
  PracticeAudioAttackTracker? _tracker;
  PracticeAudioAttacks? _attacks;
  int _samples = 0;
  int midiShift = 0;

  void addAudio(List<double> samples) {
    if (_tracker case final tracker?) {
      tracker.add(samples);
      _samples += samples.length;
    }
  }

  void endAudio() {
    if (_tracker case final tracker?) {
      _attacks = tracker.finish();
      _tracker = null;
    }
  }

  int limitSamples(int limit) => limit < _samples ? limit : _samples;

  List<PracticedNote> decode(int segmentStart, int samples) {
    if (samples <= 0 || !timeline.hasData) return const [];
    endAudio();
    final notes = timeline.decode(
      const PracticeSoloDecoder(switchCost: .75),
      refineOnsets: true,
      maxAddedOverlapFrames: 0,
      endSample: samples,
    );
    final anchored =
        timeline.anchorSoloStarts(notes, _attacks!, minimumActivation: .20);
    if (midiShift == 0 && segmentStart == 0) return anchored;
    return [
      for (final note in anchored)
        PracticedNote(note.midi - midiShift, note.program,
            note.start + segmentStart, note.end + segmentStart, null, 0,
            velocity: note.velocity, attack: note.attack),
    ];
  }
}

PracticeSoloModelResult decodePracticeSoloModelTake(
        (PracticeSoloModelTake, int) input) =>
    input.$1.decode(input.$2);
