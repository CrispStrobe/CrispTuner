// SPDX-License-Identifier: MPL-2.0
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'metronome_audio.dart';

class Metronome extends ChangeNotifier {
  Metronome({
    this.output,
    this.claimAudio,
    int Function()? nowMicros,
  }) : _readClock = nowMicros;

  static const minBpm = 30;
  static const maxBpm = 300;
  static const maxBeats = 16;
  static const _minuteMicros = 60 * Duration.microsecondsPerSecond;

  final MetronomeOutput? output;
  final VoidCallback? claimAudio;
  final int Function()? _readClock;
  final _clock = Stopwatch()..start();
  final _tapIntervals = <int>[];
  final _accents = <int>{0};
  Timer? _timer;
  int? _lastTap;
  int _origin = 0;
  int _pulse = 0;
  int _bpm = 100;
  int _beats = 4;
  int _subdivisions = 1;
  bool _sound = true;
  bool _running = false;

  int get bpm => _bpm;
  int get beats => _beats;
  int get subdivisions => _subdivisions;
  bool get running => _running;
  bool get canPlaySound => output?.supportsMetronomeAudio == true;
  bool get sound => _sound && canPlaySound;
  int get beat => (_pulse ~/ _subdivisions) % _beats;
  int get subdivision => _pulse % _subdivisions;
  bool accented(int beat) => _accents.contains(beat);
  int get _now => _readClock?.call() ?? _clock.elapsedMicroseconds;
  double get _period => _minuteMicros / (_bpm * _subdivisions);

  void start() {
    if (_running) return;
    if (sound) claimAudio?.call();
    _running = true;
    _restart();
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    output?.stopMetronomeClicks();
    notifyListeners();
  }

  void setBpm(int value) {
    final bpm = value.clamp(minBpm, maxBpm);
    if (_bpm == bpm) return;
    _bpm = bpm;
    _restart();
  }

  void setBeats(int value) {
    final beats = value.clamp(1, maxBeats);
    if (_beats == beats) return;
    _beats = beats;
    _accents.removeWhere((beat) => beat >= beats);
    _restart();
  }

  void setSubdivisions(int value) {
    final subdivisions = value.clamp(1, 4);
    if (_subdivisions == subdivisions) return;
    _subdivisions = subdivisions;
    _restart();
  }

  void toggleAccent(int beat) {
    if (!_accents.add(beat)) _accents.remove(beat);
    notifyListeners();
  }

  void setSound(bool enabled) {
    if (_sound == enabled) return;
    if (enabled && _running && canPlaySound) claimAudio?.call();
    _sound = enabled;
    if (!enabled) output?.stopMetronomeClicks();
    notifyListeners();
  }

  void tapTempo() {
    final now = _now;
    final previous = _lastTap;
    _lastTap = now;
    if (previous == null || now - previous > _minuteMicros ~/ minBpm) {
      _tapIntervals.clear();
      return;
    }
    final interval = now - previous;
    if (interval < _minuteMicros ~/ maxBpm) {
      _lastTap = previous;
      return;
    }
    if (_tapIntervals.length == 4) _tapIntervals.removeAt(0);
    _tapIntervals.add(interval);
    final total = _tapIntervals.fold(0, (sum, time) => sum + time);
    setBpm((_minuteMicros * _tapIntervals.length / total).round());
  }

  void _restart() {
    _timer?.cancel();
    _pulse = 0;
    _origin = _now;
    if (_running) {
      _tick(0);
    } else {
      notifyListeners();
    }
  }

  void _tick(int scheduledPulse) {
    // Keep an absolute beat clock and skip pulses missed during a stall.
    final elapsed = _now - _origin;
    _pulse = math.max(scheduledPulse, (elapsed / _period).floor());
    if (sound) {
      output?.playMetronomeClick(subdivision != 0
          ? MetronomeClick.subdivision
          : accented(beat)
              ? MetronomeClick.accent
              : MetronomeClick.beat);
    }
    final next = _pulse + 1;
    final delay = math.max(1, (_period * next).round() - (_now - _origin));
    _timer = Timer(Duration(microseconds: delay), () => _tick(next));
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    output?.stopMetronomeClicks();
    super.dispose();
  }
}
