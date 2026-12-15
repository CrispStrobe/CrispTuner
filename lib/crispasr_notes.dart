/// What both CrispASR backends — native over FFI, browser over WebAssembly —
/// do to the audio on the way in and to the note events on the way out.
///
/// Kept in one place because the two runtimes must describe the same
/// instant: if one resampled differently or kept a different tail, the same
/// chord would show different notes depending on where the app ran, for no
/// reason a user could see.
library;

import 'dart:typed_data';

import 'band_limited_resampler.dart';
import 'transcription.dart';

export 'transcription.dart' show NoteEvent;

/// The same span the ONNX decoder averages — 8 frames of 256 samples at
/// 22050 Hz, 93 ms — so every backend describes the same instant.
const double noteTailSeconds = BasicPitchDecoder.defaultTailFrames *
    BasicPitchGeometry.frameHop /
    BasicPitchGeometry.sampleRate;

final _speechModelRate = BandLimitedResampler(
  BasicPitchGeometry.sampleRate,
  16000,
);

/// Convert each model window with zero timestamp shift. Basic Pitch already
/// runs at the capture path's decimated rate of 22.05 kHz.
Float32List toModelRate(Float64List window, int rate) {
  if (rate == BasicPitchGeometry.sampleRate) {
    return Float32List.fromList(window);
  }
  final converter = rate == _speechModelRate.outputRate
      ? _speechModelRate
      : BandLimitedResampler(BasicPitchGeometry.sampleRate, rate);
  return converter.convert(window);
}

/// The notes still sounding in the last [noteTailSeconds] of a window that
/// lasted [windowMs], loudest first.
List<TranscribedNote> notesInTail(Iterable<NoteEvent> events, double windowMs) {
  final from = windowMs - noteTailSeconds * 1000;
  final notes = <TranscribedNote>[];
  for (final e in events) {
    if (e.offMs < from || e.onMs > windowMs) continue;
    notes.add(TranscribedNote(
      e.midi,
      (e.velocity / 127).clamp(0.0, 1.0),
      e.onMs >= from ? 1.0 : 0.0,
      program: e.program,
    ));
  }
  notes.sort((a, b) => b.strength.compareTo(a.strength));
  return notes;
}
