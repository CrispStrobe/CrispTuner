// SPDX-License-Identifier: MPL-2.0
import 'dart:math' as math;
import 'dart:typed_data';

/// PCM16 mono for one explicitly armed take. Storage grows in small blocks
/// and never exceeds the initial sample limit.
class PracticeRecording {
  PracticeRecording({required this.sampleLimit}) : assert(sampleLimit > 0);

  static const maxSeconds = 120;
  static const _blockBytes = 4096;
  final int sampleLimit;
  final _blocks = <Uint8List>[];
  int _bytes = 0;

  int get sampleCount => _bytes ~/ 2;
  bool get isEmpty => _bytes == 0;
  bool get atLimit => _bytes >= sampleLimit * 2;

  bool containsSample(int sample) => sample >= 0 && sample < sampleCount;

  /// Append only the complete samples accepted by the take's capture clock.
  void append(Uint8List pcm, int acceptedSamples) {
    assert(acceptedSamples >= 0);
    final length = math.min(math.min(acceptedSamples, pcm.length ~/ 2) * 2,
        sampleLimit * 2 - _bytes);
    var offset = 0;
    while (offset < length) {
      final destination = _bytes % _blockBytes;
      if (destination == 0) _blocks.add(Uint8List(_blockBytes));
      final count = math.min(length - offset, _blockBytes - destination);
      _blocks.last.setRange(destination, destination + count, pcm, offset);
      offset += count;
      _bytes += count;
    }
  }

  /// Buffers are read in review, while capture is stopped.
  Iterable<Uint8List> get chunks => chunksFrom(0);

  Iterable<Uint8List> chunksFrom(int startSample) sync* {
    final offset = _byteOffset(startSample);
    if (offset == _bytes) return;
    for (var index = offset ~/ _blockBytes; index < _blocks.length; index++) {
      final block = _blocks[index];
      final blockStart = index * _blockBytes;
      final start = math.max(0, offset - blockStart);
      final end = math.min(block.length, _bytes - blockStart);
      yield start == 0 && end == block.length
          ? block
          : Uint8List.sublistView(block, start, end);
    }
  }

  int _byteOffset(int sample) =>
      RangeError.checkValueInInterval(sample, 0, sampleCount, 'startSample') *
      2;

  /// RIFF header for streaming the chunks to the browser's media element,
  /// without assembling a second full-length byte array.
  Uint8List waveHeader(int sampleRate, {int startSample = 0}) {
    final length = _bytes - _byteOffset(startSample);
    final header = ByteData(44)
      ..setUint32(0, 0x52494646) // RIFF
      ..setUint32(4, length + 36, Endian.little)
      ..setUint32(8, 0x57415645) // WAVE
      ..setUint32(12, 0x666d7420) // fmt
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little) // Linear PCM
      ..setUint16(22, 1, Endian.little) // Mono
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(36, 0x64617461) // data
      ..setUint32(40, length, Endian.little);
    return header.buffer.asUint8List();
  }
}
