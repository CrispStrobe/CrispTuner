// SPDX-License-Identifier: MPL-2.0
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'l10n/app_localizations.dart';
import 'practice_history.dart';
import 'tuner_core.dart' show noteNameForMidi;

class PracticeHistoryView extends StatefulWidget {
  const PracticeHistoryView({
    super.key,
    required this.store,
    this.canOpenPassage,
    this.onOpenPassage,
  });

  final PracticeHistoryStore store;
  final bool Function(SavedPracticeTake)? canOpenPassage;
  final ValueChanged<SavedPracticeTake>? onOpenPassage;

  @override
  State<PracticeHistoryView> createState() => _PracticeHistoryViewState();
}

class _PracticeHistoryViewState extends State<PracticeHistoryView> {
  late Future<List<SavedPracticeTake>> _entries = widget.store.list();
  bool _busy = false;

  Future<void> _perform(Future<void> Function() action,
      {bool refresh = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted && refresh) setState(() => _entries = widget.store.list());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).practiceHistoryFailed),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(SavedPracticeTake take) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.practiceHistoryDelete),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.practiceHistoryDeleteAction),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _perform(() => widget.store.delete(take.id), refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.85,
        child: FutureBuilder<List<SavedPracticeTake>>(
          future: _entries,
          builder: (context, snapshot) {
            final takes = snapshot.connectionState == ConnectionState.done
                ? snapshot.data
                : null;
            return Column(
              children: [
                ListTile(
                  title: Text(l10n.practiceHistoryTitle),
                  subtitle: Text(
                      l10n.practiceHistoryLimit(PracticeHistoryStore.limit)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: l10n.practiceHistoryExport,
                        icon: const Icon(Icons.file_download_outlined),
                        onPressed: _busy || takes == null || takes.isEmpty
                            ? null
                            : () => _perform(() async {
                                  await FilePicker.platform.saveFile(
                                    dialogTitle: l10n.practiceHistoryExport,
                                    fileName:
                                        'crisptuner-practice-history.json',
                                    bytes: PracticeHistoryStore.export(takes),
                                    lockParentWindow: true,
                                  );
                                }),
                      ),
                      const CloseButton(),
                    ],
                  ),
                ),
                Expanded(
                  child: takes == null
                      ? Center(
                          child: snapshot.hasError
                              ? Text(l10n.practiceHistoryFailed)
                              : const CircularProgressIndicator(),
                        )
                      : takes.isEmpty
                          ? Center(child: Text(l10n.practiceHistoryEmpty))
                          : ListView.builder(
                              itemCount: takes.length,
                              itemBuilder: (context, i) => _take(l10n, takes[i],
                                  previousComparableTake(takes, i)),
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _take(AppLocalizations l10n, SavedPracticeTake take,
      SavedPracticeTake? previous) {
    final decimal = NumberFormat.decimalPatternDigits(
        locale: l10n.localeName, decimalDigits: 1);
    final date = DateFormat.yMMMd(l10n.localeName)
        .add_jm()
        .format(take.startedAt.toLocal());
    final average = take.meanAbsoluteCents;
    final previousByMidi = {
      for (final pitch in previous?.pitches ?? const <PracticePitchSummary>[])
        pitch.midi: pitch.meanAbsoluteCents,
    };
    return ExpansionTile(
      key: ValueKey(take.id),
      title: Text(take.title ?? l10n.practiceHistoryFreeTake),
      subtitle: Text([
        date,
        if (take.passage case final passage?) ...[
          switch (passage.range.endIndex) {
            final end? => l10n.practiceHistoryPassageRange(
                passage.range.startIndex + 1, end + 1),
            null =>
              l10n.practiceHistoryPassageStart(passage.range.startIndex + 1),
          },
          if (passage.staff > 0)
            l10n.practiceReferenceStaff(passage.staff + 1, '').trim(),
          if (passage.transpose != 0)
            l10n.practiceTransposeValue(
                '${passage.transpose > 0 ? '+' : ''}${passage.transpose}'),
        ],
        l10n.practiceHistoryMeasured(take.measuredCount, take.noteCount),
        if (average != null) ...[
          l10n.practiceHistoryWithin(take.inTuneCount, take.tolerance),
          l10n.practiceHistoryAverage(decimal.format(average)),
        ],
      ].join(' · ')),
      children: [
        for (final pitch in take.pitches)
          if (pitch.meanAbsoluteCents case final mean?)
            ListTile(
              dense: true,
              title: Text(noteNameForMidi(pitch.midi)),
              subtitle: Text(switch (previousByMidi[pitch.midi]) {
                final before? => l10n.practiceHistoryTrend(
                    decimal.format(before), decimal.format(mean)),
                null => l10n.practiceHistoryAverage(decimal.format(mean)),
              }),
            ),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          children: [
            if (widget.onOpenPassage != null &&
                widget.canOpenPassage?.call(take) == true)
              TextButton.icon(
                onPressed: _busy ? null : () => widget.onOpenPassage!(take),
                icon: const Icon(Icons.music_note),
                label: Text(l10n.practiceHistoryOpenPassage),
              ),
            TextButton.icon(
              onPressed: _busy ? null : () => _delete(take),
              icon: const Icon(Icons.delete_outline),
              label: Text(l10n.practiceHistoryDeleteAction),
            ),
          ],
        ),
      ],
    );
  }
}
