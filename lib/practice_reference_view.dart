// SPDX-License-Identifier: MPL-2.0

import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'cello_fingering.dart';
import 'intonation_history.dart' show PracticedNote;
import 'l10n/app_localizations.dart';
import 'practice_alignment.dart';
import 'practice_reference.dart';
import 'theme.dart';
import 'tunings.dart';
import 'tuner_core.dart' show noteNameForMidi;

typedef _ReferenceMelody = ({
  Score score,
  ReferencePlayback playback,
  List<ReferenceCue> cues,
  Map<String, int> sourceAttacks,
});

enum _ComparisonFilter { all, pitch, timing }

class PracticeReferenceView extends StatefulWidget {
  const PracticeReferenceView({
    super.key,
    required this.reference,
    required this.palette,
    required this.initialStaffIndex,
    required this.onStaffChanged,
    required this.compare,
    this.onStart,
    this.onPreview,
    this.onStopPreview,
    required this.initialTranspose,
    this.initialRange,
    required this.onTransposeChanged,
    required this.canTranspose,
    required this.toleranceCents,
    this.comparisonTranspose,
    this.comparisonSource,
    this.comparisonPassage,
    this.onPlayFrom,
    this.originalAudioSamples = 0,
    required this.onRemove,
  });

  final PracticeReference reference;
  final TunerPalette palette;
  final int initialStaffIndex;
  final ValueChanged<int> onStaffChanged;
  final Future<List<ComparisonRow>?> Function(
      Score, bool expandRepeats, PracticeNoteRange? range)? compare;
  final ValueChanged<PracticeNoteRange?>? onStart;
  final Future<void> Function(ReferencePlayback, ValueChanged<int?>,
      {required double speed,
      required bool loop,
      required bool useTakeTuning,
      PracticeNoteRange? range})? onPreview;
  final VoidCallback? onStopPreview;
  final int initialTranspose;
  final PracticeNoteRange? initialRange;
  final ValueChanged<int> onTransposeChanged;
  final bool canTranspose;
  final int toleranceCents;
  final int? comparisonTranspose;
  final String? comparisonSource;
  final PracticePassage? comparisonPassage;
  final void Function(PracticedNote, {required bool original})? onPlayFrom;
  final int originalAudioSamples;
  final VoidCallback onRemove;

  @override
  State<PracticeReferenceView> createState() => _PracticeReferenceViewState();
}

class _PracticeReferenceViewState extends State<PracticeReferenceView> {
  late int _staffIndex = widget.initialStaffIndex;
  bool _showComparison = false;
  bool _expandRepeats = true;
  _ComparisonFilter _comparisonFilter = _ComparisonFilter.all;
  static const _timingToleranceMs = 50;
  late int _transpose = widget.initialTranspose;
  bool _fingerings = true;
  int _previewSpeed = 100;
  bool _loopPreview = false;
  String? _previewStartId;
  String? _previewEndId;
  bool _choosingEnd = false;
  _ReferenceMelody? _playingMelody;
  final _previewAttack = ValueNotifier((index: 0, sounding: false));
  (int, int)? _previewSelection;
  _ReferenceMelody? _previewMelody;
  final _comparisons = <(int, bool, int), Future<List<ComparisonRow>?>>{};
  final _comparisonCues =
      <(int, bool, int), Map<ReferenceNote, ({int index, ReferenceCue cue})>>{};
  final _selectedComparisonRows =
      <((int, bool, int), _ComparisonFilter), int>{};

  @override
  void dispose() {
    _previewAttack.dispose();
    super.dispose();
  }

  void _shift(int value) {
    widget.onStopPreview?.call();
    setState(() => _transpose = value);
    widget.onTransposeChanged(value);
  }

  _ReferenceMelody? _melodyForPreview(Score score) {
    final selection = (_staffIndex, _transpose);
    if (_previewSelection != selection) {
      final cues = <ReferenceCue>[];
      final sourceAttacks = <String, int>{};
      final selectable = _withSelectableNotes(score);
      final playback = referencePlayback(selectable,
          cues: cues, sourceAttacks: sourceAttacks);
      if (widget.initialRange case final range?
          when _previewSelection == null) {
        String? idAt(int? index) => sourceAttacks.entries
            .where((entry) => entry.value == index)
            .firstOrNull
            ?.key;
        final start = idAt(range.startIndex);
        final end = idAt(range.endIndex);
        if (start != null && (range.endIndex == null || end != null)) {
          _previewStartId = start;
          _previewEndId = end;
        }
      }
      _previewMelody = playback == null
          ? null
          : (
              score: selectable,
              playback: playback,
              cues: cues,
              sourceAttacks: sourceAttacks
            );
      _previewSelection = selection;
    }
    return _previewMelody;
  }

  Score _withSelectableNotes(Score score) {
    final elements =
        score.measures.expand((bar) => bar.voices).expand((v) => v);
    final reserved = {
      for (final element in elements)
        if (element.id case final id?) id
    };
    final seen = {
      for (final element in elements)
        if (element is! NoteElement && element.id != null) element.id!,
    };
    var next = 0;
    String newId() {
      while (true) {
        final id = 'reference-note-${next++}';
        if (reserved.add(id)) return id;
      }
    }

    List<MusicElement> mark(List<MusicElement> voice) => [
          for (final element in voice)
            if (element is NoteElement &&
                (element.id == null || !seen.add(element.id!)))
              element.copyWith(id: newId())
            else
              element,
        ];
    return score.copyWith(measures: [
      for (final bar in score.measures)
        bar.copyWith(
          elements: mark(bar.elements),
          voice2: mark(bar.voice2),
          voice3: mark(bar.voice3),
          voice4: mark(bar.voice4),
        ),
    ]);
  }

  Future<void> _togglePreview(
    _ReferenceMelody melody,
    PracticeNoteRange? range, {
    bool fromComparison = false,
  }) async {
    if (_playingMelody != null) {
      widget.onStopPreview?.call();
      return;
    }
    _previewAttack.value = (index: range?.startIndex ?? 0, sounding: false);
    setState(() {
      _choosingEnd = false;
      _playingMelody = melody;
    });
    try {
      await widget.onPreview!(melody.playback, (index) {
        if (mounted) {
          _previewAttack.value = (
            index: index ?? _previewAttack.value.index,
            sounding: index != null
          );
        }
      },
          speed: _previewSpeed / 100,
          loop: !fromComparison && _loopPreview,
          range: range,
          useTakeTuning: fromComparison);
    } finally {
      if (mounted) {
        setState(() => _playingMelody = null);
      }
    }
  }

  void _selectPassageNote(_ReferenceMelody melody, String id) {
    final index = melody.sourceAttacks[id];
    if (index == null) return;
    if (_choosingEnd) {
      final start = melody.sourceAttacks[_previewStartId];
      if (start == null || index < start) return;
      setState(() {
        _previewEndId = id;
        _choosingEnd = false;
      });
    } else {
      final end = melody.sourceAttacks[_previewEndId];
      setState(() {
        _previewStartId = id;
        if (end != null && index > end) _previewEndId = null;
      });
    }
  }

  Widget _previewSpeedControl(AppLocalizations l10n, bool previewing) {
    final percent = NumberFormat.percentPattern(l10n.localeName);
    return Tooltip(
      message: l10n.practicePreviewSpeed,
      child: DropdownButton<int>(
        value: _previewSpeed,
        onChanged: previewing
            ? null
            : (speed) {
                if (speed != null) setState(() => _previewSpeed = speed);
              },
        items: [
          for (final speed in [50, 75, 100])
            DropdownMenuItem(
              value: speed,
              child: Text(percent.format(speed / 100)),
            ),
        ],
      ),
    );
  }

  Score _withFingerings(
      Score score, Instrument instrument, AppLocalizations l10n) {
    if (!_fingerings) return score;
    return withBowedFingerings(
      score,
      instrument,
      (f) => '${bowedStringName(f)}:${f.finger}',
      l10n.practiceCelloOutOfRange,
    );
  }

  Widget _previewMeasure(
      _ReferenceMelody melody, Instrument instrument, AppLocalizations l10n) {
    final palette = widget.palette;
    return ValueListenableBuilder(
      valueListenable: _previewAttack,
      builder: (context, attack, _) {
        final cue = melody.cues[attack.index];
        final notes = melody.playback.notes;
        final note = notes[attack.index];
        final score = _withFingerings(cue.score, instrument, l10n);
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(attack.sounding
                  ? l10n.practicePreviewAttack(noteNameForMidi(note.midi),
                      attack.index + 1, notes.length)
                  : l10n.practicePreviewRest),
              MultiSystemView(
                score: bowedWrittenScore(score, instrument),
                staffSpace: 11,
                theme: CrispNotationTheme(
                  staffColor: palette.textPrimary,
                  noteColor: palette.textPrimary,
                ),
                elementColors: {if (attack.sounding) cue.noteId: palette.tone},
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final staves = widget.reference.staves;
    final source = staves[_staffIndex];
    final score = transposePracticeScore(source, _transpose);
    final instrument = widget.reference.fingeringInstrument;
    final pitches =
        staves.expand((staff) => scoreMidiPitches(staff.atConcertPitch()));
    bool canShift(int value) =>
        widget.canTranspose &&
        pitches.every((pitch) => pitch + value >= 0 && pitch + value <= 127);
    final scaleRoot = widget.reference.scaleTonic;
    final octaveStart = scaleRoot == null
        ? null
        : ((scaleRoot + _transpose) ~/ 12) * 12 - scaleRoot;
    final canCompare = widget.compare != null &&
        (widget.comparisonTranspose == null ||
            widget.comparisonTranspose == _transpose);
    final passage = widget.comparisonPassage;
    final comparisonRange = passage != null &&
            passage.staff == _staffIndex &&
            passage.transpose == _transpose
        ? passage.range
        : null;
    final melody =
        widget.onPreview == null || (_showComparison && comparisonRange == null)
            ? null
            : _melodyForPreview(score);
    final previewing = _playingMelody != null;
    final startIndex = melody?.sourceAttacks[_previewStartId];
    final endIndex = melody?.sourceAttacks[_previewEndId];
    final range = startIndex == null
        ? null
        : (startIndex: startIndex, endIndex: endIndex);
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.9,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.reference.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.practiceRemoveReference,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: widget.onRemove,
                  ),
                  IconButton(
                    tooltip:
                        MaterialLocalizations.of(context).closeButtonTooltip,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              if (staves.length > 1)
                DropdownButton<int>(
                  isExpanded: true,
                  value: _staffIndex,
                  onChanged: (value) {
                    if (value == null) return;
                    widget.onStopPreview?.call();
                    setState(() {
                      _staffIndex = value;
                      _previewStartId = null;
                      _previewEndId = null;
                      _choosingEnd = false;
                    });
                    widget.onStaffChanged(value);
                  },
                  items: [
                    for (final (index, staff) in staves.indexed)
                      DropdownMenuItem(
                        value: index,
                        child: Text(
                          l10n
                              .practiceReferenceStaff(
                                index + 1,
                                staff.metadata.instrument ?? '',
                              )
                              .trim(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              if (canCompare)
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.transcriptionScore),
                      selected: !_showComparison,
                      onSelected: (_) {
                        if (_showComparison) widget.onStopPreview?.call();
                        setState(() => _showComparison = false);
                      },
                    ),
                    ChoiceChip(
                      label: Text(l10n.practiceComparison),
                      selected: _showComparison,
                      onSelected: (_) {
                        widget.onStopPreview?.call();
                        setState(() => _showComparison = true);
                      },
                    ),
                    if (_showComparison &&
                        comparisonRange == null &&
                        hasPlaybackMarks(staves[_staffIndex]))
                      FilterChip(
                        label: Text(l10n.practiceFollowRepeats),
                        selected: _expandRepeats,
                        onSelected: (value) =>
                            setState(() => _expandRepeats = value),
                      ),
                    if (_showComparison)
                      FilterChip(
                        label: Text(l10n.practiceComparisonPitchIssues),
                        selected: _comparisonFilter == _ComparisonFilter.pitch,
                        onSelected: (value) => setState(() =>
                            _comparisonFilter = value
                                ? _ComparisonFilter.pitch
                                : _ComparisonFilter.all),
                      ),
                    if (_showComparison)
                      FilterChip(
                        label: Text(l10n.practiceComparisonTimingIssues),
                        tooltip: l10n.practiceComparisonTimingThreshold(
                            _timingToleranceMs),
                        selected: _comparisonFilter == _ComparisonFilter.timing,
                        onSelected: (value) => setState(() =>
                            _comparisonFilter = value
                                ? _ComparisonFilter.timing
                                : _ComparisonFilter.all),
                      ),
                  ],
                ),
              if (!_showComparison)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    IconButton(
                      tooltip: l10n.practiceTransposeDown,
                      onPressed: canShift(_transpose - 1)
                          ? () => _shift(_transpose - 1)
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    Text(l10n.practiceTransposeValue(
                        '${_transpose > 0 ? '+' : ''}$_transpose')),
                    IconButton(
                      tooltip: l10n.practiceTransposeUp,
                      onPressed: canShift(_transpose + 1)
                          ? () => _shift(_transpose + 1)
                          : null,
                      icon: const Icon(Icons.add),
                    ),
                    if (scaleRoot != null && octaveStart != null)
                      Tooltip(
                        message: l10n.practiceScaleTonic,
                        child: DropdownButton<int>(
                          value: _transpose,
                          onChanged: widget.canTranspose
                              ? (value) {
                                  if (value != null) _shift(value);
                                }
                              : null,
                          items: [
                            for (var index = 0; index < 12; index++)
                              DropdownMenuItem(
                                value: octaveStart + index,
                                enabled: canShift(octaveStart + index),
                                child: Text(noteNameForMidi(
                                    scaleRoot + octaveStart + index)),
                              ),
                          ],
                        ),
                      ),
                    FilterChip(
                      label: Text(switch (instrument) {
                        Instrument.cello => l10n.practiceCelloFingering,
                        Instrument.doubleBass => l10n.practiceBassFingering,
                        _ => l10n.practiceFirstPositionFingering,
                      }),
                      selected: _fingerings,
                      onSelected: (value) =>
                          setState(() => _fingerings = value),
                    ),
                  ],
                ),
              if (!_showComparison &&
                  (widget.onStart != null || melody != null))
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (widget.onStart != null)
                      TextButton.icon(
                        onPressed: () => widget.onStart!(range),
                        icon: const Icon(Icons.mic),
                        label: Text(startIndex == null || melody == null
                            ? l10n.practiceStartExercise
                            : l10n.practiceStartExerciseFromNote(
                                noteNameForMidi(
                                    melody.playback.notes[startIndex].midi))),
                      ),
                    if (melody != null)
                      TextButton.icon(
                        onPressed: () => _togglePreview(melody, range),
                        icon: Icon(previewing ? Icons.stop : Icons.play_arrow),
                        label: Text(previewing
                            ? l10n.practiceStopReplay
                            : startIndex == null
                                ? l10n.practicePreviewReference
                                : l10n.practicePlayFromNote(noteNameForMidi(
                                    melody.playback.notes[startIndex].midi))),
                      ),
                    if (!previewing && startIndex != null)
                      IconButton(
                        onPressed: () => setState(() {
                          _previewStartId = null;
                          _previewEndId = null;
                          _choosingEnd = false;
                        }),
                        tooltip: l10n.practicePreviewClearStart,
                        icon: const Icon(Icons.close),
                      ),
                    if (!previewing && startIndex != null && melody != null)
                      InputChip(
                        label: Text(endIndex == null
                            ? l10n.practicePreviewSetEnd
                            : l10n.practicePreviewEndAt(noteNameForMidi(
                                melody.playback.notes[endIndex].midi))),
                        selected: _choosingEnd,
                        onPressed: () =>
                            setState(() => _choosingEnd = !_choosingEnd),
                        onDeleted: endIndex == null
                            ? null
                            : () => setState(() {
                                  _previewEndId = null;
                                  _choosingEnd = false;
                                }),
                        deleteButtonTooltipMessage:
                            l10n.practicePreviewClearEnd,
                      ),
                    if (melody != null) _previewSpeedControl(l10n, previewing),
                    if (melody != null)
                      FilterChip(
                        label: Text(l10n.practicePreviewLoop),
                        selected: _loopPreview,
                        onSelected: previewing
                            ? null
                            : (value) => setState(() => _loopPreview = value),
                      ),
                  ],
                ),
              if (!_showComparison && _choosingEnd)
                Text(l10n.practicePreviewChooseEnd),
              if (_showComparison &&
                  comparisonRange != null &&
                  (widget.onStart != null || melody != null))
                Wrap(
                  spacing: 8,
                  children: [
                    if (melody != null)
                      TextButton.icon(
                        onPressed: () => _togglePreview(melody, comparisonRange,
                            fromComparison: true),
                        icon: Icon(previewing ? Icons.stop : Icons.play_arrow),
                        label: Text(previewing
                            ? l10n.practiceStopReplay
                            : l10n.practiceHearReferencePassage),
                      ),
                    if (widget.onStart != null)
                      TextButton.icon(
                        onPressed: () => widget.onStart!(comparisonRange),
                        icon: const Icon(Icons.replay),
                        label: Text(l10n.practiceRetryPassage),
                      ),
                  ],
                ),
              Expanded(
                child: switch ((_showComparison, _playingMelody)) {
                  (_, final melody?) =>
                    _previewMeasure(melody, instrument, l10n),
                  (true, _) => _comparison(score, l10n, comparisonRange),
                  _ => SingleChildScrollView(
                      key: PageStorageKey(_staffIndex),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.reference.exercise?.instructions
                              case final text?)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(text),
                            ),
                          if (instrument == Instrument.doubleBass)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(l10n.practiceBassWrittenOctave),
                            ),
                          MultiSystemView(
                            score: bowedWrittenScore(
                                _withFingerings(
                                    melody?.score ?? score, instrument, l10n),
                                instrument),
                            staffSpace: 11,
                            theme: CrispNotationTheme(
                              staffColor: widget.palette.textPrimary,
                              noteColor: widget.palette.textPrimary,
                            ),
                            elementColors: {
                              if (startIndex != null)
                                _previewStartId!: widget.palette.tone,
                              if (endIndex != null &&
                                  _previewEndId != _previewStartId)
                                _previewEndId!: widget.palette.accent,
                            },
                            onElementTap: melody == null
                                ? null
                                : (id) => _selectPassageNote(melody, id),
                          ),
                        ],
                      ),
                    ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _hasPitchIssue(ComparisonRow row) => switch (row.kind) {
        ComparisonKind.matched =>
          (row.played?.cents?.abs() ?? 0) > widget.toleranceCents,
        ComparisonKind.substituted ||
        ComparisonKind.missed ||
        ComparisonKind.added =>
          true,
        ComparisonKind.unassessed => false,
      };

  int? _milliseconds(double? seconds) =>
      seconds == null ? null : (seconds * 1000).round();

  bool _hasTimingIssue(ComparisonRow row) {
    bool outsideTolerance(double? seconds) =>
        (_milliseconds(seconds)?.abs() ?? 0) > _timingToleranceMs;
    return outsideTolerance(row.onsetErrorSeconds) ||
        outsideTolerance(row.durationErrorSeconds);
  }

  bool _matchesFilter(ComparisonRow row) => switch (_comparisonFilter) {
        _ComparisonFilter.all => true,
        _ComparisonFilter.pitch => _hasPitchIssue(row),
        _ComparisonFilter.timing => _hasTimingIssue(row),
      };

  Widget _comparison(
      Score score, AppLocalizations l10n, PracticeNoteRange? range) {
    final expandRepeats = range != null || _expandRepeats;
    final key = (_staffIndex, expandRepeats, _transpose);
    final analysis = _comparisons.putIfAbsent(
        key, () => widget.compare!(score, expandRepeats, range));
    return FutureBuilder<List<ComparisonRow>?>(
      future: analysis,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snapshot.data;
        if (rows == null || snapshot.hasError) {
          return Center(child: Text(l10n.practiceComparisonUnavailable));
        }
        final counts = <ComparisonKind, int>{};
        for (final row in rows) {
          counts.update(row.kind, (value) => value + 1, ifAbsent: () => 1);
        }
        int count(ComparisonKind kind) => counts[kind] ?? 0;
        final cues = _comparisonCues.putIfAbsent(key, () {
          final measures = <ReferenceCue>[];
          final expected = referenceMelody(score,
              expandRepeats: expandRepeats, cues: measures);
          return {
            if (expected != null)
              for (final (index, note) in expected.indexed)
                note: (index: index, cue: measures[index]),
          };
        });
        final visibleRows = [
          for (final (index, row) in rows.indexed)
            if (_matchesFilter(row)) index,
        ];
        final selectionKey = (key, _comparisonFilter);
        final selected = _selectedComparisonRows[selectionKey] ??
            visibleRows.firstWhere(
                (index) => cues.containsKey(rows[index].expected),
                orElse: () => -1);
        final focus = selected < 0 ? null : cues[rows[selected].expected];
        void select(int index) {
          setState(() {
            if (!_matchesFilter(rows[index])) {
              _comparisonFilter = _ComparisonFilter.all;
            }
            _selectedComparisonRows[(key, _comparisonFilter)] = index;
          });
        }

        final startIndex = range?.startIndex;
        final endIndex = range?.endIndex;
        String noteAt(int index) =>
            noteNameForMidi(cues.keys.elementAt(index).midi);

        final list = ListView.builder(
          key: PageStorageKey(selectionKey),
          itemCount: visibleRows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.comparisonSource case final source?)
                      Text(source),
                    if (startIndex != null && startIndex < cues.length)
                      Text(endIndex == null || endIndex >= cues.length
                          ? l10n.practiceComparisonFromNote(noteAt(startIndex))
                          : l10n.practiceComparisonNoteRange(
                              noteAt(startIndex), noteAt(endIndex))),
                    Text(l10n.practiceComparisonSummary(
                      count(ComparisonKind.matched),
                      count(ComparisonKind.substituted),
                      count(ComparisonKind.missed),
                      count(ComparisonKind.added),
                      count(ComparisonKind.unassessed),
                    )),
                    if (visibleRows.isEmpty &&
                        _comparisonFilter == _ComparisonFilter.pitch)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(l10n.practiceComparisonNoPitchIssues),
                      ),
                    if (visibleRows.isEmpty &&
                        _comparisonFilter == _ComparisonFilter.timing)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(rows.any((row) =>
                                row.onsetErrorSeconds != null ||
                                row.durationErrorSeconds != null)
                            ? l10n.practiceComparisonNoTimingIssues(
                                _timingToleranceMs)
                            : l10n.practiceComparisonTimingUnavailable),
                      ),
                  ],
                ),
              );
            }
            final rowIndex = visibleRows[index - 1];
            final row = rows[rowIndex];
            final played = row.played;
            final milliseconds = _milliseconds(row.onsetErrorSeconds);
            final lengthError = _milliseconds(row.durationErrorSeconds);
            final cents = row.kind == ComparisonKind.matched
                ? played?.cents?.round()
                : null;
            final details = [
              if (cents != null)
                l10n.transcriptionCentsValue('${cents > 0 ? '+' : ''}$cents'),
              if (milliseconds != null)
                if (milliseconds < 0)
                  l10n.practiceComparisonEarly(-milliseconds)
                else if (milliseconds > 0)
                  l10n.practiceComparisonLate(milliseconds)
                else
                  l10n.practiceComparisonOnBeat,
              if (lengthError != null)
                if (lengthError < 0)
                  l10n.practiceComparisonShorter(-lengthError)
                else if (lengthError > 0)
                  l10n.practiceComparisonLonger(lengthError)
                else
                  l10n.practiceComparisonOnLength,
            ];
            final playFrom = widget.onPlayFrom;
            return ListTile(
              dense: true,
              title: Text(_comparisonLabel(row, l10n)),
              subtitle: details.isEmpty ? null : Text(details.join(' · ')),
              selected: focus != null && selected == rowIndex,
              onTap: cues.containsKey(row.expected)
                  ? () => select(rowIndex)
                  : null,
              trailing: played == null || playFrom == null
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.play_arrow),
                          tooltip: l10n.practicePlayFromNote(played.name),
                          onPressed: () => playFrom(played, original: false),
                        ),
                        if (played.start < widget.originalAudioSamples)
                          IconButton(
                            icon: const Icon(Icons.headphones),
                            tooltip:
                                l10n.practicePlayOriginalFromNote(played.name),
                            onPressed: () => playFrom(played, original: true),
                          ),
                      ],
                    ),
              textColor: row.kind == ComparisonKind.matched
                  ? widget.palette.textPrimary
                  : widget.palette.textSecondary,
            );
          },
        );
        if (focus == null) return list;
        final measureRows = <String, int>{};
        for (final (index, row) in rows.indexed) {
          final cue = cues[row.expected]?.cue;
          if (cue != null && identical(cue.score, focus.cue.score)) {
            measureRows[cue.noteId] = index;
          }
        }
        final palette = widget.palette;
        Color ink(ComparisonRow row) => switch (row.kind) {
              ComparisonKind.matched => palette.noteIntonationColor(
                  row.played?.cents, widget.toleranceCents),
              ComparisonKind.substituted => palette.offPitch,
              ComparisonKind.missed => Theme.of(context).colorScheme.error,
              ComparisonKind.unassessed => palette.textFaint,
              ComparisonKind.added => palette.textSecondary,
            };
        return LayoutBuilder(builder: (context, constraints) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints:
                    BoxConstraints(maxHeight: constraints.maxHeight * .42),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.practiceComparisonReferenceAttack(
                            focus.index + 1,
                            cues.length,
                            _comparisonLabel(rows[selected], l10n)),
                        style: TextStyle(color: palette.textPrimary),
                      ),
                      MultiSystemView(
                        key: const ValueKey('comparisonMeasure'),
                        score: bowedWrittenScore(focus.cue.score,
                            widget.reference.fingeringInstrument),
                        staffSpace: 9,
                        theme: CrispNotationTheme(
                          staffColor: palette.textPrimary,
                          noteColor: palette.textPrimary,
                        ),
                        elementColors: {
                          for (final entry in measureRows.entries)
                            entry.key: ink(rows[entry.value]),
                        },
                        onElementTap: (id) {
                          final index = measureRows[id];
                          if (index != null) select(index);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: list),
            ],
          );
        });
      },
    );
  }

  String _comparisonLabel(ComparisonRow row, AppLocalizations l10n) {
    final expected = row.expected;
    return switch (row.kind) {
      ComparisonKind.matched => noteNameForMidi(expected!.midi),
      ComparisonKind.substituted => l10n.practiceComparisonWrong(
          noteNameForMidi(expected!.midi), row.played!.name),
      ComparisonKind.missed =>
        l10n.practiceComparisonMissed(noteNameForMidi(expected!.midi)),
      ComparisonKind.added => l10n.practiceComparisonAdded(row.played!.name),
      ComparisonKind.unassessed =>
        l10n.practiceComparisonUnassessed(noteNameForMidi(expected!.midi)),
    };
  }
}
