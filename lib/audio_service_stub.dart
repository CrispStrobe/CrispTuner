import 'dart:async';
import 'dart:typed_data';

import 'practice_recording.dart';

/// Canonical PCM16 mono rate delivered to the analysis pipeline.
/// The platform must convert hardware rates (such as 48 kHz) to this rate;
/// never silently reinterpret a stream at a different clock.
const int captureSampleRate = 44100;

/// Validate the hardware or processing clock before converting its samples.
int readCaptureSampleRate(num actual) {
  if (!actual.isFinite ||
      actual < 8000 ||
      actual > 192000 ||
      actual != actual.truncate()) {
    throw StateError('Unsupported PCM clock: $actual Hz');
  }
  return actual.toInt();
}

/// Describes an available audio input device.
class AudioInputDevice {
  final String id;
  final String label;

  const AudioInputDevice({required this.id, required this.label});

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is AudioInputDevice && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => label;
}

/// Shared interface for platform-specific audio capture services.
///
/// Mobile and web implementations must implement this interface via
/// conditional imports in `audio_service.dart`.
abstract class AudioService {
  Future<void> init();
  Future<bool> hasPermission();

  /// List available audio input devices (microphones).
  /// Returns empty list if enumeration is not supported.
  Future<List<AudioInputDevice>> listInputDevices();

  /// Start listening for audio data.
  /// Delivers little-endian PCM16 mono at [captureSampleRate]. A callback may
  /// end between the two bytes of a sample.
  /// If [deviceId] is provided, use that specific input device.
  Future<void> startListening(Function(Uint8List) onData, {String? deviceId});

  Future<void> stopListening();
  void dispose();

  static AudioService create() {
    throw UnsupportedError('Cannot create AudioService on this platform');
  }
}

/// Shared interface for platform-specific tone generation services.
abstract class ToneGeneratorService {
  Future<void> init();
  void playNote(double frequency);
  void stopNote();
  void dispose();

  static ToneGeneratorService create() {
    throw UnsupportedError(
        'Cannot create ToneGeneratorService on this platform');
  }
}

abstract interface class PracticeAudioOutput {
  bool get supportsPracticeAudio;
  Future<void> playPracticeAudio(PracticeRecording recording,
      {int startSample = 0});
  void stopPracticeAudio();
}

abstract interface class PracticeChordOutput {
  /// Update the sounding pitches. With [attacks], keep the phase of
  /// pitches that are already sounding and have no new attack.
  void playChord(List<double> frequencies, {Set<double>? attacks});
}
