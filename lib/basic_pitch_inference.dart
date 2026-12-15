// SPDX-License-Identifier: MPL-2.0

import 'dart:typed_data';

import 'package:onnx_runtime_dart/onnx_runtime_dart.dart';

import 'transcription.dart';

/// The bundled export's note, onset and fine pitch activation heads.
/// The note and onset heads have the same shape. Their names are fixed
/// because swapping them silently loses note recall.
const String kNoteHead = 'StatefulPartitionedCall:1';
const String kOnsetHead = 'StatefulPartitionedCall:2';
const String kContourHead = 'StatefulPartitionedCall:0';

/// Run one window through the bundled model and the app's timed decoder.
/// Keep [tracker] between windows from the same capture.
Future<({List<TranscribedNote> notes, List<NoteEvent> events})>
    decodeBasicPitchWindow(
        OnnxModel model, LiveNoteTracker tracker, Float64List window,
        {BasicPitchDecoder? eventDecoder,
        void Function(Float64List note, Float64List onset)? onActivations,
        void Function(Float64List note, Float64List onset, Float64List contour)?
            onFullActivations}) async {
  final input = Float32List(BasicPitchGeometry.windowSamples);
  final length = window.length < input.length ? window.length : input.length;
  for (var i = 0; i < length; i++) {
    input[i] = window[i];
  }

  final outputs = await model.runAsync(
    {
      'serving_default_input_2:0': Tensor.float(input, [1, input.length, 1]),
    },
    onFullActivations == null
        ? const [kNoteHead, kOnsetHead]
        : const [kNoteHead, kOnsetHead, kContourHead],
  );
  final note = Float64List.fromList(outputs[kNoteHead]!.asFloatList());
  final onset = Float64List.fromList(outputs[kOnsetHead]!.asFloatList());
  final events = <NoteEvent>[];
  final notes =
      tracker.track(note, onset, events: events, eventDecoder: eventDecoder);
  onActivations?.call(note, onset);
  if (onFullActivations != null) {
    final contour = Float64List.fromList(outputs[kContourHead]!.asFloatList());
    onFullActivations(note, onset, contour);
  }
  return (notes: notes, events: events);
}
