// SPDX-License-Identifier: MPL-2.0
import 'note_intonation.dart';
import 'practice_alignment.dart';

class LivePracticeGuide {
  LivePracticeGuide(this.notes, {this.cues = const []});

  static const _confirmationFrames = NoteIntonation.minObservations;
  static const _recentFrameLimit = 9;

  final List<ReferenceNote> notes;
  final List<ReferenceCue> cues;
  final _recentCents = <double>[];
  final _centsByIndex = <int, double>{};
  int index = 0;
  double? hz;
  int? heardMidi;
  int _sameFrames = 0;
  int _silentFrames = 0;
  int _repeatFramesLeft = 0;
  bool _hadQuietGap = false;
  bool _confirmed = false;
  bool _audible = false;
  bool _holdingTarget = false;

  int get target => notes[index].midi;
  ReferenceCue? get cue => cues.isEmpty ? null : cues[index];
  bool get waitingForPitch => _audible && hz == null;
  bool get holdingTarget => _holdingTarget;

  Map<String, double> get otherMeasureReadings {
    final score = cue?.score;
    if (score == null || _centsByIndex.isEmpty) return const {};
    var first = index;
    while (first > 0 && identical(cues[first - 1].score, score)) {
      first--;
    }
    final readings = <String, double>{};
    for (var i = first;
        i < cues.length && identical(cues[i].score, score);
        i++) {
      if (_centsByIndex[i] case final cents? when i != index) {
        readings[cues[i].noteId] = cents;
      }
    }
    return readings;
  }

  void move(int delta) {
    index = (index + delta).clamp(0, notes.length - 1);
    _resetAttack();
    _recentCents.clear();
  }

  void setHoldingTarget(bool hold) {
    if (_holdingTarget == hold) return;
    final confirmedTarget = _confirmed && heardMidi == target;
    _holdingTarget = hold;
    _resetAttack();
    _confirmed = !hold && confirmedTarget;
    _recentCents.clear();
  }

  void selectCue(ReferenceCue displayed, String noteId) {
    // Audio can advance to another measure before the displayed staff is
    // rebuilt. Note IDs are local to the displayed measure occurrence.
    if (!identical(cue?.score, displayed.score)) return;
    final selected = cues.indexWhere((candidate) =>
        identical(candidate.score, displayed.score) &&
        candidate.noteId == noteId);
    if (selected >= 0 && selected != index) move(selected - index);
  }

  void clearSignal() {
    hz = null;
    heardMidi = null;
    _audible = false;
    _resetAttack();
    _recentCents.clear();
  }

  void _resetAttack() {
    _sameFrames = _silentFrames = 0;
    _repeatFramesLeft = 0;
    _hadQuietGap = false;
    _confirmed = false;
  }

  /// Follow adjacent attacks while keeping a manual way to recover after
  /// skips. A quiet gap or a confirmed same-pitch split can start a repeat.
  void observe(double? hz, int? midi,
      {required bool audible, int? repeatedMidi, double? cents}) {
    _audible = audible;
    this.hz = audible ? hz : null;
    if (audible && _holdingTarget && repeatedMidi == target) {
      // Start a fresh reading when the player bows the held note again.
      _sameFrames = 0;
      _confirmed = false;
      _recentCents.clear();
    } else if (audible && _confirmed && repeatedMidi == target) {
      // The note segmenter can confirm an attack before the stricter tuner
      // confidence gate supplies its next usable pitch at a later hop.
      _repeatFramesLeft = 5;
    } else if (_repeatFramesLeft > 0) {
      _repeatFramesLeft--;
    }
    if (!audible || midi == null) {
      if (!audible) _repeatFramesLeft = 0;
      _silentFrames = audible ? 0 : _silentFrames + 1;
      if (_silentFrames >= 3) _hadQuietGap = true;
      _sameFrames = 0;
      heardMidi = null;
      _recentCents.clear();
      return;
    }
    if (heardMidi != midi) {
      _sameFrames = 0;
      _recentCents.clear();
    }
    heardMidi = midi;
    _sameFrames++;
    final next = index + 1 < notes.length ? notes[index + 1].midi : null;
    if (!_holdingTarget &&
        _confirmed &&
        midi == next &&
        ((next != target && _sameFrames >= _confirmationFrames) ||
            (next == target && (_hadQuietGap || _repeatFramesLeft > 0)))) {
      final distinctPitch = next != target;
      index++;
      _resetAttack();
      // The frames that moved a distinct pitch into focus also confirm it.
      // For a repeated pitch, count only the first reading of the new attack.
      _sameFrames = distinctPitch ? _confirmationFrames : 1;
      if (!distinctPitch) _recentCents.clear();
    }
    if (hz == null || cents == null || !cents.isFinite) {
      _recentCents.clear();
    } else {
      if (_recentCents.length == _recentFrameLimit) _recentCents.removeAt(0);
      _recentCents.add(cents);
    }
    if (midi == target && _sameFrames >= _confirmationFrames) {
      _confirmed = true;
      final center = NoteIntonation.centerOfCents(_recentCents);
      if (center != null) _centsByIndex[index] = center;
    }
    _silentFrames = 0;
    _hadQuietGap = false;
    _repeatFramesLeft = 0;
  }
}
