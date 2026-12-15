// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;
import 'dart:typed_data';

import 'intonation_history.dart';

enum ComparisonKind { matched, substituted, missed, added, unassessed }

typedef ReferenceNote = ({int midi, double start, double end});
typedef ComparisonRow = ({
  ComparisonKind kind,
  ReferenceNote? expected,
  PracticedNote? played,
  double? onsetErrorSeconds,
  double? durationErrorSeconds,
});
const practiceReferenceNoteLimit = 2048;

typedef _Pair = ({int? expected, int? played});
typedef _Anchor = ({double reference, double take});

/// Bounded monotonic edit alignment. The first pass establishes timing from
/// same-pitch pairs. The second uses that timing to disambiguate repeats.
/// Intonation samples never influence matching or modify the recognized notes.
List<ComparisonRow>? alignPracticeNotes(
  List<ReferenceNote> expected,
  List<PracticedNote> played, {
  required int sampleRate,
  List<SampleInterval>? modelCoverage,
}) {
  if (expected.isEmpty ||
      expected.length > practiceReferenceNoteLimit ||
      played.length > practiceReferenceNoteLimit ||
      (expected.length + 1) * (played.length + 1) > 2000000) {
    return null;
  }
  double takeSeconds(int index) => played[index].start / sampleRate;
  final first = _align(expected, played, (i, j) {
    final relativeI = i / math.max(1, expected.length - 1);
    final relativeJ = j / math.max(1, played.length - 1);
    return (relativeI - relativeJ).abs() * 0.25;
  });
  List<_Anchor> anchorsFor(List<_Pair> path) {
    final anchors = <_Anchor>[];
    for (final pair in path) {
      final i = pair.expected;
      final j = pair.played;
      if (i == null || j == null || expected[i].midi != played[j].midi) {
        continue;
      }
      final take = takeSeconds(j);
      if (anchors.isEmpty || anchors.last.take < take) {
        anchors.add((reference: expected[i].start, take: take));
      }
    }
    return anchors;
  }

  final anchors = anchorsFor(first);
  var path = first;
  if (anchors.length >= 2) {
    // Keep at most one anchor per four matched attacks. A broader local
    // clock accommodates drift without forcing each candidate onto its onset.
    final spaced = [
      for (var i = 0; i < anchors.length - 1; i += 4) anchors[i],
      anchors.last,
    ];
    final warped = _project(expected.map((note) => note.start), spaced);
    final warpedEnds = _project(expected.map((note) => note.end), spaced);
    path = _align(expected, played, (i, j) {
      final onset = takeSeconds(j);
      final error = (warped[i] - onset).abs();
      // A distant wrong pitch outside the projected note can be an
      // independent extra attack. Let two edits beat a substitution there.
      final separated =
          onset >= warpedEnds[i] || played[j].end / sampleRate <= warped[i];
      final cap = separated && expected[i].midi != played[j].midi ? 1.0 : 0.65;
      return math.min(error * 0.85, cap);
    });
  }

  final finalAnchors = anchorsFor(path);
  final projected = finalAnchors.length >= 2
      ? _project(expected.map((note) => note.start), finalAnchors)
      : null;
  var right = 0;
  final rows = <ComparisonRow>[];
  for (final pair in path) {
    final i = pair.expected;
    final j = pair.played;
    ComparisonKind kind;
    double? onsetError;
    double? durationError;
    if (i == null) {
      kind = ComparisonKind.added;
    } else if (j == null) {
      final covered = modelCoverage == null ||
          (projected != null &&
              _covered(projected[i], sampleRate, modelCoverage));
      kind = covered ? ComparisonKind.missed : ComparisonKind.unassessed;
    } else if (expected[i].midi != played[j].midi) {
      kind = ComparisonKind.substituted;
    } else {
      kind = ComparisonKind.matched;
      final nominal = expected[i].start;
      while (right < finalAnchors.length &&
          finalAnchors[right].reference <= nominal) {
        right++;
      }
      // Estimate the local pulse from surrounding attacks. Fitting this
      // note to itself would always give zero error.
      if (right >= 2 &&
          right < finalAnchors.length &&
          finalAnchors[right - 1].reference == nominal) {
        final leftAnchor = finalAnchors[right - 2];
        final rightAnchor = finalAnchors[right];
        final targetStart = _interpolate(nominal, leftAnchor, rightAnchor);
        final targetEnd =
            _interpolate(expected[i].end, leftAnchor, rightAnchor);
        final playedNote = played[j];
        onsetError = takeSeconds(j) - targetStart;
        final firstSample =
            math.min(playedNote.start, (targetStart * sampleRate).round());
        final lastSample =
            math.max(playedNote.end, (targetEnd * sampleRate).round());
        if (modelCoverage == null ||
            modelCoverage.any((span) =>
                span.start <= firstSample && lastSample <= span.end)) {
          durationError = (playedNote.end - playedNote.start) / sampleRate -
              (targetEnd - targetStart);
        }
      }
    }
    rows.add((
      kind: kind,
      expected: i == null ? null : expected[i],
      played: j == null ? null : played[j],
      onsetErrorSeconds: onsetError,
      durationErrorSeconds: durationError,
    ));
  }
  return rows;
}

bool _covered(double seconds, int sampleRate, List<SampleInterval> coverage) {
  final sample = (seconds * sampleRate).round();
  return coverage.any((span) => span.start <= sample && sample < span.end);
}

double _interpolate(double x, _Anchor a, _Anchor b) =>
    a.take +
    (x - a.reference) * (b.take - a.take) / (b.reference - a.reference);

List<double> _project(Iterable<double> referenceTimes, List<_Anchor> anchors) {
  var right = 1;
  final times = <double>[];
  for (final reference in referenceTimes) {
    while (right + 1 < anchors.length && anchors[right].reference < reference) {
      right++;
    }
    times.add(_interpolate(reference, anchors[right - 1], anchors[right]));
  }
  return times;
}

List<_Pair> _align(List<ReferenceNote> expected, List<PracticedNote> played,
    double Function(int, int) positionCost) {
  final width = played.length + 1;
  final directions = Uint8List((expected.length + 1) * width);
  var previous = Float64List(width);
  var current = Float64List(width);
  for (var j = 0; j < width; j++) {
    previous[j] = j.toDouble();
    directions[j] = 2;
  }
  for (var i = 1; i <= expected.length; i++) {
    final row = i * width;
    current[0] = i.toDouble();
    directions[row] = 1;
    for (var j = 1; j < width; j++) {
      final same = expected[i - 1].midi == played[j - 1].midi;
      final diagonal =
          previous[j - 1] + (same ? 0 : 1.25) + positionCost(i - 1, j - 1);
      final missed = previous[j] + 1;
      final added = current[j - 1] + 1;
      if (diagonal <= missed && diagonal <= added) {
        current[j] = diagonal;
      } else if (missed <= added) {
        current[j] = missed;
        directions[row + j] = 1;
      } else {
        current[j] = added;
        directions[row + j] = 2;
      }
    }
    final swap = previous;
    previous = current;
    current = swap;
  }

  final path = <_Pair>[];
  var i = expected.length;
  var j = played.length;
  while (i > 0 || j > 0) {
    switch (directions[i * width + j]) {
      case 0:
        path.add((expected: --i, played: --j));
      case 1:
        path.add((expected: --i, played: null));
      case 2:
        path.add((expected: null, played: --j));
    }
  }
  return path.reversed.toList();
}
