// SPDX-License-Identifier: MPL-2.0

import 'detectors.dart';
import 'refinement.dart';
import 'tuner_core.dart';

const shortNotePitchWindowSamples = 2048;
const shortNoteLowestMidi =
    36; // Cello C2, the lowest note in the sample check.
const bassShortNoteLowestMidi = 33; // A1.
const lowBassPitchWindowSamples = 3072;
const lowBassLowestMidi = 28; // Standard-tuning double bass E1.

/// Streams isolated-note pitch measurements on the take sample clock.
/// The scheduler is independent of the live tuner window and median.
class PracticePitchMeasurements {
  PracticePitchMeasurements({
    required int sampleRate,
    required int windowSamples,
  })  : _rate = sampleRate.toDouble(),
        _detector = YinEngine(
            sampleRate: sampleRate.toDouble(), windowSize: windowSamples),
        _windows = SampleWindowScheduler(
            windowSize: windowSamples, hopSize: practicePitchHopSamples);

  final double _rate;
  final YinEngine _detector;
  final SampleWindowScheduler _windows;
  int? _nextSample;
  int _offset = 0;

  void clear() {
    _windows.clear();
    _nextSample = null;
  }

  void add(
    List<double> samples, {
    required int start,
    required PitchTable reference,
    required void Function(int end, int midi, double cents) onMeasurement,
  }) {
    if (_nextSample != start) {
      _windows.clear();
      _offset = start;
    }
    _nextSample = start + samples.length;
    _windows.add(samples, (end, window) {
      final estimate = _detector.analyse(window);
      if (!estimate.pitched ||
          estimate.probability <= PitchSmoother.minProbability) {
        return;
      }
      final hz = refineByOverlapCorrelation(window, estimate.frequency, _rate);
      if (!hz.isFinite || hz <= 0) return;
      final measured = reference.nearestNote(hz);
      final midi = midiForNoteName(measured.note);
      if (midi != null) onMeasurement(end + _offset, midi, measured.cents);
    });
  }
}
