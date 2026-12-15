// SPDX-License-Identifier: MPL-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'package:crisp_notation/crisp_notation.dart';

import 'intonation_history.dart';
import 'practice_model_trace.dart';
import 'practice_reference.dart' show PracticePassage, practicePassageToJson;
import 'practice_score.dart';
import 'transcription.dart' show BasicPitchScoreSettings;
import 'tuner_core.dart' show PitchTable;

enum PracticeExportFormat {
  musicXml('MusicXML', 'musicxml'),
  midi('MIDI', 'mid'),
  json('JSON', 'json'),
  csv('CSV', 'csv'),
  pitchTrace('Pitch trace (CSV)', 'csv'),
  modelTrace('Basic Pitch trace (JSONL)', 'jsonl');

  const PracticeExportFormat(this.label, this.extension);

  final String label;
  final String extension;

  bool get requiresScore => this == musicXml || this == midi;
}

Uint8List encodePracticeExport(
  PracticeExportFormat format, {
  required IntonationHistory history,
  required int sampleRate,
  required int durationSamples,
  required PitchTable reference,
  required int toleranceCents,
  required int tempo,
  required bool showCents,
  required String Function(double) formatCents,
  PracticeNotation notation = const PracticeNotation(),
  ({
    String title,
    String? exerciseId,
    PracticePassage selection
  })? referencePassage,
  Set<PracticedNote> excludedScoreNotes = const {},
  List<PracticedNote>? scoreNotes,
  bool assistedScore = false,
  bool soloModelScore = false,
  bool trimmedTailScore = false,
  List<SampleInterval>? scoreModelCoverage,
  BasicPitchScoreSettings? basicPitchScoreSettings,
  PracticeModelTrace? modelTrace,
}) {
  if (format == PracticeExportFormat.modelTrace) {
    return (modelTrace ?? (throw StateError('No model trace for this take')))
        .encode(durationSamples);
  }

  if (format.requiresScore) {
    final practice = engravePracticeScore(
      scoreNotes ?? history.notes,
      tempo: tempo,
      showCents: showCents && format == PracticeExportFormat.musicXml,
      formatCents: formatCents,
      notation: notation,
      excludedNotes: excludedScoreNotes,
    );
    return switch (format) {
      PracticeExportFormat.midi => scoreToMidi(practice.score),
      _ => utf8.encode(scoreToMusicXml(practice.score, partName: 'CrispTuner')),
    };
  }

  if (format == PracticeExportFormat.csv) {
    final csv = StringBuffer('end_sample,sample_rate_hz,midi,cents\r\n');
    for (final point in history.pitchObservations) {
      csv.write('${point.end},$sampleRate,${point.midi},${point.cents}\r\n');
    }
    return utf8.encode(csv.toString());
  }

  if (format == PracticeExportFormat.pitchTrace) {
    final csv = StringBuffer(
        'start_sample,end_sample,segment_start_sample,sample_rate_hz,'
        'detector,raw_hz,refined_hz,voiced,confidence,rms,accepted_for_tuning\r\n');
    String number(double? value) =>
        value != null && value.isFinite ? value.toString() : '';
    for (final takeFrame in history.pitchTrace.frames) {
      final frame = takeFrame.analysis;
      csv.write('${takeFrame.startSample},${takeFrame.endSample},'
          '${takeFrame.segmentStart},${frame.sampleRate},'
          '${takeFrame.detector.name},${number(frame.rawHz)},'
          '${number(frame.refinedHz)},${frame.voiced},'
          '${number(frame.confidence)},${number(frame.rms)},'
          '${takeFrame.acceptedForTuning}\r\n');
    }
    return utf8.encode(csv.toString());
  }

  Map<String, Object?> event(PracticedNote note, Set<PracticedNote> excluded) =>
      {
        'startSample': note.start,
        'endSample': note.end,
        'midi': note.midi,
        'velocity': note.velocity,
        'program': note.program,
        'cents': note.cents,
        if (note.measurementWindowSamples case final window?)
          'measurementWindowSamples': window,
        if (excluded.contains(note)) 'excludedFromScore': true,
        if (note.attack case final attack?)
          'attack': {'note': attack.note, 'onset': attack.onset},
      };

  return utf8.encode(const JsonEncoder.withIndent('  ').convert({
    'schemaVersion': 1,
    'sampleRateHz': sampleRate,
    'durationSamples': durationSamples,
    'referenceA4Hz': reference.a4Frequency,
    'temperament': reference.temperament.temperament.name,
    'temperamentRoot': reference.temperament.root,
    'inTuneToleranceCents': toleranceCents,
    if (referencePassage case final passage?)
      'referencePassage': {
        'title': passage.title,
        if (passage.exerciseId case final id?) 'exerciseId': id,
        ...practicePassageToJson(passage.selection),
      },
    'scoreTempoBpm': tempo,
    'scoreNotation': {
      'beats': notation.meter.beats,
      'beatUnit': notation.meter.beatUnit,
      'fifths': notation.fifths,
      'clef': notation.clef?.name,
    },
    'modelCoverage': [
      for (final range in history.modelCoverage)
        {'startSample': range.start, 'endSample': range.end},
    ],
    if (basicPitchScoreSettings case final settings?)
      'basicPitchScoreSettings': {
        'overlapTrimming': settings.overlapTrimming.name,
        'recoverWeakNoteAttacks': settings.assistAttacks,
      },
    'events': [
      for (final note in history.timedEvents)
        event(
            note,
            assistedScore || soloModelScore || trimmedTailScore
                ? const {}
                : excludedScoreNotes),
    ],
    if (scoreNotes != null) ...{
      'scoreSource': switch ((
        soloModelScore,
        assistedScore,
        trimmedTailScore
      )) {
        (true, _, _) => 'soloModel',
        (_, true, _) => 'assisted',
        (_, _, true) => 'trimmedTails',
        _ => 'corrected',
      },
      'scoreEvents': [
        for (final note in scoreNotes) event(note, excludedScoreNotes),
      ],
      if (scoreModelCoverage != null)
        'scoreModelCoverage': [
          for (final range in scoreModelCoverage)
            {'startSample': range.start, 'endSample': range.end},
        ],
    },
    if (history.hasUncertainPitch)
      'uncertainPitch': [
        for (final span in history.uncertainPitch)
          {'startSample': span.start, 'endSample': span.end},
      ],
    'pitchObservations': [
      for (final point in history.pitchObservations)
        {'endSample': point.end, 'midi': point.midi, 'cents': point.cents},
    ],
    if (history.shortPitchObservations.isNotEmpty)
      'shortPitchObservations': [
        for (final point in history.shortPitchObservations)
          {'endSample': point.end, 'midi': point.midi, 'cents': point.cents},
      ],
    if (history.lowBassPitchObservations.isNotEmpty)
      'lowBassPitchObservations': [
        for (final point in history.lowBassPitchObservations)
          {'endSample': point.end, 'midi': point.midi, 'cents': point.cents},
      ],
  }));
}
