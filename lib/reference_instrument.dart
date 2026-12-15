// SPDX-License-Identifier: MPL-2.0
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_melty_soundfont/synthesizer.dart';
import 'package:dart_melty_soundfont/synthesizer_settings.dart';

abstract interface class ReferenceInstrument {
  ReferenceInstrumentVoice start(double frequency, int sampleRate);
}

abstract interface class ReferenceInstrumentVoice {
  void render(Float32List output);
}

const referenceInstrumentByteLimit = 224 * 1024 * 1024;

class ReferenceSoundFont {
  ReferenceSoundFont._(this._loaded, this.presets);

  factory ReferenceSoundFont.parse(ByteData bytes) {
    final names = _readPresetNames(bytes);
    final loaded = Synthesizer.loadByteData(bytes);
    final presets = [
      for (final (index, preset) in loaded.soundFont.presets.indexed)
        '${names[index]} · ${preset.bankNumber}:${preset.patchNumber}',
    ];
    return ReferenceSoundFont._(loaded, presets);
  }

  final Synthesizer _loaded;
  final List<String> presets;

  // SF2 names end at the first NUL. Some banks leave garbage in the rest of
  // the field, which the synthesizer's metadata reader would display.
  static List<String> _readPresetNames(ByteData data) {
    String tag(int start) => _readTag(data, start);
    if (data.lengthInBytes < 12 || tag(0) != 'RIFF' || tag(8) != 'sfbk') {
      throw const FormatException('Expected an SF2 SoundFont');
    }
    for (final list in _chunks(data, 12, data.lengthInBytes)) {
      if (list.id != 'LIST' || list.size < 4 || tag(list.body) != 'pdta') {
        continue;
      }
      for (final chunk in _chunks(data, list.body + 4, list.body + list.size)) {
        if (chunk.id != 'phdr' || chunk.size % 38 != 0 || chunk.size < 76) {
          continue;
        }
        return [
          for (var offset = chunk.body;
              offset < chunk.body + chunk.size - 38;
              offset += 38)
            String.fromCharCodes(data.buffer
                .asUint8List(data.offsetInBytes + offset, 20)
                .takeWhile((byte) => byte != 0)).trim(),
        ];
      }
    }
    throw const FormatException('Missing SF2 presets');
  }

  ReferenceInstrument instrument(int preset) => _SoundFontInstrument(
        _loaded,
        preset,
      );
}

class _SoundFontInstrument implements ReferenceInstrument {
  const _SoundFontInstrument(this.font, this.preset);
  final Synthesizer font;
  final int preset;

  @override
  ReferenceInstrumentVoice start(double frequency, int sampleRate) {
    final synth = Synthesizer.load(
      font.soundFont,
      SynthesizerSettings(
        sampleRate: sampleRate,
        maximumPolyphony: 16,
        enableReverbAndChorus: false,
      ),
    );
    final midi = 69 + 12 * math.log(frequency / 440) / math.ln2;
    final program = font.soundFont.presets[preset];
    final nearestKey = midi.round().clamp(0, 127);
    const referenceVelocity = 100;
    var key = nearestKey;
    var velocity = referenceVelocity;
    var distance = double.infinity;
    for (final region in program.regions) {
      for (final sample in region.instrument.regions) {
        final lowKey = math.max(region.keyRangeStart(), sample.keyRangeStart());
        final highKey = math.min(region.keyRangeEnd(), sample.keyRangeEnd());
        final lowVelocity =
            math.max(region.velocityRangeStart(), sample.velocityRangeStart());
        final highVelocity =
            math.min(region.velocityRangeEnd(), sample.velocityRangeEnd());
        if (lowKey > highKey || lowVelocity > highVelocity) continue;
        final candidateKey = nearestKey.clamp(lowKey, highKey);
        final candidateVelocity =
            referenceVelocity.clamp(lowVelocity, highVelocity);
        final keyDistance = (midi - candidateKey).abs();
        if (keyDistance < distance ||
            (keyDistance == distance &&
                (candidateVelocity - referenceVelocity).abs() <
                    (velocity - referenceVelocity).abs())) {
          key = candidateKey;
          velocity = candidateVelocity;
          distance = keyDistance;
        }
      }
    }

    final channel = program.bankNumber == 128 ? 9 : 0;
    synth.selectPreset(channel: channel, preset: preset);
    // Keep references such as A4 playable even on bass presets that stop
    // below it. Use coarse tuning to reach the note, then bend for calibration.
    final semitones = midi - key;
    final coarse = (nearestKey - key).clamp(-64, 63);
    if (coarse != 0) {
      final settings = synth.channels[channel];
      settings.setRpnCoarse(0);
      settings.setRpnFine(2);
      settings.dataEntryCoarse(coarse + 64);
    }
    final bend = (8192 + (semitones - coarse) * 4096).round().clamp(0, 16383);
    synth.processMidiMessage(
      channel: channel,
      command: 0xe0,
      data1: bend & 127,
      data2: bend >> 7,
    );
    synth.noteOn(channel: channel, key: key, velocity: velocity);
    return _SoundFontVoice(synth);
  }
}

class _SoundFontVoice implements ReferenceInstrumentVoice {
  _SoundFontVoice(this.synth);
  final Synthesizer synth;
  Float32List _right = Float32List(0);

  @override
  void render(Float32List output) {
    if (_right.length != output.length) _right = Float32List(output.length);
    synth.render(output, _right);
    for (var i = 0; i < output.length; i++) {
      output[i] = (output[i] + _right[i]) * .5;
    }
  }
}

class ReferenceWaveSample {
  ReferenceWaveSample._(this.samples, this.sampleRate, this.rootKey);

  final Float32List samples;
  final int sampleRate;
  final int rootKey;

  factory ReferenceWaveSample.parse(ByteData data) {
    if (data.lengthInBytes < 12 ||
        _readTag(data, 0) != 'RIFF' ||
        _readTag(data, 8) != 'WAVE') {
      throw const FormatException('Expected RIFF/WAVE');
    }

    var rate = 0;
    var channels = 0;
    var audioStart = 0;
    var audioSize = 0;
    var rootKey = 69;
    for (final (:id, :body, :size) in _chunks(data, 12, data.lengthInBytes)) {
      if (id == 'fmt ' && size >= 16) {
        final format = data.getUint16(body, Endian.little);
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        final bits = data.getUint16(body + 14, Endian.little);
        if (format != 1 ||
            bits != 16 ||
            channels < 1 ||
            channels > 2 ||
            rate < 8000 ||
            rate > 192000) {
          throw const FormatException('Expected 16-bit mono or stereo PCM WAV');
        }
      } else if (id == 'data' && audioSize == 0) {
        audioStart = body;
        audioSize = size;
      } else if (id == 'smpl' && size >= 36) {
        rootKey = data.getUint32(body + 12, Endian.little).clamp(0, 127);
      }
    }

    if (rate == 0 || audioSize < channels * 4) {
      throw const FormatException('Missing WAV format or audio');
    }
    final pcm = Float32List(audioSize ~/ (channels * 2));
    for (var frame = 0; frame < pcm.length; frame++) {
      final offset = audioStart + frame * channels * 2;
      final left = data.getInt16(offset, Endian.little);
      final right =
          channels == 1 ? left : data.getInt16(offset + 2, Endian.little);
      pcm[frame] = (left + right) / 65536;
    }
    return ReferenceWaveSample._(pcm, rate, rootKey);
  }

  ReferenceInstrument instrument(int midi) => _WaveInstrument(this, midi);
}

class _WaveInstrument implements ReferenceInstrument {
  const _WaveInstrument(this.wave, this.root);
  final ReferenceWaveSample wave;
  final int root;

  @override
  ReferenceInstrumentVoice start(double frequency, int sampleRate) {
    final rootHz = 440 * math.pow(2, (root - 69) / 12);
    final step = wave.sampleRate / sampleRate * frequency / rootHz;
    return _WaveVoice(wave.samples, step, sampleRate);
  }
}

class _WaveVoice implements ReferenceInstrumentVoice {
  _WaveVoice(this.samples, this.step, int rate) : tailFrames = rate * .008;
  final Float32List samples;
  final double step;
  final double tailFrames;
  double _position = 0;

  @override
  void render(Float32List output) {
    for (var i = 0; i < output.length; i++) {
      if (_position >= samples.length - 1) {
        output.fillRange(i, output.length, 0);
        return;
      }
      final first = _position.floor();
      final fraction = _position - first;
      final tail =
          math.min(1.0, (samples.length - 1 - _position) / (step * tailFrames));
      output[i] =
          (samples[first] + (samples[first + 1] - samples[first]) * fraction) *
              tail;
      _position += step;
    }
  }
}

String _readTag(ByteData data, int start) => String.fromCharCodes(
    data.buffer.asUint8List(data.offsetInBytes + start, 4));

Iterable<({String id, int body, int size})> _chunks(
    ByteData data, int start, int end) sync* {
  while (start + 8 <= end) {
    final size = data.getUint32(start + 4, Endian.little);
    final body = start + 8;
    if (size > end - body) throw const FormatException('Truncated RIFF chunk');
    yield (id: _readTag(data, start), body: body, size: size);
    start = body + size + (size.isOdd ? 1 : 0);
  }
}
