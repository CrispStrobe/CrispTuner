import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/practice_recording.dart';

void main() {
  test('copies accepted PCM, spans blocks and clips to the sample limit', () {
    final recording = PracticeRecording(sampleLimit: 2050);
    final input = Uint8List(5000)..fillRange(0, 5000, 0x7f);
    recording.append(input, 2047);
    input.fillRange(0, input.length, 0);
    recording.append(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]), 4);
    expect(recording.atLimit, isTrue);
    expect(recording.chunks.map((chunk) => chunk.length), [4096, 4]);
    final captured = recording.chunks.expand((chunk) => chunk).toList();
    expect(captured.take(4094), everyElement(0x7f));
    expect(captured.skip(4094), [1, 2, 3, 4, 5, 6]);
  });

  test('WAV metadata counts only complete accepted samples', () {
    final recording = PracticeRecording(sampleLimit: 8);
    recording.append(Uint8List.fromList([1, 2, 3, 4, 5]), 1);
    expect(recording.chunks.single, [1, 2]);
    final header = ByteData.sublistView(recording.waveHeader(44100));
    expect(header.getUint32(0), 0x52494646);
    expect(header.getUint32(4, Endian.little), 38);
    expect(header.getUint32(24, Endian.little), 44100);
    expect(header.getUint32(28, Endian.little), 88200);
    expect(header.getUint16(34, Endian.little), 16);
    expect(header.getUint32(40, Endian.little), 2);
  });

  test('a suffix starts on the selected sample and keeps its WAV length', () {
    final recording = PracticeRecording(sampleLimit: 2050)
      ..append(Uint8List(4094), 2047)
      ..append(Uint8List.fromList([1, 2, 3, 4, 5, 6]), 3);

    expect(recording.sampleCount, 2050);
    expect(recording.chunksFrom(2047), [
      [1, 2],
      [3, 4, 5, 6],
    ]);
    expect(recording.chunksFrom(2048).single, [3, 4, 5, 6]);
    expect(recording.chunksFrom(2050), isEmpty);
    expect(recording.containsSample(2050), isFalse);
    final header =
        ByteData.sublistView(recording.waveHeader(44100, startSample: 2047));
    expect(header.getUint32(4, Endian.little), 42);
    expect(header.getUint32(40, Endian.little), 6);
  });
}
