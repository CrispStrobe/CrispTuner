/// Polyphonic note transcription, with **no Flutter dependency at all**.
///
/// The tuner's detector answers one question — what single note is this — and
/// `bench/REPORT.md` spends most of its length establishing that it answers
/// it well. It cannot answer a different one: *which notes*, plural. YIN and
/// MPM are monophonic by construction; on GuitarSet's chordal recordings the
/// shipped pipeline names some sounding string 21% of the time it says
/// anything at all (§6), which is not a defect to fix but the shape of the
/// algorithm.
///
/// This is the other capability, and it is deliberately a separate mode
/// rather than another detector. Spotify's Basic Pitch (Bittner et al.,
/// ICASSP 2022) is a 35.7k-parameter CNN that emits three heads over ~11.6 ms
/// frames: a 264-bin pitch contour, an 88-bin note activation, and an 88-bin
/// onset activation. Measured against GuitarSet by the same rules as
/// everything else (§10):
///
///   * it names notes *better* than YIN — 86% raw pitch accuracy against 72%,
///     with a third of the octave errors;
///   * it cannot measure cents at all — a median error of 27 cents, against
///     YIN's 2.45, because the contour head is a posteriogram on a 33-cent
///     grid. Intonation measurements come from the tuner's pitch detector.
///   * it is effectively causal: frames with 0–99 ms of audio after them
///     score 92.85%, against 94.02% for frames with 1.5 s of padding, so a
///     sliding window can display its newest frame rather than waiting out
///     the model's 2-second input.
///
/// Native platforms only. The inference is pure Dart (`onnx_runtime_dart`),
/// which is what keeps this off the FFI path — but the same measurement that
/// made `fft_real.dart` necessary rules a browser out here: dart2js runs this
/// kind of numeric code tens of times slower, and a 2-second window already
/// costs ~500 ms on a native core.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'tuner_core.dart' show noteNameForMidi;

/// The model's fixed geometry, from the ONNX graph's own shapes.
class BasicPitchGeometry {
  /// The graph's input length, in samples at [sampleRate].
  static const int windowSamples = 43844;

  /// Keep partial windows aligned to their exclusive end sample.
  static Float64List padInput(Float64List samples) {
    if (samples.length == windowSamples) return samples;
    return Float64List(windowSamples)
      ..setRange(windowSamples - samples.length, windowSamples, samples);
  }

  /// The model wants 22.05 kHz; the app captures at 44.1.
  static const int sampleRate = 22050;

  /// Output frames per window, and the hop between them.
  static const int frames = 172;
  static const int frameHop = 256;

  /// The note and onset heads cover the 88 keys of a piano, MIDI 21 (A0) to
  /// 108 (C8).
  static const int noteBins = 88;
  static const int lowestMidi = 21;

  static const int contourBins = 264;

  static double frameSeconds(int frame) => frame * frameHop / sampleRate;
}

/// One note the model believes is sounding.
class TranscribedNote {
  final int midi;

  /// Mean note-head activation over the frames considered, in [0, 1].
  final double strength;

  /// Peak onset activation — high means the note *started* in this window,
  /// which is what distinguishes a new note from one still ringing.
  final double onset;

  /// General MIDI program — which instrument played this note.
  ///
  /// `0`-`127` is a GM program, `128` is percussion, and **`-1` means the
  /// model does not identify an instrument**, which is the case for every
  /// model this app runs except MT3. Deliberately `-1` and not `0`, because
  /// `0` is *Acoustic Grand Piano* and would be indistinguishable from a
  /// real answer.
  ///
  /// Multi-instrument transcription is what earns MT3 its 76.5% note-level
  /// F1 against Basic Pitch's 44.2% (bench/REPORT.md §32), and until
  /// crispasr 0.8.35 the instrument was discarded at the C ABI before any
  /// caller could see it.
  final int program;

  const TranscribedNote(this.midi, this.strength, this.onset,
      {this.program = -1});

  /// Whether this note carries an instrument identification at all.
  bool get hasInstrument => program >= 0;

  String get name => noteNameForMidi(midi);

  /// Equal-tempered frequency at A440, for display next to the tuner's own
  /// reading. Deliberately not offered as a tuning target: the model's pitch
  /// resolution is 33 cents (see the library comment).
  double get nominalFrequency => 440 * math.pow(2, (midi - 69) / 12).toDouble();
}

/// Raw Basic Pitch heads in frame-major order, before note decoding.
typedef BasicPitchActivations = ({
  Float32List note,
  Float32List onset,
  Float32List contour,
});

typedef BasicPitchNoteHeads = ({Float32List note, Float32List onset});

enum BasicPitchOverlapTrimming {
  off(null),
  moderate(.35),
  strong(.50);

  const BasicPitchOverlapTrimming(this.threshold);

  final double? threshold;
}

typedef BasicPitchScoreSettings = ({
  BasicPitchOverlapTrimming overlapTrimming,
  bool assistAttacks,
});

/// What one inference produced.
class TranscriptionResult {
  /// Notes sounding at the end of the window, strongest first.
  final List<TranscribedNote> notes;

  /// How long the inference took. Worth surfacing: on a slow device this is
  /// the whole story of whether the mode is usable.
  final Duration elapsed;

  /// Recognized events with times relative to the start of the input window.
  final List<NoteEvent> events;

  /// Decoder settings used to produce this window's timed events.
  final BasicPitchScoreSettings? basicPitchScoreSettings;

  final BasicPitchActivations? activations;
  final BasicPitchNoteHeads? _noteHeads;

  BasicPitchNoteHeads? get noteHeads => switch (activations) {
        (:final note, :final onset, contour: _) => (note: note, onset: onset),
        null => _noteHeads,
      };

  const TranscriptionResult(this.notes, this.elapsed,
      {this.events = const [],
      this.basicPitchScoreSettings,
      this.activations,
      BasicPitchNoteHeads? noteHeads})
      : _noteHeads = noteHeads;

  static const empty = TranscriptionResult(<TranscribedNote>[], Duration.zero);

  bool get isEmpty => notes.isEmpty;
}

class NoteEvent {
  final double onMs;
  final double offMs;
  final int midi;

  /// Estimated loudness on the MIDI velocity scale.
  final int velocity;

  /// General MIDI program, or -1 when the model does not identify instruments.
  final int program;

  /// Basic Pitch activation at the decoded attack, when the backend exposes it.
  final ({double note, double onset})? attack;

  const NoteEvent(this.onMs, this.offMs, this.midi, this.velocity,
      [this.program = -1, this.attack]);

  bool get isPercussion => program == 128;
}

/// Decimates 44.1 kHz to the 22.05 kHz the model expects.
///
/// Dropping every other sample without filtering would fold everything above
/// 11 kHz back down into the band the model reads. A modest windowed-sinc
/// low-pass first is cheap and keeps that out.
class Halfband {
  final Float64List _taps;
  final Float64List _history;
  int _historyIndex = 0;
  bool _pendingOdd = false;

  Halfband({int taps = 31})
      : _taps = Float64List(taps),
        _history = Float64List(taps) {
    // Windowed sinc at a quarter of the sample rate, Hamming-windowed.
    final centre = (taps - 1) / 2.0;
    double sum = 0;
    for (int i = 0; i < taps; i++) {
      final x = i - centre;
      final sinc = x == 0 ? 0.5 : math.sin(math.pi * x * 0.5) / (math.pi * x);
      final window = 0.54 - 0.46 * math.cos(2 * math.pi * i / (taps - 1));
      _taps[i] = sinc * window;
      sum += _taps[i];
    }
    for (int i = 0; i < taps; i++) {
      _taps[i] /= sum; // unity gain at DC
    }
  }

  /// Filter and decimate by two. Keeps filter state across calls so a
  /// streamed signal has no discontinuity at block boundaries.
  Float64List process(List<double> input) {
    final out = Float64List((input.length + (_pendingOdd ? 1 : 0)) ~/ 2);
    int written = 0;
    for (int i = 0; i < input.length; i++) {
      _history[_historyIndex] = input[i];
      _historyIndex = (_historyIndex + 1) % _history.length;
      _pendingOdd = !_pendingOdd;
      if (!_pendingOdd) {
        double acc = 0;
        int h = _historyIndex;
        for (int t = 0; t < _taps.length; t++) {
          acc += _taps[t] * _history[h];
          h = (h + 1) % _history.length;
        }
        out[written++] = acc;
      }
    }
    return written == out.length
        ? out
        : Float64List.sublistView(out, 0, written);
  }

  void reset() {
    for (int i = 0; i < _history.length; i++) {
      _history[i] = 0;
    }
    _historyIndex = 0;
    _pendingOdd = false;
  }
}

/// Turns the model's three output heads into notes.
///
/// Kept separate from inference so it can be tested without a model: the
/// decoding rules are where the judgement is, and they are the part most
/// likely to be wrong.
class BasicPitchDecoder {
  /// Note-head activation a note must reach to *start* being reported.
  ///
  /// Paired with [sustainThreshold]: this is the high bar, that is the low
  /// one. Measured over all 180 of GuitarSet's chordal recordings
  /// (bench/REPORT.md §18, `bench/bin/hysteresis.dart`):
  ///
  /// | start | sustain | precision | recall | F1 |
  /// | --- | --- | --- | --- | --- |
  /// | 0.4 | 0.4 | 87.3% | 72.6% | 79.2% |
  /// | **0.5** | **0.25** | **87.8%** | **77.8%** | 82.5% |
  /// | 0.5 | 0.2 | 86.0% | 81.1% | **83.5%** |
  /// | 0.4 | 0.2 | 81.9% | 84.5% | 83.2% |
  /// | 0.4 | 0.15 | 77.9% | 88.0% | 82.6% |
  ///
  /// The first row is what shipped before: one threshold, every frame judged
  /// alone. 0.5/0.25 is chosen because it is **strictly better than that on
  /// both axes** — higher precision *and* five points more recall — so
  /// adopting it costs nothing that was previously working.
  ///
  /// 0.5/0.2 takes the best F1, and is a one-line change if you disagree.
  /// It is not the default because a display is not an F1 score: a note
  /// shown that is not being played is a worse error than one missed, since
  /// the player can see what they are holding. That principle is why the
  /// dominating row wins over the maximising one.
  final double noteThreshold;

  /// Activation a note already sounding must stay above to *keep* sounding.
  ///
  /// A single threshold treats every frame independently, so a note whose
  /// activation dips for two frames is reported as having stopped and
  /// started. Real notes do not do that; the activation does. This is the
  /// standard Schmitt-trigger answer — a high bar to start, a lower one to
  /// continue — and it is why §17 found CrispASR recalling eight points more
  /// notes for the same model: it emits segmented note *events*, and an
  /// event spans the dip.
  ///
  /// Defaults to [noteThreshold], which is exactly the old behaviour.
  /// `null` is not accepted: the equality is the point, so that turning
  /// hysteresis off is a value rather than a code path.
  final double sustainThreshold;

  /// Optional higher release threshold when another accepted pitch has
  /// activation at or above [noteThreshold] in the same frame.
  final double? overlapSustainThreshold;

  /// Onset activation above which a note is called newly struck.
  final double onsetThreshold;

  /// Consecutive frames a note must hold before it is reported at all.
  ///
  /// Spotify's own decoder drops notes shorter than
  /// `minimum_note_length_ms = 127.7` — about 11 frames — but it does so
  /// *after* segmenting the whole signal, which a live display cannot do.
  /// This is the causal equivalent: a debounce on the start rather than a
  /// filter on the finished note, trading that many frames of latency
  /// (11 frames is 128 ms) for not showing blips.
  ///
  /// 0 disables it, which is how this shipped through §18.
  final int minNoteFrames;

  /// Minimum length of a decoded timed event, independent of live debounce.
  final int minEventFrames;

  /// Require the onset head to fire before a note may *start*.
  ///
  /// The model emits an onset posteriogram, and this app computed it on
  /// every window while using it only to mark notes as newly struck in the
  /// display. Spotify's decoder gates note creation on it.
  ///
  /// The risk is specific and worth stating: a note already ringing when a
  /// window opens has no onset inside that window, so this can only be safe
  /// while a stream's carry set keeps such notes alive across the boundary.
  final bool requireOnset;

  /// Onset activation required to start a note when [requireOnset] is set.
  /// Repeat detection continues to use [onsetThreshold].
  final double startOnsetThreshold;

  /// Optional lower start threshold when both heads support the same pitch
  /// in the same frame. Overlap trimming still reads the original note head.
  final double? onsetAssistNoteFloor;

  /// Frames before note activation crosses the start threshold in which
  /// an onset can qualify the attack.
  final int onsetLookbackFrames;

  /// How many frames at the end of the window to read. The model is
  /// effectively causal (§10.1), so the newest frames are as good as any —
  /// averaging a handful of them steadies the display without adding lag
  /// worth noticing: 8 frames is 93 ms.
  final int tailFrames;

  /// The default, named so a second backend can describe the same instant.
  /// `CrispAsrBackend` keeps only note events still sounding in this many
  /// frames at the end of its window, so switching runtimes does not shift
  /// when a note appears.
  static const int defaultTailFrames = 8;

  const BasicPitchDecoder({
    this.noteThreshold = 0.5,
    double? sustainThreshold = 0.25,
    this.overlapSustainThreshold,
    this.onsetThreshold = 0.5,
    this.tailFrames = defaultTailFrames,
    this.minNoteFrames = 0,
    this.minEventFrames = 6,
    this.requireOnset = false,
    double? startOnsetThreshold,
    this.onsetAssistNoteFloor,
    this.onsetLookbackFrames = 0,
  })  : sustainThreshold = sustainThreshold ?? noteThreshold,
        startOnsetThreshold = startOnsetThreshold ?? onsetThreshold,
        assert(onsetLookbackFrames >= 0),
        assert(minEventFrames > 0),
        assert(onsetAssistNoteFloor == null ||
            (onsetAssistNoteFloor >= (sustainThreshold ?? noteThreshold) &&
                onsetAssistNoteFloor <= noteThreshold)),
        assert(overlapSustainThreshold == null ||
            (overlapSustainThreshold >= (sustainThreshold ?? noteThreshold) &&
                overlapSustainThreshold <= noteThreshold));

  /// The thresholds with no hysteresis, as this decoder shipped before
  /// [decodeFrames] existed. Kept so the old behaviour stays reachable and
  /// so tests can state the difference rather than assume it.
  static const BasicPitchDecoder stateless =
      BasicPitchDecoder(noteThreshold: 0.4, sustainThreshold: 0.4);

  /// Decode a whole window frame by frame, with hysteresis across frames.
  ///
  /// Returns one set of MIDI numbers per frame. This is the *sequence*
  /// decode — it sees a note's history, which [decode] cannot, because
  /// [decode] answers "what is sounding now" from a tail average and has no
  /// past to consult.
  ///
  /// [carry] is the set sounding at the end of the previous window, so a
  /// streamed sequence of windows decodes as one signal rather than as
  /// independent fragments. Pass null at the start.
  List<Set<int>> decodeFrames(List<double> note,
      {int frames = BasicPitchGeometry.frames,
      Set<int>? carry,
      List<double>? onset}) {
    const bins = BasicPitchGeometry.noteBins;
    final out = <Set<int>>[];
    final sounding = <int>{...?carry};
    // For each bin not yet sounding: how many consecutive frames it has been
    // above [noteThreshold], and whether its onset head fired during that
    // run. Both reset the moment the run breaks.
    final held = List<int>.filled(bins, 0);
    final sawOnset = List<bool>.filled(bins, false);
    final precedingOnset =
        requireOnset && onset != null && onsetLookbackFrames > 0
            ? List<int>.filled(bins, -onsetLookbackFrames - 1)
            : null;
    final overlapThreshold = overlapSustainThreshold;
    final assistFloor = onsetAssistNoteFloor;

    for (int f = 0; f < frames; f++) {
      for (int b = 0; b < bins; b++) {
        final midi = BasicPitchGeometry.lowestMidi + b;
        final a = note[f * bins + b];
        if (precedingOnset != null &&
            onset![f * bins + b] >= startOnsetThreshold) {
          precedingOnset[b] = f;
        }
        if (sounding.contains(midi)) {
          if (a < sustainThreshold) {
            sounding.remove(midi);
            held[b] = 0;
            sawOnset[b] = false;
          }
          continue;
        }
        if (a < noteThreshold &&
            !(assistFloor != null &&
                a >= assistFloor &&
                onset != null &&
                onset[f * bins + b] >= startOnsetThreshold)) {
          held[b] = 0;
          sawOnset[b] = false;
          continue;
        }
        held[b]++;
        if ((onset != null && onset[f * bins + b] >= startOnsetThreshold) ||
            (precedingOnset != null &&
                precedingOnset[b] >= f - onsetLookbackFrames)) {
          sawOnset[b] = true;
        }
        // A rule that cannot be evaluated must not become a rule that always
        // fails: with no onset head supplied, the gate is satisfied rather
        // than silently suppressing every note.
        final onsetOk = !requireOnset || onset == null || sawOnset[b];
        if (held[b] >= minNoteFrames && onsetOk) {
          sounding.add(midi);
        }
      }
      if (overlapThreshold != null &&
          sounding.length > 1 &&
          sounding.any((midi) =>
              note[f * bins + midi - BasicPitchGeometry.lowestMidi] >=
              noteThreshold)) {
        sounding.removeWhere((midi) {
          final bin = midi - BasicPitchGeometry.lowestMidi;
          if (note[f * bins + bin] >= overlapThreshold) return false;
          held[bin] = 0;
          sawOnset[bin] = false;
          return true;
        });
      }
      out.add(Set<int>.of(sounding));
    }
    return out;
  }

  /// [note] and [onset] are `frames × 88`, row-major.
  List<TranscribedNote> decode(Float64List note, Float64List onset,
      {int frames = BasicPitchGeometry.frames}) {
    const bins = BasicPitchGeometry.noteBins;
    final from = math.max(0, frames - tailFrames);
    final count = frames - from;
    if (count <= 0) return const [];

    final found = <TranscribedNote>[];
    for (int b = 0; b < bins; b++) {
      double sum = 0;
      double peakOnset = 0;
      for (int f = from; f < frames; f++) {
        sum += note[f * bins + b];
        final o = onset[f * bins + b];
        if (o > peakOnset) peakOnset = o;
      }
      final strength = sum / count;
      if (strength >= noteThreshold) {
        found.add(TranscribedNote(
            BasicPitchGeometry.lowestMidi + b, strength, peakOnset));
      }
    }
    found.sort((a, b) => b.strength.compareTo(a.strength));
    return found;
  }
}

/// Keeps the hysteresis state that [BasicPitchDecoder.decodeFrames] needs
/// across a stream of windows, and turns each window into "what is sounding
/// now".
///
/// The decoder is deliberately `const` and stateless; a live display is not.
/// This is the small amount of memory between them: the set of notes still
/// sounding at the end of the last window, which is what lets a note survive
/// a dip in activation that happens to straddle a window boundary.
///
/// Why this exists rather than [BasicPitchDecoder.decode]: that method
/// averages the tail of one window and judges each note against a single
/// threshold, so it cannot tell a note that stopped from a note whose
/// activation dipped. Over all 180 chordal recordings the difference is 87.3%
/// / 72.6% against 87.8% / 77.8% — better on both axes (§18).
class LiveNoteTracker {
  final BasicPitchDecoder decoder;

  /// Notes still sounding at the end of the last window.
  Set<int> _carry = <int>{};

  LiveNoteTracker({this.decoder = const BasicPitchDecoder()});

  /// Forget everything. Call when the stream restarts, so a note held when
  /// the user stopped listening does not reappear when they start again.
  void reset() => _carry = <int>{};

  /// One window's three heads in, the notes sounding at its end out.
  ///
  /// A note is reported when it is sounding in **most** of the last
  /// [BasicPitchDecoder.tailFrames] frames rather than merely in the final
  /// one. Hysteresis makes a single frame decisive in a way it was not
  /// before, and one frame is 11.6 ms — short enough that a borderline note
  /// would flicker on and off between windows.
  List<TranscribedNote> track(List<double> note, List<double> onset,
      {int frames = BasicPitchGeometry.frames,
      List<NoteEvent>? events,
      BasicPitchDecoder? eventDecoder}) {
    // The onset head goes in as well as being read for display: with
    // `requireOnset` it decides whether a note may start at all.
    final seq =
        decoder.decodeFrames(note, frames: frames, carry: _carry, onset: onset);
    if (seq.isEmpty) return const [];
    if (events != null) {
      // The windows overlap. A note at the previous window's tail is not
      // evidence that it was already sounding at the new window's start.
      final timedDecoder = eventDecoder ?? decoder;
      final timeline = _carry.isEmpty && identical(timedDecoder, decoder)
          ? seq
          : timedDecoder.decodeFrames(note, frames: frames, onset: onset);
      _collectEvents(timeline, note, onset, events, timedDecoder);
    }
    _carry = seq.last;

    const bins = BasicPitchGeometry.noteBins;
    final from = math.max(0, frames - decoder.tailFrames);
    final tail = frames - from;
    final needed = (tail / 2).ceil();

    final counts = <int, int>{};
    for (int f = from; f < frames; f++) {
      for (final midi in seq[f]) {
        counts[midi] = (counts[midi] ?? 0) + 1;
      }
    }

    final found = <TranscribedNote>[];
    counts.forEach((midi, count) {
      if (count < needed) return;
      final b = midi - BasicPitchGeometry.lowestMidi;
      if (b < 0 || b >= bins) return;
      double sum = 0;
      double peakOnset = 0;
      for (int f = from; f < frames; f++) {
        sum += note[f * bins + b];
        final o = onset[f * bins + b];
        if (o > peakOnset) peakOnset = o;
      }
      found.add(TranscribedNote(midi, sum / tail, peakOnset));
    });
    found.sort((a, b) => b.strength.compareTo(a.strength));
    return found;
  }

  void _collectEvents(List<Set<int>> sequence, List<double> note,
      List<double> onset, List<NoteEvent> events, BasicPitchDecoder decoder) {
    final starts = <int, int>{};
    var previous = <int>{};
    for (var frame = 0; frame <= sequence.length; frame++) {
      final current =
          frame == sequence.length ? const <int>{} : sequence[frame];
      for (final midi in previous) {
        final bin = midi - BasicPitchGeometry.lowestMidi;
        final start = starts[midi]!;
        // A fresh rise in the onset head can retrigger a note whose sustain
        // crosses both attacks. Leave enough space for a single attack peak.
        final retrigger = current.contains(midi) &&
            frame - start >= 8 &&
            onset[frame * BasicPitchGeometry.noteBins + bin] >=
                decoder.onsetThreshold &&
            onset[(frame - 1) * BasicPitchGeometry.noteBins + bin] <
                decoder.onsetThreshold;
        if (current.contains(midi) && !retrigger) continue;
        starts.remove(midi);
        if (frame - start >= decoder.minEventFrames) {
          final strength = note[start * BasicPitchGeometry.noteBins + bin];
          events.add(NoteEvent(
            BasicPitchGeometry.frameSeconds(start) * 1000,
            BasicPitchGeometry.frameSeconds(frame) * 1000,
            midi,
            (strength.clamp(0, 1) * 127).round(),
            -1,
            (
              note: strength,
              onset: onset[start * BasicPitchGeometry.noteBins + bin]
            ),
          ));
        }
      }
      for (final midi in current) {
        starts.putIfAbsent(midi, () => frame);
      }
      previous = current;
    }
  }
}

/// When to run the model, as opposed to how.
///
/// §19 made a window cost 159 ms on Apple Silicon, which at two inferences a
/// second still holds a core busy a third of the time on a device that is
/// not plugged in. Nothing above makes that cheaper; this decides how often
/// it is worth paying at all.
///
/// Kept here, out of the widget, because it is a rule with edge cases worth
/// testing and none of it needs Flutter.
class TranscriptionPacing {
  /// Samples between inferences while the answer is changing.
  final int activeHop;

  /// Samples between inferences once it has stopped changing.
  ///
  /// Bounded rather than open-ended: the only way to learn that something
  /// changed is to look, so this is the longest a newly played note should
  /// ever wait before appearing.
  final int idleHop;

  /// Repeats of the same answer before backing off.
  final int repeatsBeforeIdle;

  /// RMS below which a window is silence and not worth transcribing.
  ///
  /// Deliberately well under a quietly played string: this is for a
  /// microphone in a still room, not for a soft note.
  final double silenceRms;

  const TranscriptionPacing({
    this.activeHop = BasicPitchGeometry.sampleRate ~/ 2,
    this.idleHop = BasicPitchGeometry.sampleRate * 2,
    this.repeatsBeforeIdle = 3,
    this.silenceRms = 0.002,
  });

  int hopFor(int unchangedCount) =>
      unchangedCount >= repeatsBeforeIdle ? idleHop : activeHop;

  bool isSilent(List<double> window) {
    if (window.isEmpty) return true;
    double sum = 0;
    for (int i = 0; i < window.length; i++) {
      sum += window[i] * window[i];
    }
    return math.sqrt(sum / window.length) < silenceRms;
  }

  /// Whether two readings name the same notes.
  ///
  /// Strengths move every frame and are deliberately excluded: the question
  /// is whether the *answer* changed, not whether the activations did.
  static bool sameNotes(List<TranscribedNote> a, List<TranscribedNote> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].midi != b[i].midi) return false;
    }
    return true;
  }
}
