// SPDX-License-Identifier: MPL-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/practice_import.dart';

Uint8List _xml(String body) =>
    utf8.encode('<score-partwise>$body</score-partwise>');

void main() {
  test('MusicXML keeps separate selectable staves and written pitches', () {
    final input = _xml('''
      <part-list><score-part id="P1"><part-name>Cello</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions><staves>2</staves>
          <clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef>
        </attributes>
        <note><pitch><step>A</step><octave>4</octave></pitch>
          <duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <backup><duration>1</duration></backup>
        <note><pitch><step>D</step><octave>3</octave></pitch>
          <duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
      </measure></part>
    ''');
    final ref = decodePracticeReference(('duet.xml', input));
    expect(ref.staves, hasLength(2));
    expect(ref.staves.map((staff) => staff.clef), [Clef.treble, Clef.bass]);
    expect(ref.staves.map((staff) {
      final bar = staff.measures.single;
      return [...bar.elements, ...bar.voice2]
          .whereType<NoteElement>()
          .single
          .pitches
          .single
          .midiNumber;
    }), [69, 50]);
  });

  test('rejects oversized, deeply nested, and implausibly long XML', () {
    final nested = List.filled(33, '<a>').join();
    final closes = List.filled(33, '</a>').join();
    for (final input in [
      Uint8List(referenceByteLimit + 1),
      _xml('$nested$closes'),
      _xml('<part id="P1"><measure><forward><duration>999999</duration>'
          '</forward></measure></part>'),
      _xml('<part id="P1"><measure><attributes><staves>17</staves>'
          '</attributes></measure></part>'),
    ]) {
      expect(() => decodePracticeReference(('reference.xml', input)),
          throwsFormatException);
    }
  });

  test('rejects truncated MIDI and a track outside the practice range', () {
    final midi = scoreToMidi(Score(
      clef: Clef.bass,
      measures: [
        Measure([
          NoteElement(
            id: 'a',
            pitches: [Pitch.fromMidi(50)],
            duration: NoteDuration.quarter,
          )
        ])
      ],
    ));
    expect(
        () => decodePracticeReference(
            ('take.mid', Uint8List.sublistView(midi, 0, midi.length - 1))),
        throwsFormatException);
    // The byte at the first event is its delta. A two-byte delta of 4096
    // ticks already exceeds the practice limit at one tick per quarter.
    final longTrack = Uint8List.fromList([
      ...midi.take(22),
      0xa0,
      0,
      ...midi.skip(23),
    ]);
    ByteData.sublistView(longTrack)
      ..setUint16(12, 1)
      ..setUint32(18, longTrack.length - 22);
    expect(() => decodePracticeReference(('take.mid', longTrack)),
        throwsFormatException);
  });
}
