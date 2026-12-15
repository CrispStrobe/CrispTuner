import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart' show NumberFormat;

import 'intonation_history.dart';
import 'l10n/app_localizations.dart';
import 'theme.dart';
import 'tuner_core.dart';

/// Uses unquantized note timing. Only the visible time window is laid out.
class PracticePianoRoll extends StatefulWidget {
  const PracticePianoRoll({
    super.key,
    required this.notesBetween,
    required this.durationSamples,
    required this.sampleRate,
    required this.inTuneCents,
    required this.showCents,
    required this.onNoteTap,
    this.replayPosition,
    this.replayGeneration = 0,
    this.uncertaintyBetween,
  });

  final List<PracticedNote> Function(int start, int end) notesBetween;
  final int durationSamples;
  final int sampleRate;
  final int inTuneCents;
  final bool showCents;
  final ValueChanged<PracticedNote> onNoteTap;
  final int? Function()? replayPosition;
  final int replayGeneration;
  final List<SampleInterval> Function(int start, int end)? uncertaintyBetween;

  @override
  State<PracticePianoRoll> createState() => _PracticePianoRollState();
}

class _PracticePianoRollState extends State<PracticePianoRoll>
    with SingleTickerProviderStateMixin {
  static const double _pitchLabelWidth = 44;
  static const double _laneHeight = 24;
  static const _blackKeys = {1, 3, 6, 8, 10};
  final _vertical = ScrollController();
  late final Ticker _ticker;
  int _seconds = 4;
  int? _selectedPage;
  int? _cursor;

  int get _pageSamples => _seconds * widget.sampleRate;
  int get _lastPage => math.max(0, widget.durationSamples - 1) ~/ _pageSamples;
  int get _followingPage =>
      (_cursor == null ? _lastPage : _cursor! ~/ _pageSamples)
          .clamp(0, _lastPage);
  int get _page => (_selectedPage ?? _followingPage).clamp(0, _lastPage);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_updateCursor);
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant PracticePianoRoll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.replayPosition == null) != (widget.replayPosition == null) ||
        oldWidget.replayGeneration != widget.replayGeneration) {
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    _cursor = widget.replayPosition?.call();
    if (widget.replayPosition != null) {
      _selectedPage = null;
      if (!_ticker.isActive) _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  void _updateCursor(Duration elapsed) {
    final cursor = widget.replayPosition?.call();
    if (cursor != null &&
        _cursor != null &&
        (cursor - _cursor!).abs() < widget.sampleRate ~/ 25) {
      return;
    }
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = TunerPalette.of(context);
    final start = _page * _pageSamples;
    final end = start + _pageSamples;
    final notes = widget.notesBetween(start, end);
    final uncertainty = widget.uncertaintyBetween?.call(start, end) ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l10n.rollPrevious,
                  onPressed: _page == 0
                      ? null
                      : () => setState(() => _selectedPage = _page - 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(l10n.rollRange(
                    start ~/ widget.sampleRate, end ~/ widget.sampleRate)),
                IconButton(
                  tooltip: l10n.rollNext,
                  onPressed: _page == _lastPage
                      ? null
                      : () => setState(() => _selectedPage = _page + 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: l10n.rollTimeWindow,
                  child: DropdownButton<int>(
                    value: _seconds,
                    items: [
                      for (final seconds in [2, 4, 8])
                        DropdownMenuItem(
                          value: seconds,
                          child: Text(l10n.noteMetricsSeconds('$seconds')),
                        ),
                    ],
                    onChanged: (seconds) {
                      if (seconds == null) return;
                      setState(() {
                        if (_selectedPage != null) {
                          _selectedPage =
                              start ~/ (seconds * widget.sampleRate);
                        }
                        _seconds = seconds;
                      });
                    },
                  ),
                ),
                IconButton(
                  tooltip: l10n.rollFollow,
                  onPressed: _selectedPage == null
                      ? null
                      : () => setState(() => _selectedPage = null),
                  icon: const Icon(Icons.my_location),
                ),
              ],
            ),
          ],
        ),
        if (notes.isEmpty && uncertainty.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(l10n.rollNoNotes),
          )
        else
          _buildGrid(notes, uncertainty, start, end, palette, l10n),
      ],
    );
  }

  Widget _buildGrid(List<PracticedNote> notes, List<SampleInterval> uncertainty,
      int start, int end, TunerPalette palette, AppLocalizations l10n) {
    var lowest = notes.firstOrNull?.midi ?? 60;
    var highest = lowest;
    for (final note in notes.skip(1)) {
      lowest = math.min(lowest, note.midi);
      highest = math.max(highest, note.midi);
    }
    // Leave room around a single sustained note.
    if (highest - lowest < 4) {
      lowest -= 2;
      highest += 2;
    }
    final lanes = highest - lowest + 1;
    final height = lanes * _laneHeight;
    final tickFormat = NumberFormat.decimalPattern(l10n.localeName);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: palette.outline),
        color: palette.surfaceStrong,
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LayoutBuilder(builder: (context, constraints) {
          final labels = math.min(_pitchLabelWidth, constraints.maxWidth / 4);
          final span = constraints.maxWidth - labels;
          double x(int sample) =>
              labels + (sample - start) * span / _pageSamples;
          final cursor = _cursor;
          return Column(
            children: [
              Row(children: [
                SizedBox(width: labels),
                for (var tick = 0; tick < 4; tick++)
                  Expanded(
                    child: Text(
                      l10n.noteMetricsSeconds(tickFormat.format(
                          start ~/ widget.sampleRate + tick * _seconds / 4)),
                      style:
                          TextStyle(fontSize: 10, color: palette.textSecondary),
                    ),
                  ),
              ]),
              if (uncertainty.isNotEmpty)
                _uncertaintyLane(uncertainty, start, end, labels, x, palette,
                    l10n, tickFormat),
              if (notes.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(l10n.rollNoNotes),
                )
              else
                SizedBox(
                  height: math.min(height, 288),
                  child: Scrollbar(
                    controller: _vertical,
                    child: SingleChildScrollView(
                      controller: _vertical,
                      child: SizedBox(
                        height: height,
                        width: constraints.maxWidth,
                        child: Stack(
                          children: [
                            for (var midi = highest; midi >= lowest; midi--)
                              Positioned(
                                top: (highest - midi) * _laneHeight,
                                left: 0,
                                right: 0,
                                height: _laneHeight,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: _blackKeys.contains(midi % 12)
                                        ? palette.surface
                                        : null,
                                    border: Border(
                                      bottom:
                                          BorderSide(color: palette.outline),
                                    ),
                                  ),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 5),
                                      child: ExcludeSemantics(
                                        child: Text(noteNameForMidi(midi),
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: palette.textSecondary)),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            for (var tick = 0; tick < 4; tick++)
                              Positioned(
                                left: labels + tick * span / 4,
                                top: 0,
                                bottom: 0,
                                child: VerticalDivider(
                                    width: 1,
                                    thickness: 1,
                                    color: palette.outline),
                              ),
                            for (final note in notes)
                              Positioned(
                                left: x(math.max(start, note.start)),
                                top: (highest - note.midi) * _laneHeight + 2,
                                width: math.max(
                                    1,
                                    x(math.min(end, note.end)) -
                                        x(math.max(start, note.start))),
                                height: _laneHeight - 4,
                                child:
                                    _noteBar(note, palette, l10n, tickFormat),
                              ),
                            if (cursor != null &&
                                cursor >= start &&
                                cursor < end)
                              Positioned(
                                left: x(cursor),
                                top: 0,
                                bottom: 0,
                                child: IgnorePointer(
                                  child: SizedBox(
                                    key: const ValueKey(
                                        'practice-playback-cursor'),
                                    width: 2,
                                    child: ColoredBox(color: palette.accent),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }

  Widget _uncertaintyLane(
      List<SampleInterval> ranges,
      int start,
      int end,
      double labels,
      double Function(int sample) x,
      TunerPalette palette,
      AppLocalizations l10n,
      NumberFormat timeFormat) {
    final label = l10n.rollUncertainPitch;
    final cursor = _cursor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(left: labels, bottom: 3),
          child: Text(label,
              style: TextStyle(fontSize: 11, color: palette.textSecondary)),
        ),
        SizedBox(
          height: 14,
          child: Stack(
            children: [
              Positioned.fill(
                left: labels,
                child: ColoredBox(color: palette.surface),
              ),
              for (final range in ranges)
                Positioned(
                  left: x(math.max(start, range.start)),
                  top: 2,
                  bottom: 2,
                  width: math.max(
                      1,
                      x(math.min(end, range.end)) -
                          x(math.max(start, range.start))),
                  child: Semantics(
                    label: '$label. ${l10n.rollNoteTiming(
                      timeFormat.format(range.start / widget.sampleRate),
                      timeFormat.format(
                          (range.end - range.start) / widget.sampleRate),
                    )}',
                    child: Tooltip(
                      message: label,
                      excludeFromSemantics: true,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.textSecondary.withValues(alpha: 0.28),
                          border: Border.all(color: palette.textSecondary),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              if (cursor != null && cursor >= start && cursor < end)
                Positioned(
                  left: x(cursor),
                  top: 0,
                  bottom: 0,
                  width: 2,
                  child:
                      IgnorePointer(child: ColoredBox(color: palette.accent)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _noteBar(PracticedNote note, TunerPalette palette,
      AppLocalizations l10n, NumberFormat timeFormat) {
    final cents = note.cents;
    final offset = cents?.round();
    final value = offset == null
        ? null
        : l10n.transcriptionCentsValue('${offset > 0 ? '+' : ''}$offset');
    final color = palette.noteIntonationColor(cents, widget.inTuneCents);
    final description = cents == null
        ? l10n.transcriptionUnmeasured
        : cents.abs() <= widget.inTuneCents
            ? l10n.inTune
            : cents < 0
                ? l10n.tooFlat
                : l10n.tooSharp;
    final label =
        [note.name, description, if (value != null) value].join(' · ');
    final timing = l10n.rollNoteTiming(
      timeFormat.format(note.start / widget.sampleRate),
      timeFormat.format((note.end - note.start) / widget.sampleRate),
    );
    void open() => widget.onNoteTap(note);
    return Semantics(
      label: '$label. $timing',
      button: true,
      onTap: open,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: Color.alphaBlend(
              color.withValues(alpha: 0.21), palette.surfaceStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: BorderSide(color: color),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.showCents && value != null ? value : note.name,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(color: palette.textPrimary, fontSize: 11),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
