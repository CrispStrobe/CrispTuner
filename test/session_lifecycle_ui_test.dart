import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_stub.dart';
import 'package:flutter_tuner/main.dart';
import 'package:flutter_tuner/transcription.dart';
import 'package:flutter_tuner/transcription_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_audio.dart';

class _Microphone implements AudioService {
  Completer<bool>? permission;
  Completer<void>? opening;
  final callbacks = <Function(Uint8List)>[];
  int stops = 0;
  bool disposed = false;

  @override
  Future<void> init() async {}
  @override
  Future<bool> hasPermission() =>
      permission?.future ?? Future<bool>.value(true);
  @override
  Future<List<AudioInputDevice>> listInputDevices() async => const [];
  @override
  Future<void> startListening(Function(Uint8List) onData,
      {String? deviceId}) async {
    callbacks.add(onData);
    await opening?.future;
  }

  @override
  Future<void> stopListening() async => stops++;
  @override
  void dispose() => disposed = true;

  void play() {
    const samples = BasicPitchGeometry.windowSamples * 2;
    final pcm = ByteData(samples * 2);
    for (var i = 0; i < samples; i++) {
      pcm.setInt16(
          i * 2,
          (12000 * math.sin(2 * math.pi * 196 * i / 44100)).round(),
          Endian.little);
    }
    callbacks.last(pcm.buffer.asUint8List());
  }
}

class _Backend implements TranscriptionBackend {
  Completer<void>? opening;
  final requests = <Completer<TranscriptionResult>>[];
  int starts = 0;
  int stops = 0;
  @override
  bool isRunning = false;
  @override
  String get id => 'deferred-test';
  @override
  String get displayName => 'Deferred test backend';
  @override
  bool get isAvailable => true;
  @override
  int get inputSampleRate => BasicPitchGeometry.sampleRate;
  @override
  int get windowSamples => BasicPitchGeometry.windowSamples;
  @override
  Future<void> start() async {
    starts++;
    await opening?.future;
    isRunning = true;
  }

  @override
  Future<void> stop() async {
    stops++;
    isRunning = false;
  }

  @override
  Future<TranscriptionResult>? transcribe(Float64List window) {
    final pending = Completer<TranscriptionResult>();
    requests.add(pending);
    return pending.future;
  }
}

Finder _transcriptionSwitch() => find.descendant(
      of: find.bySemanticsLabel('Detect chords'),
      matching: find.byType(Switch),
    );

const _oldAnswer = TranscriptionResult(
    [TranscribedNote(84, 0.9, 0.8)], Duration(milliseconds: 1));
const _newAnswer = TranscriptionResult(
    [TranscribedNote(87, 0.9, 0.8)], Duration(milliseconds: 1));

void main() {
  Future<void> mount(
      WidgetTester tester, _Microphone microphone, _Backend backend) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(TunerApp(
      audioService: microphone,
      toneGenerator: SilentToneGenerator(),
      transcriptionBackend: backend,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapMicrophone(WidgetTester tester) async {
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets('a pending permission request can be stopped from the UI',
      (tester) async {
    final microphone = _Microphone()..permission = Completer<bool>();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    expect(find.byTooltip('Stop tuning'), findsOneWidget);
    await tapMicrophone(tester);
    microphone.permission!.complete(true);
    await tester.pumpAndSettle();
    expect(microphone.callbacks, isEmpty);
    expect(find.byTooltip('Start tuning'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('pause cancels opening capture and resume starts a fresh stream',
      (tester) async {
    final microphone = _Microphone()..opening = Completer<void>();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    expect(microphone.callbacks, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    microphone.opening!.complete();
    await tester.pumpAndSettle();
    expect(microphone.stops, 1);
    expect(find.byTooltip('Start tuning'), findsOneWidget);
    microphone.opening = null;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(microphone.callbacks, hasLength(2));
    expect(find.byTooltip('Stop tuning'), findsOneWidget);
    await dispose(tester);
  });

  for (final failOld in [false, true]) {
    testWidgets(
        'late transcription ${failOld ? 'error' : 'success'} cannot change a new capture',
        (tester) async {
      final microphone = _Microphone();
      final backend = _Backend();
      await mount(tester, microphone, backend);
      await tester.tap(_transcriptionSwitch());
      await tester.pump();
      // Enabling the mode alone does not start a worker with no microphone.
      expect(backend.starts, 0);
      await tapMicrophone(tester);
      microphone.play();
      await tester.pump();
      expect(backend.requests, hasLength(1));

      await tapMicrophone(tester);
      expect(find.text('C6'), findsNothing);
      await tapMicrophone(tester);
      microphone.play();
      await tester.pump();
      expect(backend.requests, hasLength(2));
      backend.requests[1].complete(_newAnswer);
      await tester.pump();
      expect(find.text('D#6'), findsOneWidget);

      if (failOld) {
        backend.requests[0].completeError(StateError('old capture failed'));
      } else {
        backend.requests[0].complete(_oldAnswer);
      }
      await tester.pump();
      expect(find.text('D#6'), findsOneWidget);
      expect(find.text('C6'), findsNothing);
      expect(tester.widget<Switch>(_transcriptionSwitch()).value, isTrue);
      expect(tester.takeException(), isNull);
      await dispose(tester);
      expect(backend.isRunning, isFalse);
      expect(microphone.disposed, isTrue);
    });
  }

  testWidgets('turning the mode off during startup keeps it off',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend()..opening = Completer<void>();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    expect(backend.starts, 1);
    expect(tester.widget<Switch>(_transcriptionSwitch()).value, isTrue);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    backend.opening!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(_transcriptionSwitch()).value, isFalse);
    expect(backend.isRunning, isFalse);
    await dispose(tester);
  });

  testWidgets('failed microphone startup clears any initial pitch reading',
      (tester) async {
    final microphone = _Microphone()..opening = Completer<void>();
    final backend = _Backend();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    microphone.play();
    await tester.pump();
    expect(find.text('G'), findsWidgets);
    microphone.opening!.completeError(StateError('microphone startup failed'));
    await tester.pumpAndSettle();
    expect(find.text('0.00 Hz'), findsOneWidget);
    expect(find.byTooltip('Start tuning'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('page disposal owns cleanup even while the model is starting',
      (tester) async {
    final microphone = _Microphone();
    final backend = _Backend()..opening = Completer<void>();
    await mount(tester, microphone, backend);
    await tapMicrophone(tester);
    await tester.tap(_transcriptionSwitch());
    await tester.pump();
    await dispose(tester);
    backend.opening!.complete();
    microphone.play(); // A queued platform callback from the disposed page.
    await tester.pump();
    expect(backend.isRunning, isFalse);
    expect(backend.stops, 1);
    expect(microphone.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
