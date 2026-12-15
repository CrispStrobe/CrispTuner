import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tuner/main.dart';
import 'support/settings.dart';

/// The app persists the concert pitch and instrument, and restoring them is
/// easy to break silently — nothing else in the UI would look wrong.
void main() {
  testWidgets('restores a saved A4 frequency and instrument on launch',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.a4_frequency': 432.0,
      'flutter.instrument_name': 'ukulele',
    });
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    expect(find.text('A4: 432.0 Hz'), findsOneWidget);
    expect(find.text('Ukulele'), findsOneWidget);
    // Ukulele is a four-string instrument, so the guitar's six indicators
    // must have been replaced.
    expect(find.byIcon(Icons.play_circle_outline), findsNWidgets(4));
  });

  testWidgets('falls back to defaults when nothing is stored', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    expect(find.text('A4: 440.0 Hz'), findsOneWidget);
    expect(find.text('Guitar'), findsOneWidget);
  });

  testWidgets('reset restores and persists the settings defaults',
      (tester) async {
    const customStrings = ['C2', 'G2', 'D3', 'A3'];
    SharedPreferences.setMockInitialValues({
      'flutter.a4_frequency': 432.0,
      'flutter.instrument_name': 'cello',
      'flutter.tuning_id': 'custom',
      'flutter.custom_strings': customStrings,
      'flutter.in_tune_cents': 10,
      'flutter.detector': 'mpm',
      'flutter.temperament': 'vallotti',
      'flutter.referenceTone': 'triangle',
      'flutter.transcription_model': 'humming',
    });
    tester.view.physicalSize = const Size(795, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();
    await openTunerSettings(tester);
    expect(find.text('A4: 432.0 Hz'), findsOneWidget);
    expect(find.text('Humming / singing'), findsOneWidget);

    await tester.tap(find.text('Reset to defaults'));
    await tester.pumpAndSettle();

    expect(tester.widget<Slider>(find.byType(Slider)).value, 440.0);
    expect(find.text('±5¢'), findsOneWidget);
    expect(find.text('Guitar'), findsOneWidget);
    expect(find.text('Equal'), findsOneWidget);
    expect(find.text('YIN (recommended)'), findsOneWidget);
    expect(find.text('Sine'), findsOneWidget);
    expect(find.text('Basic Pitch (built-in)'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('a4_frequency'), 440.0);
    expect(prefs.getString('detector'), 'yin');
    expect(prefs.getInt('in_tune_cents'), isNull);
    expect(prefs.getStringList('custom_strings'), customStrings);
  });

  testWidgets('restores a saved detector choice', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.detector': 'mpm',
    });
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    expect(find.text('MPM (more sensitive)'), findsOneWidget);
  });

  testWidgets('defaults to YIN when the stored detector is unknown',
      (tester) async {
    // A setting written by a future build, or corrupted: the app must not
    // start without a detector because a string did not match an enum.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.detector': 'crepe',
    });
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    expect(find.text('YIN (recommended)'), findsOneWidget);
  });

  testWidgets('migrates the pre-2.2 integer instrument preference',
      (tester) async {
    // 2.1.1 stored the instrument as an index into an enum that read
    // [guitar, cello, bass, violin, ukulele, mandolin]. Index 4 was the
    // ukulele then; in today's enum index 4 is something else entirely, and
    // asking for the key as a String would throw outright.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.a4_frequency': 440.0,
      'flutter.instrument': 4,
    });
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    expect(find.text('Ukulele'), findsOneWidget);
  });

  testWidgets('migrates a pre-2.2 cello preference to the reordered enum',
      (tester) async {
    // Index 1 was the cello, which now sits at a different position.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.instrument': 1,
    });
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const TunerApp());
    await tester.pumpAndSettle();

    await openTunerSettings(tester);
    expect(find.text('Cello'), findsOneWidget);
  });
}
