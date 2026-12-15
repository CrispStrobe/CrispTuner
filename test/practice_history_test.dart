// SPDX-License-Identifier: MPL-2.0
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/intonation_history.dart';
import 'package:flutter_tuner/practice_history.dart';
import 'package:flutter_tuner/practice_reference.dart';
import 'package:shared_preferences/shared_preferences.dart';

SavedPracticeTake _take(int number,
        {String? group = 'exercise',
        int tolerance = 5,
        PracticePassage? passage}) =>
    SavedPracticeTake.summarize(
      id: '$number',
      startedAt: DateTime.utc(2026, 12, 13).add(Duration(minutes: number)),
      title: 'Cello exercise',
      comparisonGroup: group,
      durationMs: 1350,
      tolerance: tolerance,
      passage: passage,
      notes: const [
        PracticedNote(50, -1, 0, 100, -5, 1),
        PracticedNote(50, -1, 100, 200, 15, 1),
        PracticedNote(50, -1, 200, 300, null, 0),
        PracticedNote(52, -1, 300, 400, 0, 1),
        PracticedNote(52, 128, 400, 500, null, 0),
      ],
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('summarizes measured notes, omits percussion and exports derived data',
      () {
    final take = _take(1);
    expect(take.noteCount, 4);
    expect(take.measuredCount, 3);
    expect(take.inTuneCount, 2);
    expect(take.meanAbsoluteCents, closeTo(20 / 3, 0.0001));
    expect(take.pitches.first, (
      midi: 50,
      notes: 3,
      measured: 2,
      inTune: 1,
      meanAbsoluteCents: 10.0,
    ));
    final exported =
        jsonDecode(utf8.decode(PracticeHistoryStore.export([take])));
    expect(exported['schemaVersion'], 1);
    final entry = (exported['takes'] as List).single as Map<String, dynamic>;
    expect(entry['pitches'], hasLength(2));
    expect(entry.keys,
        isNot(contains(anyOf('audio', 'pitchObservations', 'events'))));
  });

  test('keeps bounded, deduplicated summaries across store instances',
      () async {
    final store = PracticeHistoryStore();
    await Future.wait([
      for (var index = 0; index <= PracticeHistoryStore.limit; index++)
        store.save(_take(index)),
      store.save(_take(15)),
    ]);
    final reopened = PracticeHistoryStore();
    final entries = await reopened.list();
    expect(entries, hasLength(PracticeHistoryStore.limit));
    expect(entries.first.id, '50');
    expect(entries.last.id, '1');
    expect(entries.where((take) => take.id == '15'), hasLength(1));
    await reopened.delete('50');
    expect((await store.list()).first.id, '49');
  });

  test('skips takes with different comparison settings', () {
    final entries = [
      _take(5),
      _take(4, group: null),
      _take(3, group: 'other'),
      _take(2, tolerance: 10),
      _take(1),
    ];
    expect(previousComparableTake(entries, 0)?.id, '1');
    expect(previousComparableTake(entries, 1), isNull);
  });

  test('reloads a saved passage alongside an older history entry', () async {
    final store = PracticeHistoryStore();
    const passage =
        (staff: 1, transpose: -2, range: (startIndex: 2, endIndex: 3));
    await store.save(_take(1));
    await store
        .save(_take(2, group: '["cello/openStrings",-2]', passage: passage));
    final entries = await PracticeHistoryStore().list();
    expect(entries.first.passage, passage);
    expect(entries.first.passageExerciseId, 'cello/openStrings');
    expect(entries.last.passage, isNull);
    expect(entries.last.passageExerciseId, isNull);
    expect(entries.first.toJson()['referencePassage'], {
      'staffIndex': 1,
      'transpositionSemitones': -2,
      'startAttackIndex': 2,
      'endAttackIndex': 3,
    });
    expect(entries.last.toJson().containsKey('referencePassage'), isFalse);
  });
}
