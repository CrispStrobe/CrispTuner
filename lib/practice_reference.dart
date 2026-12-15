// SPDX-License-Identifier: MPL-2.0

import 'package:crisp_notation/crisp_notation.dart';
import 'tunings.dart';

typedef PracticeNoteRange = ({int startIndex, int? endIndex});
typedef PracticePassage = ({int staff, int transpose, PracticeNoteRange range});

Map<String, int> practicePassageToJson(PracticePassage passage) => {
      'staffIndex': passage.staff,
      'transpositionSemitones': passage.transpose,
      'startAttackIndex': passage.range.startIndex,
      if (passage.range.endIndex case final end?) 'endAttackIndex': end,
    };

PracticePassage? practicePassageFromJson(Object? value) {
  if (value is! Map<String, dynamic>) return null;
  final staff = value['staffIndex'];
  final transpose = value['transpositionSemitones'];
  final start = value['startAttackIndex'];
  final end = value['endAttackIndex'];
  if (staff is! int ||
      staff < 0 ||
      transpose is! int ||
      start is! int ||
      start < 0 ||
      (end != null && (end is! int || end < start))) {
    return null;
  }
  return (
    staff: staff,
    transpose: transpose,
    range: (startIndex: start, endIndex: end as int?)
  );
}

class PracticeReference {
  const PracticeReference(this.title, this.staves,
      {this.exercise,
      this.scaleTonic,
      this.fingeringInstrument = Instrument.cello});

  final String title;
  final List<Score> staves;
  final ({String id, String instructions})? exercise;
  final int? scaleTonic;
  final Instrument fingeringInstrument;
}
