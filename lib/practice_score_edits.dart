// SPDX-License-Identifier: MPL-2.0

import 'intonation_history.dart';

/// Reversible edits for one written score. The capture archive is the source
/// of the original note identities and remains available to practice review.
class PracticeScoreEdits {
  final _replacements = <PracticedNote, PracticedNote>{};
  final _excluded = <PracticedNote>{};
  final _undo = <void Function()>[];
  final _measurementSources = <PracticedNote, PracticedNote>{};
  List<PracticedNote>? _measuredScore;

  Set<PracticedNote> get excluded => _excluded;
  bool get canUndo => _undo.isNotEmpty;
  bool get hasChanges => _replacements.isNotEmpty || _excluded.isNotEmpty;

  // Edits apply to a finished take. Recompute once per edit against its
  // captured contour, using the visible score to determine overlaps.
  List<PracticedNote> apply(
      List<PracticedNote> original, IntonationHistory history) {
    if (!hasChanges) return original;
    if (_measuredScore case final measured?) return measured;
    final edited = [
      for (final note in original) _replacements[note] ?? note,
    ];
    final sources = edited.where((note) => !_excluded.contains(note)).toList();
    final measured = history.measureNoteCenters(sources);
    for (var i = 0; i < measured.length; i++) {
      _measurementSources[measured[i]] = sources[i];
    }

    // Keep excluded slots so that score engraving retains the take's origin.
    var index = 0;
    return _measuredScore = [
      for (final note in edited)
        _excluded.contains(note) ? note : measured[index++],
    ];
  }

  void remove(PracticedNote note) {
    final source = _measurementSources[note] ?? note;
    if (_excluded.add(source)) {
      _undo.add(() => _excluded.remove(source));
      _invalidateMeasurements();
    }
  }

  void correct(PracticedNote note, PracticedNote corrected) {
    final source = _measurementSources[note] ?? note;
    final original = _replacements.entries
            .where((entry) => identical(entry.value, source))
            .firstOrNull
            ?.key ??
        source;
    final previous = _replacements[original];
    if (corrected.midi == original.midi &&
        corrected.start == original.start &&
        corrected.end == original.end) {
      _replacements.remove(original);
    } else {
      _replacements[original] = corrected;
    }
    _undo.add(() {
      if (previous == null) {
        _replacements.remove(original);
      } else {
        _replacements[original] = previous;
      }
    });
    _invalidateMeasurements();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _undo.removeLast()();
    _invalidateMeasurements();
  }

  void clear() {
    _replacements.clear();
    _excluded.clear();
    _undo.clear();
    _invalidateMeasurements();
  }

  void _invalidateMeasurements() {
    _measuredScore = null;
    _measurementSources.clear();
  }
}
