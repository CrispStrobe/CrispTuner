import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/intonation_history.dart';
import 'package:flutter_tuner/l10n/app_localizations.dart';
import 'package:flutter_tuner/practice_piano_roll.dart';

void main() {
  testWidgets('a playback restart follows its new position', (tester) async {
    const rate = 44100;
    var position = 0;
    Future<void> show(int generation) => tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: PracticePianoRoll(
              notesBetween: (start, end) => const [],
              durationSamples: rate * 20,
              sampleRate: rate,
              inTuneCents: 5,
              showCents: false,
              onNoteTap: (_) {},
              replayPosition: () => position,
              replayGeneration: generation,
            ),
          ),
        ));

    await show(0);
    await tester.tap(find.byTooltip('Later notes'));
    await tester.pump();
    expect(find.text('4–8 s'), findsOneWidget);

    position = rate * 12;
    await show(1);
    expect(find.text('12–16 s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'a compact roll pages through the take and keeps accessible cents',
      (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const rate = 44100;
    const a = PracticedNote(45, -1, 0, rate ~/ 2, 0, 3);
    const d = PracticedNote(50, -1, rate * 8, rate * 9, -12, 3);
    const gap = (start: rate * 15 ~/ 4, end: rate * 9 ~/ 2);
    PracticedNote? selected;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: PracticePianoRoll(
          notesBetween: (start, end) => [
            for (final note in [a, d])
              if (note.start < end && note.end > start) note,
          ],
          uncertaintyBetween: (start, end) =>
              gap.start < end && gap.end > start ? [gap] : [],
          durationSamples: rate * 9,
          sampleRate: rate,
          inTuneCents: 5,
          showCents: false,
          onNoteTap: (note) => selected = note,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('8–12 s'), findsOneWidget);
    final dBar = find.bySemanticsLabel(
        'D3 · Too Flat ↓ · -12¢. Starts at 8 s. Duration 1 s.');
    expect(dBar, findsOneWidget);
    expect(find.text('Uncertain pitch'), findsNothing);
    await tester.tap(dBar);
    expect(selected, same(d));
    await tester.tap(find.byTooltip('Earlier notes'));
    await tester.pump();
    expect(find.text('No recognized notes in this interval.'), findsOneWidget);
    expect(
        find.bySemanticsLabel(
            'Uncertain pitch. Starts at 3.75 s. Duration 0.75 s.'),
        findsOneWidget);
    await tester.tap(find.byTooltip('Earlier notes'));
    await tester.pump();
    expect(find.byTooltip('A2 · In Tune ✓ · 0¢'), findsOneWidget);
    expect(find.byTooltip('Uncertain pitch'), findsOneWidget);
    await tester.tap(find.byTooltip('Follow take or playback'));
    await tester.pump();
    expect(dBar, findsOneWidget);
  });
}
