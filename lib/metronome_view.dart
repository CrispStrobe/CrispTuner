// SPDX-License-Identifier: MPL-2.0
import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';
import 'metronome.dart';

class MetronomeView extends StatefulWidget {
  const MetronomeView({super.key, required this.metronome});

  final Metronome metronome;

  @override
  State<MetronomeView> createState() => _MetronomeViewState();
}

class _MetronomeViewState extends State<MetronomeView> {
  int? _dragTempo;

  @override
  Widget build(BuildContext context) {
    final metronome = widget.metronome;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: ListenableBuilder(
          listenable: metronome,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(l10n.metronomeTitle,
                        style: theme.textTheme.titleLarge),
                  ),
                  const CloseButton(),
                ],
              ),
              Center(
                child: Text(l10n.metronomeBpm(_dragTempo ?? metronome.bpm),
                    style: theme.textTheme.headlineMedium),
              ),
              Slider(
                value: (_dragTempo ?? metronome.bpm).toDouble(),
                min: Metronome.minBpm.toDouble(),
                max: Metronome.maxBpm.toDouble(),
                divisions: Metronome.maxBpm - Metronome.minBpm,
                semanticFormatterCallback: (value) =>
                    l10n.metronomeBpm(value.round()),
                onChanged: (value) =>
                    setState(() => _dragTempo = value.round()),
                onChangeEnd: (value) {
                  setState(() => _dragTempo = null);
                  metronome.setBpm(value.round());
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove),
                    tooltip: l10n.metronomeSlower,
                    onPressed: metronome.bpm == Metronome.minBpm
                        ? null
                        : () => metronome.setBpm(metronome.bpm - 1),
                  ),
                  OutlinedButton(
                    onPressed: metronome.tapTempo,
                    child: Text(l10n.metronomeTapTempo),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: l10n.metronomeFaster,
                    onPressed: metronome.bpm == Metronome.maxBpm
                        ? null
                        : () => metronome.setBpm(metronome.bpm + 1),
                  ),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.metronomeBeats),
                trailing: DropdownButton<int>(
                  value: metronome.beats,
                  onChanged: (value) {
                    if (value != null) metronome.setBeats(value);
                  },
                  items: [
                    for (var beats = 1; beats <= Metronome.maxBeats; beats++)
                      DropdownMenuItem(value: beats, child: Text('$beats')),
                  ],
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.metronomeSubdivision),
                trailing: DropdownButton<int>(
                  value: metronome.subdivisions,
                  onChanged: (value) {
                    if (value != null) metronome.setSubdivisions(value);
                  },
                  items: [
                    for (final (index, label) in [
                      l10n.metronomeBeatOnly,
                      l10n.metronomeEighthNotes,
                      l10n.metronomeTriplets,
                      l10n.metronomeSixteenthNotes,
                    ].indexed)
                      DropdownMenuItem(value: index + 1, child: Text(label)),
                  ],
                ),
              ),
              Text(l10n.metronomeAccents, style: theme.textTheme.titleSmall),
              Wrap(
                spacing: 6,
                children: [
                  for (var beat = 0; beat < metronome.beats; beat++)
                    FilterChip(
                      label: Text('${beat + 1}'),
                      tooltip: l10n.metronomeAccentBeat(beat + 1),
                      selected: metronome.accented(beat),
                      side: metronome.running && metronome.beat == beat
                          ? BorderSide(
                              color: theme.colorScheme.primary, width: 2)
                          : null,
                      onSelected: (_) => metronome.toggleAccent(beat),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.metronomeSound),
                value: metronome.sound,
                onChanged: metronome.canPlaySound ? metronome.setSound : null,
              ),
              if (metronome.running)
                Center(
                  child: Text(l10n.metronomePulse(
                      metronome.beat + 1,
                      metronome.beats,
                      metronome.subdivision + 1,
                      metronome.subdivisions)),
                ),
              Center(
                child: FilledButton.icon(
                  onPressed:
                      metronome.running ? metronome.stop : metronome.start,
                  icon: Icon(metronome.running ? Icons.stop : Icons.play_arrow),
                  label: Text(metronome.running
                      ? l10n.metronomeStop
                      : l10n.metronomeStart),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
