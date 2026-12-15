// SPDX-License-Identifier: MPL-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'transcription.dart';

/// Keeps the first few completed Basic Pitch windows from an opted-in take.
/// Overlapping windows remain distinct so decoding can be inspected per run.
class PracticeModelTrace {
  static const maxWindows = 8;
  static const frameHopSamples = BasicPitchGeometry.frameHop * 2;
  static const sampleRate = BasicPitchGeometry.sampleRate * 2;

  final _windows = <Map<String, Object>>[];

  bool get isNotEmpty => _windows.isNotEmpty;
  bool get atLimit => _windows.length >= maxWindows;

  void add(
    BasicPitchActivations activations, {
    required int windowStart,
    required int captureStart,
    required int captureEnd,
    required int midiShift,
  }) {
    if (atLimit) return;
    int frameAtOrAfter(int sample) => ((sample - windowStart) / frameHopSamples)
        .ceil()
        .clamp(0, BasicPitchGeometry.frames);
    final first = frameAtOrAfter(captureStart);
    final end = frameAtOrAfter(captureEnd);
    if (end <= first ||
        activations.note.length !=
            BasicPitchGeometry.frames * BasicPitchGeometry.noteBins ||
        activations.onset.length !=
            BasicPitchGeometry.frames * BasicPitchGeometry.noteBins ||
        activations.contour.length !=
            BasicPitchGeometry.frames * BasicPitchGeometry.contourBins) {
      return;
    }

    Float32List slice(Float32List values, int bins) =>
        values.sublist(first * bins, end * bins);
    _windows.add({
      'type': 'window',
      'windowStartSample': windowStart,
      'captureStartSample': captureStart,
      'captureEndSample': captureEnd,
      'midiShift': midiShift,
      'firstFrame': first,
      'frameCount': end - first,
      'note': slice(activations.note, BasicPitchGeometry.noteBins),
      'onset': slice(activations.onset, BasicPitchGeometry.noteBins),
      'contour': slice(activations.contour, BasicPitchGeometry.contourBins),
    });
  }

  Uint8List encode(int captureSamples) {
    final bytes = BytesBuilder(copy: false);
    void line(Map<String, Object> row) {
      bytes.add(utf8.encode(jsonEncode(row)));
      bytes.addByte(10);
    }

    line({
      'type': 'take',
      'schemaVersion': 1,
      'backend': 'basic-pitch-onnx',
      'captureSamples': captureSamples,
      'sampleRate': sampleRate,
      'frameHopSamples': frameHopSamples,
      'lowestMidi': BasicPitchGeometry.lowestMidi,
      'noteBins': BasicPitchGeometry.noteBins,
      'onsetBins': BasicPitchGeometry.noteBins,
      'contourBins': BasicPitchGeometry.contourBins,
      'windowLimit': maxWindows,
    });
    _windows.forEach(line);
    return bytes.takeBytes();
  }
}
