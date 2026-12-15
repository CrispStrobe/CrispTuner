import 'dart:math' as math;

import 'bow_attack.dart';
import 'pitch_frame.dart';

enum SoloSpanKind { note, rest, uncertain }

typedef _State = ({SoloSpanKind kind, int? midi});

/// A half-open interval on the capture sample clock.
class SoloSpan {
  final SoloSpanKind kind;
  final int? midi;
  final int start;
  final int end;

  const SoloSpan._(this.kind, this.midi, this.start, this.end);

  _State get _state => (kind: kind, midi: midi);

  SoloSpan _endingAt(int sample) => SoloSpan._(kind, midi, start, sample);
}

typedef SoloUpdate = ({SoloSpan? completed, SoloSpan? active});

/// Segments a stream of refined YIN or pYIN/HMM frames independently of the
/// tuner needle. Short disagreements are held until there is enough evidence
/// for a new state, then boundaries are placed between the original frames.
class MonophonicTranscription {
  MonophonicTranscription({required this.hopSamples}) : assert(hopSamples > 0);

  static const id = 'monophonic';
  static const hummingId = 'humming';
  static const minProbability = 0.8;
  static const _rest = (kind: SoloSpanKind.rest, midi: null);
  static const _uncertain = (kind: SoloSpanKind.uncertain, midi: null);

  final int hopSamples;
  SoloSpan? _active;
  _State? _candidate;
  int _candidateStart = 0;
  int _candidateFrames = 0;
  int? _previousCenter;
  int _observedEnd = 0;
  double _peak = 0;
  double? _valley;
  int _dipSample = 0;
  bool _previousWasQuiet = false;
  int? _attackAfterSilence;
  int? _repeatStart;
  final _bowAttack = BowAttackDetector();

  void clear() {
    _active = null;
    _candidate = null;
    _candidateFrames = 0;
    _previousCenter = null;
    _observedEnd = 0;
    _peak = 0;
    _valley = null;
    _previousWasQuiet = false;
    _attackAfterSilence = null;
    _repeatStart = null;
    _bowAttack.clear();
  }

  /// [midi] is the nearest note on the configured tuning grid. The original
  /// frequencies and confidence stay in [frame], including on rejected bins.
  SoloUpdate track(PitchFrame frame, List<double> window, int? midi,
      {bool humming = false, double? cents}) {
    final center = (frame.startSample + frame.endSample) ~/ 2;
    final left = ((_previousCenter ?? center - hopSamples) + center) ~/ 2;
    _previousCenter = center;
    _observedEnd = math.min(center + (hopSamples + 1) ~/ 2, frame.endSample);

    // One hop centered in the analysis window preserves articulation dips
    // that the full pitch window can smooth over.
    final power = centeredHopPower(window, hopSamples);
    final quiet =
        power < (humming ? practiceSilencePower / 4 : practiceSilencePower);
    if (quiet) {
      _bowAttack.clear();
      _attackAfterSilence = null;
    } else if (_previousWasQuiet) {
      _attackAfterSilence = left;
    }
    _previousWasQuiet = quiet;
    final attack =
        !humming && !quiet && _bowAttack.observe(frame, window, power);
    final active = _active;
    final heldMidi = active?.midi;
    if (humming && midi != null && heldMidi != null && cents != null) {
      final step = midi - heldMidi;
      // Require a little more distance from a semitone boundary before
      // switching notes. This keeps small slides from creating extra notes.
      if (step.abs() == 1 && cents * step < -35) midi = heldMidi;
    }
    final _State state = quiet
        ? _rest
        : frame.voiced &&
                frame.confidence >= minProbability &&
                frame.refinedHz != null &&
                midi != null
            ? (kind: SoloSpanKind.note, midi: midi)
            : _uncertain;

    final repeatStart = _repeatStart;
    _repeatStart = null;
    if (left - _dipSample > frame.sampleRate * 0.15) _valley = null;
    if (active == null || state != active._state) {
      if (active?.kind == SoloSpanKind.note &&
          state.kind != SoloSpanKind.note) {
        // A brief loss of voicing can contain the deepest part of a bow dip.
        _observeDip(left, power);
      }
      final sameGap = active?.kind == SoloSpanKind.note &&
          _candidate != null &&
          _candidate!.kind != SoloSpanKind.note &&
          state.kind != SoloSpanKind.note;
      if (_candidate == state || sameGap) {
        _candidateFrames++;
        if (state.kind == SoloSpanKind.uncertain) _candidate = state;
      } else {
        _candidate = state;
        // The center window may still report the old pitch on the attack.
        // When the next pitch is confirmed, give it that attack time.
        _candidateStart =
            state.kind == SoloSpanKind.note ? repeatStart ?? left : left;
        _candidateFrames = 1;
      }
      final requiredFrames = state.kind == SoloSpanKind.note
          ? (humming ? 3 : 2)
          : active?.kind == SoloSpanKind.note
              ? 3
              : 1;
      if (_candidateFrames >= requiredFrames) {
        final attackStart = _attackAfterSilence;
        // A quiet-to-audible onset can precede a confident pitch by several
        // frames. Backdate within the still-open gap, with bounded lookback.
        final boundary = state.kind == SoloSpanKind.note &&
                active != null &&
                active.kind != SoloSpanKind.note &&
                attackStart != null &&
                _candidateStart - attackStart <= frame.sampleRate * 0.15
            ? math.max(active.start, attackStart)
            : _candidateStart;
        return _transition(_candidate!, boundary, power);
      }
      return (completed: null, active: active);
    }

    _candidate = null;
    _candidateFrames = 0;
    if (state.kind == SoloSpanKind.note) {
      if (repeatStart != null) {
        return _transition(state, repeatStart, power);
      }
      final valley = _valley;
      final rebound = valley != null && power >= valley * 4;
      if ((attack || rebound) &&
          left - active.start >= frame.sampleRate ~/ 10) {
        // A pitch change can create a transient before its new pitch is
        // confirmed. Wait one hop before splitting the old note.
        _repeatStart = left;
      }
      _observeDip(left, power);
      _peak = math.max(power, _peak * 0.95);
    }
    _active = active._endingAt(_observedEnd);
    return (completed: null, active: _active);
  }

  void _observeDip(int sample, double power) {
    final valley = _valley;
    if (power <= _peak / 4 && (valley == null || power < valley)) {
      _valley = power;
      _dipSample = sample;
    }
  }

  SoloUpdate _transition(_State state, int boundary, double power) {
    final active = _active;
    final completed = active != null && active.start < boundary
        ? active._endingAt(boundary)
        : null;
    _active = SoloSpan._(state.kind, state.midi, boundary, _observedEnd);
    _candidate = null;
    _candidateFrames = 0;
    _peak = power;
    _valley = null;
    return (completed: completed, active: _active);
  }

  /// Close only the observed portion of the take. An unresolved final pitch
  /// change remains uncertain rather than becoming an extra note.
  List<SoloSpan> finish() {
    final active = _active;
    final candidate = _candidate;
    final result = [
      if (active != null)
        active._endingAt(candidate == null ? _observedEnd : _candidateStart),
      if (candidate != null)
        SoloSpan._(
          candidate.kind == SoloSpanKind.rest
              ? SoloSpanKind.rest
              : SoloSpanKind.uncertain,
          null,
          _candidateStart,
          _observedEnd,
        ),
    ];
    clear();
    return result;
  }
}
