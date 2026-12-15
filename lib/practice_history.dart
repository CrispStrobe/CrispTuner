// SPDX-License-Identifier: MPL-2.0
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'intonation_history.dart';
import 'practice_reference.dart';

typedef PracticePitchSummary = ({
  int midi,
  int notes,
  int measured,
  int inTune,
  double? meanAbsoluteCents,
});

class SavedPracticeTake {
  const SavedPracticeTake({
    required this.id,
    required this.startedAt,
    required this.title,
    required this.comparisonGroup,
    required this.durationMs,
    required this.tolerance,
    required this.pitches,
    this.passage,
    this.exerciseId,
  });

  factory SavedPracticeTake.summarize({
    required String id,
    required DateTime startedAt,
    required String? title,
    required String? comparisonGroup,
    required int durationMs,
    required int tolerance,
    required Iterable<PracticedNote> notes,
    PracticePassage? passage,
    String? exerciseId,
  }) {
    final grouped = <int, List<double?>>{};
    for (final note in notes) {
      if (!note.isPercussion) {
        (grouped[note.midi] ??= []).add(note.cents);
      }
    }
    return SavedPracticeTake(
      id: id,
      startedAt: startedAt,
      title: title,
      comparisonGroup: comparisonGroup,
      durationMs: durationMs,
      tolerance: tolerance,
      passage: passage,
      exerciseId: exerciseId,
      pitches: [
        for (final midi in grouped.keys.toList()..sort())
          _summarizePitch(midi, grouped[midi]!, tolerance),
      ],
    );
  }

  static PracticePitchSummary _summarizePitch(
      int midi, List<double?> notes, int tolerance) {
    final measured = notes.whereType<double>().where((c) => c.isFinite);
    var sum = 0.0;
    var count = 0;
    var inTune = 0;
    for (final cents in measured) {
      final absolute = cents.abs();
      count++;
      sum += absolute;
      if (absolute <= tolerance) inTune++;
    }
    return (
      midi: midi,
      notes: notes.length,
      measured: count,
      inTune: inTune,
      meanAbsoluteCents: count == 0 ? null : sum / count,
    );
  }

  factory SavedPracticeTake.fromJson(Map<String, dynamic> json) =>
      SavedPracticeTake(
        id: json['id'] as String,
        startedAt: DateTime.parse(json['startedAt'] as String),
        title: json['title'] as String?,
        comparisonGroup: json['comparisonGroup'] as String?,
        durationMs: json['durationMs'] as int,
        tolerance: json['toleranceCents'] as int,
        passage: practicePassageFromJson(json['referencePassage']),
        exerciseId: json['exerciseId'] as String?,
        pitches: [
          for (final pitch in json['pitches'] as List)
            (
              midi: pitch['midi'] as int,
              notes: pitch['notes'] as int,
              measured: pitch['measured'] as int,
              inTune: pitch['inTune'] as int,
              meanAbsoluteCents:
                  (pitch['meanAbsoluteCents'] as num?)?.toDouble(),
            ),
        ],
      );

  final String id;
  final DateTime startedAt;
  final String? title;
  final String? comparisonGroup;
  final int durationMs;
  final int tolerance;
  final PracticePassage? passage;
  final String? exerciseId;
  final List<PracticePitchSummary> pitches;

  String? get passageExerciseId {
    if (passage == null) return null;
    if (exerciseId != null) return exerciseId;
    // Older passage summaries stored the exercise ID in the comparison group.
    final group = comparisonGroup;
    if (group == null) return null;
    try {
      final decoded = jsonDecode(group);
      return decoded is List && decoded.firstOrNull is String
          ? decoded.first as String
          : null;
    } on FormatException {
      return null;
    }
  }

  int get noteCount => pitches.fold(0, (total, pitch) => total + pitch.notes);
  int get measuredCount =>
      pitches.fold(0, (total, pitch) => total + pitch.measured);
  int get inTuneCount =>
      pitches.fold(0, (total, pitch) => total + pitch.inTune);

  double? get meanAbsoluteCents {
    final count = measuredCount;
    if (count == 0) return null;
    final sum = pitches.fold<double>(
        0, (total, p) => total + (p.meanAbsoluteCents ?? 0) * p.measured);
    return sum / count;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'title': title,
        'comparisonGroup': comparisonGroup,
        'durationMs': durationMs,
        'toleranceCents': tolerance,
        if (passage case final selection?)
          'referencePassage': practicePassageToJson(selection),
        if (exerciseId case final id?) 'exerciseId': id,
        'pitches': [
          for (final pitch in pitches)
            {
              'midi': pitch.midi,
              'notes': pitch.notes,
              'measured': pitch.measured,
              'inTune': pitch.inTune,
              'meanAbsoluteCents': pitch.meanAbsoluteCents,
            },
        ],
      };
}

/// The user saves measurement summaries explicitly. All writes go through the
/// same queue so an export or delete cannot observe a partly applied write.
class PracticeHistoryStore {
  static const preferenceKey = 'practice_history';
  static const limit = 50;
  static Future<void>? _pending;

  Future<List<SavedPracticeTake>> list() => _run(_read);

  Future<void> save(SavedPracticeTake take) => _run((prefs) async {
        final history = await _read(prefs);
        if (history.any((entry) => entry.id == take.id)) return;
        history.add(take);
        history.sort((a, b) => b.startedAt.compareTo(a.startedAt));
        await _write(prefs, history.take(limit));
      });

  Future<void> delete(String id) => _run((prefs) async {
        final history = await _read(prefs);
        history.removeWhere((entry) => entry.id == id);
        await _write(prefs, history);
      });

  Future<List<SavedPracticeTake>> _read(SharedPreferences prefs) async {
    await prefs.reload();
    final raw = prefs.getString(preferenceKey);
    if (raw == null) return [];
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['schemaVersion'] != 1) {
      throw const FormatException('Unknown practice history version');
    }
    return [
      for (final take in data['takes'] as List)
        SavedPracticeTake.fromJson(take as Map<String, dynamic>),
    ];
  }

  Future<void> _write(
      SharedPreferences prefs, Iterable<SavedPracticeTake> history) async {
    final success = history.isEmpty
        ? await prefs.remove(preferenceKey)
        : await prefs.setString(preferenceKey, _json(history));
    if (!success) throw StateError('Could not write practice history');
  }

  Future<T> _run<T>(Future<T> Function(SharedPreferences) operation) {
    final next = (_pending ?? Future<void>.value()).then((_) async {
      return operation(await SharedPreferences.getInstance());
    });
    late final Future<void> tail;
    void clearTail() {
      if (identical(_pending, tail)) _pending = null;
    }

    tail = next.then<void>((_) => clearTail(),
        onError: (Object _, StackTrace __) => clearTail());
    _pending = tail;
    return next;
  }

  static String _json(Iterable<SavedPracticeTake> entries) =>
      jsonEncode({'schemaVersion': 1, 'takes': entries.toList()});

  static Uint8List export(Iterable<SavedPracticeTake> entries) =>
      utf8.encode(_json(entries));
}

SavedPracticeTake? previousComparableTake(
    List<SavedPracticeTake> newestFirst, int index) {
  final current = newestFirst[index];
  if (current.comparisonGroup == null) return null;
  for (var i = index + 1; i < newestFirst.length; i++) {
    final candidate = newestFirst[i];
    if (candidate.comparisonGroup == current.comparisonGroup &&
        candidate.tolerance == current.tolerance &&
        candidate.startedAt.isBefore(current.startedAt)) {
      return candidate;
    }
  }
  return null;
}
