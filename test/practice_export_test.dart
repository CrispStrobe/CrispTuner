// SPDX-License-Identifier: MPL-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/detectors.dart';
import 'package:flutter_tuner/intonation_history.dart';
import 'package:flutter_tuner/pitch_frame.dart';
import 'package:flutter_tuner/practice_export.dart';
import 'package:flutter_tuner/practice_import.dart';
import 'package:flutter_tuner/practice_model_trace.dart';
import 'package:flutter_tuner/practice_score.dart';
import 'package:flutter_tuner/practice_score_edits.dart';
import 'package:flutter_tuner/temperament.dart';
import 'package:flutter_tuner/transcription.dart';
import 'package:flutter_tuner/tuner_core.dart';

void main() {
  test('model trace keeps overlapping windows in order within its limit', () {
    final trace = PracticeModelTrace();
    final note =
        Float32List(BasicPitchGeometry.frames * BasicPitchGeometry.noteBins);
    final activations = (
      note: note,
      onset: Float32List(note.length),
      contour: Float32List(
          BasicPitchGeometry.frames * BasicPitchGeometry.contourBins),
    );
    for (var i = 0; i <= PracticeModelTrace.maxWindows; i++) {
      note[BasicPitchGeometry.noteBins] = i / 8;
      trace.add(activations,
          windowStart: i * 512,
          captureStart: i * 512 + 1,
          captureEnd: i * 512 + 1024,
          midiShift: 0);
    }

    final rows = const LineSplitter()
        .convert(utf8.decode(trace.encode(8192)))
        .map(jsonDecode)
        .toList();
    expect(trace.atLimit, isTrue);
    expect(rows, hasLength(PracticeModelTrace.maxWindows + 1));
    expect(rows.first['frameHopSamples'], 512);
    expect(rows[1]['firstFrame'], 1);
    expect(rows[1]['frameCount'], 1);
    expect(rows[1]['note'].first, 0);
    expect(rows.last['note'].first, 7 / 8);
  });

  test('pitch, duration and removal edits undo in order on repeated notes', () {
    const first = PracticedNote(50, -1, 0, 10000, 4, 3);
    const second = PracticedNote(50, -1, 10000, 20000, -2, 3);
    const corrected = PracticedNote(52, -1, 0, 10000, null, 0);
    const shortened = PracticedNote(52, -1, 0, 6000, null, 0);
    const extended = PracticedNote(52, -1, 0, 19000, null, 0);
    final contour = IntonationHistory();
    for (final end in [16000, 17000, 18000]) {
      contour.addPitch(end, 50, -2);
    }
    final edits = PracticeScoreEdits();
    List<PracticedNote> score() => edits.apply([first, second], contour);

    edits.correct(first, corrected);
    edits.remove(score().first);
    expect(score().first, same(corrected));
    expect(edits.excluded, {corrected});
    edits.undo();
    expect(edits.excluded, isEmpty);
    expect(score().first.midi, 52);
    expect(score().last.cents, -2);
    edits.correct(score().first, extended);
    expect(score().first.end, 19000);
    expect(score().last.cents, isNull);
    edits.correct(score().first, shortened);
    expect(score().first.end, 6000);
    expect(score().last.cents, -2);
    edits.undo();
    expect(score().last.cents, isNull);
    edits.undo();
    expect(score().first.end, 10000);
    expect(score().last.cents, -2);
    edits.correct(score().first, first);
    expect(edits.hasChanges, isFalse);
    edits.undo();
    expect(score().first.midi, 52);
    edits.undo();
    expect(score(), [first, second]);
    expect(edits.canUndo, isFalse);
  });

  const rate = 44100;
  final reference = PitchTable(
    a4Frequency: 442,
    temperament: TemperamentTable(Temperament.equal),
  );
  late IntonationHistory history;

  Uint8List encode(PracticeExportFormat format,
          {bool showCents = true,
          PracticeNotation notation = const PracticeNotation(),
          Set<PracticedNote> excludedScoreNotes = const {}}) =>
      encodePracticeExport(
        format,
        history: history,
        sampleRate: rate,
        durationSamples: rate,
        reference: reference,
        toleranceCents: 8,
        tempo: 120,
        notation: notation,
        excludedScoreNotes: excludedScoreNotes,
        showCents: showCents,
        formatCents: (value) => '+${value.round()}¢',
      );

  setUp(() {
    history = IntonationHistory();
    for (final end in [12500, 13524, 14548]) {
      history.addPitch(end, 50, 7);
    }
    history.addWindow(
      const [
        NoteEvent(125, 625, 50, 94, 42, (note: 0.8, onset: 0.9)),
        NoteEvent(750, 875, 36, 100, 128),
      ],
      start: 0,
      end: rate,
      model: true,
    );
    history.finalizeCenters();
  });

  test('pitch trace keeps low-confidence frequencies out of the accepted CSV',
      () {
    final frame = PitchFrameBuffer().add([0.25, -0.25],
        endSample: 2,
        sampleRate: rate,
        estimate: const PitchEstimate(198, 0.6, true),
        refinedHz: 196.2);
    history.pitchTrace
        .add(frame, detector: DetectorKind.yin, acceptedForTuning: false);
    final rows = const LineSplitter()
        .convert(utf8.decode(encode(PracticeExportFormat.pitchTrace)));
    expect(rows, hasLength(2));
    expect(rows.last, '0,2,0,44100,yin,198.0,196.2,true,0.6,0.25,false');
    expect(utf8.decode(encode(PracticeExportFormat.csv)),
        isNot(contains('196.2')));
    history.clear();
    expect(history.pitchTrace.isNotEmpty, isFalse);
  });

  test('MusicXML and MIDI round-trip the pitched score', () {
    Iterable<int> pitches(Score score) => score.measures
        .expand((measure) => measure.elements.whereType<NoteElement>())
        .expand((note) => note.pitches.map((pitch) => pitch.midiNumber));

    final xmlBytes = encode(PracticeExportFormat.musicXml);
    final xml = utf8.decode(xmlBytes);
    expect(xml, contains('+7¢'));
    expect(utf8.decode(encode(PracticeExportFormat.musicXml, showCents: false)),
        isNot(contains('+7¢')));
    final xmlScore =
        decodePracticeReference(('take.musicxml', xmlBytes)).staves.single;
    expect(pitches(xmlScore), [50]);

    final midi = encode(PracticeExportFormat.midi);
    final midiScore = decodePracticeReference(('TAKE.MID', midi)).staves.single;
    expect(pitches(midiScore), [50]);
    expect(midiScore.tempo?.quarterBpm, 120);
    // Tempo meta event at tick zero, 500,000 microseconds per quarter.
    expect(midi.sublist(22, 29), [0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20]);
  });

  test('key signature suggestion covers all twelve diatonic pitch sets', () {
    for (var fifths = -5; fifths <= 6; fifths++) {
      final tonic = 60 + (fifths * 7) % 12;
      final notes = [
        for (final (index, interval) in [0, 2, 4, 5, 7, 9, 11].indexed)
          PracticedNote(
              tonic + interval, -1, index * 100, (index + 1) * 100, null, 0),
        // Brief chromatic transition and sustained percussion.
        PracticedNote(tonic + 1, -1, 700, 715, null, 0),
        PracticedNote(tonic + 1, 128, 0, 715, null, 0),
      ];
      expect(suggestPracticeKeySignature(notes), fifths);
    }
  });

  test('score exports omit only the selected occurrence and keep the beat', () {
    history.clear();
    history.addWindow(
      const [NoteEvent(0, 500, 50, 90), NoteEvent(500, 1000, 50, 90)],
      start: 0,
      end: rate,
    );
    final excluded = {history.notes.first};
    for (final (format, name) in [
      (PracticeExportFormat.musicXml, 'take.musicxml'),
      (PracticeExportFormat.midi, 'take.mid'),
    ]) {
      final score = decodePracticeReference(
          (name, encode(format, excludedScoreNotes: excluded))).staves.single;
      final elements = score.measures.first.elements;
      expect(elements.first, isA<RestElement>());
      expect(elements.whereType<NoteElement>().single.pitches.single.midiNumber,
          50);
    }
    final json = jsonDecode(utf8.decode(
        encode(PracticeExportFormat.json, excludedScoreNotes: excluded)));
    final events = json['events'] as List;
    expect(events, hasLength(2));
    expect(events.first['excludedFromScore'], isTrue);
    expect(events.last['excludedFromScore'], isNull);
    expect(events.last['startSample'], rate ~/ 2);
  });

  test('key signature suggestion abstains on sparse and ambiguous notes', () {
    List<PracticedNote> notes(List<int> pitches) => [
          for (final (index, midi) in pitches.indexed)
            PracticedNote(midi, -1, index * 100, (index + 1) * 100, null, 0),
        ];
    expect(suggestPracticeKeySignature(notes([50, 54, 57, 62])), isNull);
    expect(
        suggestPracticeKeySignature(notes([50, 52, 54, 55, 57, 59])), isNull);
    expect(
        suggestPracticeKeySignature(
            notes(List.generate(12, (pitchClass) => 60 + pitchClass))),
        isNull);
  });

  test('a 6/8 tenor score respells notes and ties a held note across the bar',
      () {
    const notation = PracticeNotation(
        meter: TimeSignature(6, 8), fifths: -2, clef: Clef.tenor);
    final practice = engravePracticeScore(
      const [PracticedNote(70, -1, 0, 77175, -9, 3)],
      tempo: 120,
      notation: notation,
      showCents: true,
      formatCents: (value) => '${value.round()}¢',
    );
    final score = practice.score;
    expect(score.timeSignature, notation.meter);
    expect(score.clef, Clef.tenor);
    expect(score.keySignature.fifths, -2);
    expect(score.measures, hasLength(2));
    final first = score.measures.first.elements.single as NoteElement;
    final second = score.measures.last.elements.first as NoteElement;
    expect(first.pitches.single, const Pitch(Step.b, alter: -1));
    expect(first.duration, const NoteDuration(DurationBase.half, dots: 1));
    expect(first.tieToNext, isTrue);
    expect(second.duration, NoteDuration.eighth);
    expect(second.tieToNext, isFalse);
    expect(score.measures.last.elements.last, isA<RestElement>());
    expect(score.annotations.single.text, '-9¢');
    expect(PracticeNotation.fromReference(score).meter, notation.meter);

    final xml = decodePracticeReference((
      'take.musicxml',
      encode(PracticeExportFormat.musicXml, notation: notation)
    )).staves.single;
    expect(xml.timeSignature, const TimeSignature(6, 8));
    expect(xml.keySignature.fifths, -2);
    expect(xml.clef, Clef.tenor);
    final midi = decodePracticeReference(
            ('take.mid', encode(PracticeExportFormat.midi, notation: notation)))
        .staves
        .single;
    expect(midi.timeSignature, const TimeSignature(6, 8));
    final json = jsonDecode(
            utf8.decode(encode(PracticeExportFormat.json, notation: notation)))
        as Map<String, dynamic>;
    expect(json['scoreNotation'],
        {'beats': 6, 'beatUnit': 8, 'fifths': -2, 'clef': 'tenor'});
  });

  test('measurement files preserve the sample clock and model evidence', () {
    final data = jsonDecode(utf8.decode(encode(PracticeExportFormat.json)))
        as Map<String, dynamic>;
    expect(data['referenceA4Hz'], 442);
    expect(data.containsKey('referencePassage'), isFalse);
    expect(data['modelCoverage'], [
      {'startSample': 0, 'endSample': rate},
    ]);
    expect(data['events'], [
      {
        'startSample': 5513,
        'endSample': 27563,
        'midi': 50,
        'velocity': 94,
        'program': 42,
        'cents': 7,
        'attack': {'note': 0.8, 'onset': 0.9},
      },
      {
        'startSample': 33075,
        'endSample': 38588,
        'midi': 36,
        'velocity': 100,
        'program': 128,
        'cents': null,
      },
    ]);
    expect(data['pitchObservations'], hasLength(3));
    expect(
        utf8.decode(encode(PracticeExportFormat.csv)),
        'end_sample,sample_rate_hz,midi,cents\r\n'
        '12500,44100,50,7.0\r\n'
        '13524,44100,50,7.0\r\n'
        '14548,44100,50,7.0\r\n');
  });
}
