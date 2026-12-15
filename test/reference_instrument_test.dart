import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/reference_bank.dart';
import 'package:flutter_tuner/reference_instrument.dart';

ByteData _wav() {
  const rate = 44100;
  const samples = 4000;
  final wav = ByteData(44 + samples * 2);
  void tag(int offset, String value) {
    for (final (i, code) in value.codeUnits.indexed) {
      wav.setUint8(offset + i, code);
    }
  }

  tag(0, 'RIFF');
  wav.setUint32(4, wav.lengthInBytes - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little);
  wav.setUint16(22, 1, Endian.little);
  wav.setUint32(24, rate, Endian.little);
  wav.setUint32(28, rate * 2, Endian.little);
  wav.setUint16(32, 2, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  wav.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    wav.setInt16(
        44 + 2 * i,
        (16000 * math.sin(2 * math.pi * 440 * i / rate)).round(),
        Endian.little);
  }
  return wav;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the built-in bank contains 24 compact, playable presets', () async {
    final asset = await rootBundle.load(builtInReferenceBankAsset);
    expect(asset.lengthInBytes, lessThan(14 * 1024 * 1024));
    final bank = decodeBuiltInReferenceBank(Uint8List.sublistView(asset));
    expect(bank.presets, hasLength(24));
    final samples = Float32List(8192);
    for (final (index, name) in bank.presets.indexed) {
      final voice = bank.instrument(index).start(442, 44100);
      voice.render(samples);
      expect(samples.any((sample) => sample.abs() > .001), isTrue,
          reason: name);
    }
    final cello = bank.presets.indexWhere((name) => name.startsWith('Cello ·'));
    expect(cello, isNonNegative);
    bank.instrument(cello).start(65.406, 44100).render(samples);
    expect(samples.any((sample) => sample.abs() > .001), isTrue);
  });

  test('retunes a WAV using the exact requested frequency', () {
    final wave = ReferenceWaveSample.parse(_wav());
    expect(wave.rootKey, 69);
    final output = Float32List(1200);
    wave.instrument(69).start(443.6, 44100).render(output);
    for (final frame in [22, 200, 500, 1000]) {
      expect(
          output[frame],
          closeTo(16000 / 32768 * math.sin(2 * math.pi * 443.6 * frame / 44100),
              .001));
    }
  });

  test('WAV drains into silence and rejects truncation', () {
    final wav = _wav();
    expect(
        () => ReferenceWaveSample.parse(ByteData.sublistView(
            wav.buffer.asUint8List(0, wav.lengthInBytes - 1))),
        throwsFormatException);
    final voice =
        ReferenceWaveSample.parse(wav).instrument(69).start(440, 44100);
    final samples = Float32List(4200);
    voice.render(samples);
    expect(samples[3998].abs(), lessThan(.005));
    expect(samples.skip(3999), everyElement(0));
  });
}
