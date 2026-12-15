import 'dart:typed_data';
// SPDX-License-Identifier: MPL-2.0
import 'dart:convert';

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/advent_scores.dart';
import 'package:flutter_tuner/cello_exercises.dart';
import 'package:flutter_tuner/cello_fingering.dart';
import 'package:flutter_tuner/live_practice_guide.dart';
import 'package:flutter_tuner/practice_alignment.dart';
import 'package:flutter_tuner/practice_import.dart';

void main() {
  test('each carol is a solo and shifts by every chromatic interval', () {
    for (final song in AdventSong.values) {
      final score = buildAdventScore(song);
      final notes = referenceMelody(score)!;
      expect(notes.length, greaterThan(20));
      for (var shift = -12; shift <= 12; shift++) {
        final shifted = referenceMelody(transposePracticeScore(score, shift))!;
        expect(shifted.map((note) => note.midi),
            notes.map((note) => note.midi + shift));
        expect(
            shifted.map((note) => note.start), notes.map((note) => note.start));
      }
    }
  });

  test('the scale and fingering cover open strings and chromatic stops', () {
    final minor = referenceMelody(buildCelloExercise(CelloExercise.aMinor))!;
    expect(minor.take(8).map((note) => note.midi),
        [45, 47, 48, 50, 52, 53, 55, 57]);
    expect(celloFingering(50)?.finger, 0);
    expect(celloFingering(52)?.finger, 1);
    expect(celloFingering(54)?.finger, 3);
    expect(celloFingering(55)?.finger, 4);
    for (var midi = 36; midi <= 81; midi++) {
      expect(celloFingering(midi), isNotNull, reason: 'MIDI $midi');
    }
    expect(celloFingering(35), isNull);
  });

  test(
      'live guide holds a target during a correction and follows confirmed attacks',
      () {
    final guide = LivePracticeGuide([
      (midi: 50, start: 0, end: 1),
      (midi: 52, start: 1, end: 2),
      (midi: 52, start: 2, end: 3),
    ]);
    void observe(int? midi, {bool audible = false}) {
      for (var i = 0; i < 3; i++) {
        guide.observe(midi == null ? null : 150, midi,
            audible: audible || midi != null);
      }
    }

    observe(52);
    expect(guide.target, 50);
    observe(50);
    observe(51);
    expect(guide.target, 50);
    observe(52);
    expect(guide.index, 1);
    observe(52);
    expect(guide.index, 1);
    observe(null, audible: true);
    expect(guide.waitingForPitch, isTrue);
    observe(52);
    expect(guide.index, 1);
    observe(null);
    expect(guide.hz, isNull);
    expect(guide.waitingForPitch, isFalse);
    observe(null, audible: true);
    expect(guide.waitingForPitch, isTrue);
    observe(52);
    expect(guide.index, 2);
  });

  test('a recent confirmed bow split advances exactly one repeated target', () {
    final guide = LivePracticeGuide([
      for (var index = 0; index < 3; index++)
        (midi: 50, start: index.toDouble(), end: index + 1.0),
    ]);
    void hold() {
      for (var i = 0; i < 3; i++) {
        guide.observe(146.83, 50, audible: true);
      }
    }

    hold();
    hold();
    expect(guide.index, 0);
    guide.observe(null, null, audible: true, repeatedMidi: 50);
    guide.observe(null, null, audible: true);
    hold();
    expect(guide.index, 1);
    hold();
    expect(guide.index, 1);

    guide.observe(null, null, audible: true, repeatedMidi: 50);
    for (var i = 0; i < 5; i++) {
      guide.observe(null, null, audible: true);
    }
    hold();
    expect(guide.index, 1);
  });

  test('holding a target keeps repeat evidence out of follow mode', () {
    final cues = <ReferenceCue>[];
    final notes = referenceMelody(
        buildCelloExercise(CelloExercise.repeatedBows),
        cues: cues)!;
    final guide = LivePracticeGuide(notes, cues: cues);
    expect(guide.holdingTarget, isFalse);
    guide.setHoldingTarget(true);
    guide.clearSignal();
    expect(guide.holdingTarget, isTrue);
    for (var i = 0; i < 9; i++) {
      guide.observe(146.83, 50, audible: true, cents: 18);
    }
    guide.observe(146.83, 50, audible: true, repeatedMidi: 50, cents: -12);
    for (var i = 0; i < 2; i++) {
      guide.observe(146.83, 50, audible: true, cents: -12);
    }
    expect(guide.index, 0);

    guide.setHoldingTarget(false);
    for (var i = 0; i < 3; i++) {
      guide.observe(146.83, 50, audible: true);
    }
    expect(guide.index, 0);
    guide.observe(146.83, 50, audible: true, repeatedMidi: 50);
    expect(guide.index, 1);
    expect(guide.otherMeasureReadings, {'note0': -12});
  });

  test('each confirmed pitch in a quick run is ready for the next attack', () {
    final guide = LivePracticeGuide([
      for (final (index, pitch) in [50, 52, 54, 55, 55, 57].indexed)
        (midi: pitch, start: index.toDouble(), end: index + 1.0),
    ]);
    void hold(int midi, {int frames = 3}) {
      for (var i = 0; i < frames; i++) {
        guide.observe(150, midi, audible: true);
      }
    }

    for (final (index, midi) in [50, 52, 54, 55].indexed) {
      hold(midi);
      expect(guide.index, index);
    }
    hold(55);
    expect(guide.index, 3);
    guide.observe(150, 55, audible: true, repeatedMidi: 55);
    expect(guide.index, 4);
    hold(55, frames: 2);
    hold(57);
    expect(guide.index, 5);
  });

  test('a notehead selects a cue only in the displayed measure occurrence', () {
    final cues = <ReferenceCue>[];
    final notes =
        referenceMelody(buildCelloExercise(CelloExercise.dMajor), cues: cues)!;
    final guide = LivePracticeGuide(notes, cues: cues);
    final first = guide.cue!;
    guide.selectCue(first, 'note2');
    expect(guide.target, 54);
    guide.move(2);
    expect(guide.index, 4);
    guide.selectCue(first, 'note2');
    expect(guide.index, 4);
    guide.selectCue(guide.cue!, 'note2');
    expect(guide.index, 6);
  });

  test('live measure keeps the latest stable reading for each played cue', () {
    final cues = <ReferenceCue>[];
    final notes =
        referenceMelody(buildCelloExercise(CelloExercise.dMajor), cues: cues)!;
    final guide = LivePracticeGuide(notes, cues: cues);
    void hold(int midi, double cents, [int frames = 3]) {
      for (var i = 0; i < frames; i++) {
        guide.observe(150, midi, audible: true, cents: cents);
      }
    }

    hold(50, -20);
    hold(50, 14, 9);
    hold(52, -9);
    expect(guide.index, 1);
    expect(guide.otherMeasureReadings, {'note0': 14});
    guide.move(1);
    expect(guide.otherMeasureReadings, {'note0': 14, 'note1': -9});
    hold(54, 4, 2);
    guide.clearSignal();
    hold(54, 4, 2);
    guide.move(1);
    expect(guide.otherMeasureReadings, {'note0': 14, 'note1': -9});
    guide.move(-3);
    hold(50, 0);
    guide.move(1);
    expect(guide.otherMeasureReadings, {'note0': 0});
    guide.move(3);
    expect(guide.otherMeasureReadings, isEmpty);
    guide.move(-3);
    expect(guide.otherMeasureReadings, {'note0': 0});
  });

  test('repeated bows keep their own live intonation readings', () {
    final cues = <ReferenceCue>[];
    final notes = referenceMelody(
        buildCelloExercise(CelloExercise.repeatedBows),
        cues: cues)!;
    final guide = LivePracticeGuide(notes, cues: cues);
    for (var i = 0; i < 3; i++) {
      guide.observe(150, 50, audible: true, cents: 15);
    }
    guide.observe(145, 50, audible: true, repeatedMidi: 50, cents: -18);
    for (var i = 0; i < 2; i++) {
      guide.observe(145, 50, audible: true, cents: -18);
    }
    guide.move(1);
    expect(guide.otherMeasureReadings, {'note0': 15, 'note1': -18});
  });

  test('shared compressed MusicXML and text formats keep the melody', () {
    final score = buildAdventScore(AdventSong.leise);
    final musicXml = scoreToMusicXml(score);
    final cases = [
      ('Carol.mxl', writeMusicXmlToMxl(musicXml)),
      ('Carol.abc', Uint8List.fromList(utf8.encode(scoreToAbc(score)))),
      ('Carol.mscz', writeMsczFromMscx(scoreToMscx(score))),
    ];
    for (final (name, bytes) in cases) {
      final received = decodePracticeReference((name, bytes));
      expect(received.title, name);
      expect(referenceMelody(received.staves.single), hasLength(26),
          reason: name);
    }
    final oversized = writeMusicXmlToMxl(' ' * (referenceByteLimit + 1));
    expect(() => decodePracticeReference(('Large.mxl', oversized)),
        throwsFormatException);
  });
}
