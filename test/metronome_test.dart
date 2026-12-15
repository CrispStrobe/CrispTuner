// SPDX-License-Identifier: MPL-2.0
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/main.dart';
import 'package:flutter_tuner/metronome.dart';
import 'package:flutter_tuner/metronome_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_audio.dart';

class _ClickOutput extends SilentToneGenerator implements MetronomeOutput {
  final clicks = <MetronomeClick>[];

  @override
  bool get supportsMetronomeAudio => true;

  @override
  void playMetronomeClick(MetronomeClick click) => clicks.add(click);

  @override
  void stopMetronomeClicks() {}
}

void main() {
  testWidgets('subdivisions and accents follow the absolute beat clock',
      (tester) async {
    final output = _ClickOutput();
    final metronome = Metronome(
      output: output,
      nowMicros: () => tester.binding.clock.now().microsecondsSinceEpoch,
    );
    addTearDown(metronome.dispose);
    metronome.setBpm(120);
    metronome.setBeats(3);
    metronome.setSubdivisions(3);
    metronome.toggleAccent(2);
    metronome.start();
    await tester.pump(const Duration(seconds: 1));
    expect(output.clicks, [
      MetronomeClick.accent,
      MetronomeClick.subdivision,
      MetronomeClick.subdivision,
      MetronomeClick.beat,
      MetronomeClick.subdivision,
      MetronomeClick.subdivision,
      MetronomeClick.accent,
    ]);
    expect(metronome.beat, 2);
    metronome.setSound(false);
    await tester.pump(const Duration(milliseconds: 500));
    expect(metronome.beat, 0);
    expect(output.clicks, hasLength(7));
    metronome.stop();
  });

  testWidgets('tap tempo averages recent taps and resets after a gap',
      (tester) async {
    final metronome = Metronome(
      nowMicros: () => tester.binding.clock.now().microsecondsSinceEpoch,
    );
    addTearDown(metronome.dispose);
    metronome.tapTempo();
    await tester.pump(const Duration(milliseconds: 500));
    metronome.tapTempo();
    expect(metronome.bpm, 120);
    await tester.pump(const Duration(milliseconds: 450));
    metronome.tapTempo();
    expect(metronome.bpm, 126);
    await tester.pump(const Duration(seconds: 3));
    metronome.tapTempo();
    await tester.pump(const Duration(milliseconds: 750));
    metronome.tapTempo();
    expect(metronome.bpm, 80);
  });

  testWidgets('metronome remains running when controls close', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mic = FakeAudioService();
    final output = _ClickOutput();
    await tester.pumpWidget(TunerApp(audioService: mic, toneGenerator: output));
    await tester.pumpAndSettle();
    final metronome = find.byTooltip('Metronome');
    await tester.tap(metronome);
    await tester.pumpAndSettle();
    expect(find.text('100 BPM'), findsOneWidget);
    expect(find.text('Beats per bar'), findsOneWidget);
    expect(find.text('Subdivision'), findsOneWidget);
    await tester.tap(find.text('Start metronome'));
    await tester.pump();
    expect(output.clicks, [MetronomeClick.accent]);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(metronome);
    await tester.pumpAndSettle();
    expect(find.text('Stop metronome'), findsOneWidget);
    await tester.tap(find.text('Stop metronome'));
    await tester.pumpAndSettle();
    final count = output.clicks.length;
    await tester.pump(const Duration(seconds: 1));
    expect(output.clicks, hasLength(count));
    expect(find.text('Start metronome'), findsOneWidget);
  });
}
