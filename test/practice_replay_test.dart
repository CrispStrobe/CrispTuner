// SPDX-License-Identifier: MPL-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/intonation_history.dart';
import 'package:flutter_tuner/practice_replay.dart';

void main() {
  testWidgets('starting within a chord keeps the remaining note lengths',
      (tester) async {
    final replay = PracticeReplay();
    addTearDown(replay.stop);
    final soundingPitches = <Set<int>>[];
    var finished = false;
    replay.start(
      const [
        PracticedNote(50, -1, 0, 10, null, 0),
        PracticedNote(57, -1, 10, 40, null, 0),
        PracticedNote(60, -1, 20, 30, null, 0),
      ],
      sampleRate: 1000,
      startSample: 22,
      play: (sounding, _) =>
          soundingPitches.add(sounding.map((note) => note.midi).toSet()),
      silence: () => soundingPitches.add({}),
      onDone: () => finished = true,
    );
    expect(soundingPitches, [
      {57, 60}
    ]);
    expect(replay.positionSamples, greaterThanOrEqualTo(22));
    await tester.pump(const Duration(milliseconds: 8));
    expect(soundingPitches.last, {57});
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 10));
    expect(soundingPitches.last, isEmpty);
    expect(finished, isTrue);
  });

  testWidgets('a repeated pitch reattacks while the other voice holds',
      (tester) async {
    final replay = PracticeReplay();
    addTearDown(replay.stop);
    final changes = <(Set<int>, Set<int>)>[];
    var finished = false;
    replay.start(
      const [
        PracticedNote(57, -1, 0, 40, null, 0),
        PracticedNote(60, -1, 0, 10, null, 0),
        PracticedNote(60, -1, 10, 20, null, 0),
        PracticedNote(64, -1, 25, 35, null, 0),
      ],
      sampleRate: 1000,
      play: (sounding, attacks) => changes.add((
        sounding.map((note) => note.midi).toSet(),
        attacks.map((note) => note.midi).toSet(),
      )),
      silence: () => changes.add((<int>{}, <int>{})),
      onDone: () => finished = true,
    );
    await tester.pump(const Duration(milliseconds: 40));

    expect(changes.map((change) => change.$1).toList(), [
      {57, 60},
      {57, 60},
      {57},
      {57, 64},
      {57},
      <int>{},
    ]);
    expect(changes.map((change) => change.$2).toList(), [
      {57, 60},
      {60},
      <int>{},
      {64},
      <int>{},
      <int>{},
    ]);
    expect(finished, isTrue);
    expect(replay.positionSamples, isNull);
  });

  testWidgets('looping returns to the selected onset and keeps rests',
      (tester) async {
    final replay = PracticeReplay();
    addTearDown(replay.stop);
    final pitches = <int?>[];
    var finished = false;
    replay.start(
      const [
        PracticedNote(48, 0, 0, 10, null, 0),
        PracticedNote(50, 0, 10, 20, null, 0),
        PracticedNote(52, 0, 30, 40, null, 0),
      ],
      sampleRate: 1000,
      startSample: 10,
      endSample: 45,
      loop: true,
      play: (sounding, _) => pitches.add(sounding.single.midi),
      silence: () => pitches.add(null),
      onDone: () => finished = true,
    );
    await tester.pump(const Duration(milliseconds: 34));
    expect(pitches, [50, null, 52, null]);
    await tester.pump(const Duration(milliseconds: 1));
    expect(pitches, [50, null, 52, null, 50]);
    await tester.pump(const Duration(milliseconds: 35));
    expect(pitches, [50, null, 52, null, 50, null, 52, null, 50]);
    expect(finished, isFalse);

    replay.stop();
    await tester.pump(const Duration(milliseconds: 60));
    expect(pitches, hasLength(9));
    expect(replay.positionSamples, isNull);
  });
}
