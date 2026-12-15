@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/audio_service_mobile.dart';
import 'package:flutter_tuner/metronome_audio.dart';
import 'package:flutter_tuner/practice_recording.dart';
import 'package:flutter_tuner/reference_tone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_pcm_sound/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('native chord output mixes both frequencies in one feed', () async {
    final output = ToneGeneratorService();
    await output.init();
    output.playChord([440, 660]);
    await Future<void>.delayed(Duration.zero);
    final feed = calls.singleWhere((call) => call.method == 'feed');
    final bytes = feed.arguments['buffer'] as Uint8List;
    final data = ByteData.sublistView(bytes);
    const frame = 900;
    const phase = 2 * math.pi * frame / 44100;
    final expected = 8000 * (math.sin(440 * phase) + math.sin(660 * phase));
    expect(data.getInt16(frame * 2, Endian.little), closeTo(expected, 1));
    expect(data.getInt16(22, Endian.little).abs(), lessThan(250));
    output.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test('reference sounds keep the fundamental and headroom', () {
    const step = 2 * math.pi * 440 / 44100;
    for (final tone in ReferenceTone.values) {
      expect(tone.sample(0, step), 0);
      expect(tone.sample(2 * math.pi, step), closeTo(0, 1e-12));
      for (var frame = 1; frame < 110; frame++) {
        expect(tone.sample(frame * step, step).abs(), lessThanOrEqualTo(1));
      }
    }
    expect(ReferenceTone.organ.sample(.3, step),
        isNot(closeTo(ReferenceTone.sine.sample(.3, step), 1e-3)));
  });

  test('native reference stop appends one phase-continuous fade to zero',
      () async {
    final output = ToneGeneratorService();
    addTearDown(output.dispose);
    await output.init();
    output.playNote(440);
    output.stopNote();
    output.stopNote();
    await Future<void>.delayed(Duration.zero);

    final feeds = calls.where((call) => call.method == 'feed').toList();
    expect(feeds, hasLength(2));
    final tail =
        ByteData.sublistView(feeds.last.arguments['buffer'] as Uint8List);
    const rate = 44100;
    final tailFrames = (rate * referenceToneReleaseSeconds).round();
    expect(tail.lengthInBytes, tailFrames * 2);
    for (final frame in [0, 25, tailFrames ~/ 2, tailFrames - 1]) {
      final phase = 2 * math.pi * 440 * (2000 + frame) / rate;
      final gain = 1 - frame / (tailFrames - 1);
      expect(tail.getInt16(frame * 2, Endian.little),
          closeTo(16000 * math.sin(phase) * gain, 1));
    }

    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
          const MethodCall('OnFeedSamples', {'remaining_frames': 0})),
      null,
    );
    expect(calls.where((call) => call.method == 'feed'), hasLength(2));
  });

  test('native metronome feeds one short shaped click', () async {
    final output = ToneGeneratorService();
    addTearDown(output.dispose);
    await output.init();
    output.playMetronomeClick(MetronomeClick.accent);
    await Future<void>.delayed(Duration.zero);
    final feed = calls.singleWhere((call) => call.method == 'feed');
    final bytes = feed.arguments['buffer'] as Uint8List;
    final pcm = ByteData.sublistView(bytes);
    expect(bytes.length, (44100 * .022).round() * 2);
    expect(pcm.getInt16(0, Endian.little), 0);
    expect(pcm.getInt16(100, Endian.little).abs(), greaterThan(1000));
    expect(pcm.getInt16(bytes.length - 2, Endian.little).abs(), lessThan(2));
  });

  test('native playback keeps held phases and resets explicit attacks',
      () async {
    final output = ToneGeneratorService();
    addTearDown(output.dispose);
    await output.init();
    output.playChord([440], attacks: {440});
    await Future<void>.delayed(Duration.zero);

    Future<int> firstSampleOfNextFeed() async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
            const MethodCall('OnFeedSamples', {'remaining_frames': 0})),
        null,
      );
      final feed = calls.lastWhere((call) => call.method == 'feed');
      return ByteData.sublistView(feed.arguments['buffer'] as Uint8List)
          .getInt16(0, Endian.little);
    }

    double phaseAt(int frame) => 2 * math.pi * 440 * frame / 44100;
    output.playChord([440, 660], attacks: {660});
    expect(await firstSampleOfNextFeed(),
        closeTo(8000 * math.sin(phaseAt(2000)), 1));
    output.playChord([440], attacks: {});
    expect(await firstSampleOfNextFeed(),
        closeTo(16000 * math.sin(phaseAt(4000)), 1));
    output.playChord([440], attacks: {440});
    expect(await firstSampleOfNextFeed(), 0);
  });

  test('native feed starts at the selected sample and flushes before a tone',
      () async {
    final output = ToneGeneratorService();
    final recording = PracticeRecording(sampleLimit: 5)
      ..append(Uint8List.fromList([0x12, 0x34, 0x56, 0x78]), 2);
    await output.init();
    final playback = output.playPracticeAudio(recording, startSample: 1);
    await Future<void>.delayed(Duration.zero);
    final firstFeed = calls.singleWhere((call) => call.method == 'feed');
    expect(firstFeed.arguments['buffer'], [0x56, 0x78]);
    output.stopPracticeAudio();
    await playback;
    output.playNote(440);
    await Future<void>.delayed(Duration.zero);
    final methods = calls.map((call) => call.method).toList();
    expect(methods, [
      'setup',
      'setLogLevel',
      'setFeedThreshold',
      'feed',
      'release',
      'setup',
      'setLogLevel',
      'setFeedThreshold',
      'feed',
    ]);
    output.dispose();
    await Future<void>.delayed(Duration.zero);
  });
}
