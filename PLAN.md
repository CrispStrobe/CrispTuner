# Flutter Tuner — Audit & Optimization Plan

## Audit Summary

### Bugs Fixed

| # | Issue | Severity | Fix |
|---|-------|----------|-----|
| 1 | `widget_test.dart` referenced non-existent `MyApp` and counter logic | **Critical** | Rewrote with correct `TunerApp` widget tests |
| 2 | `_stopCapture()` was `void` but used `await` internally | **High** | Changed return type to `Future<void>` |
| 3 | `_processAudioData` had empty `catch (e) {}` — silently swallowed pitch detection errors | **High** | Removed async/await pattern; use `.then()` for fire-and-forget pitch detection |
| 4 | `didChangeAppLifecycleState` tried to restart capture using `_isListening` flag which was already set to false by `_stopCapture()` | **High** | Added `_wasListeningBeforePause` flag to track pre-pause state |
| 5 | Timer conflict: `_startCapture` created a periodic 2s timer AND `_updatePitch` replaced it with a one-shot timer on every pitch | **Medium** | Unified into single `_resetSilenceTimer()` method — one-shot timer, reset on each pitch event |
| 6 | `capitalize()` crashed on empty string | **Medium** | Added empty-string guard |
| 7 | Unused import `permission_handler` in mobile service | **Low** | Removed |
| 8 | Empty `catch (e) {}` block in web tone generator dispose | **Low** | Changed to `catch (_)` with comment |

### Performance Fixes

| # | Issue | Impact | Fix |
|---|-------|--------|-----|
| 1 | `FFT(2048)` allocated on every audio callback (~30-60 fps) | **Critical** | Cached as `final FFT _fft` field in `TunerEngine` |
| 2 | `shouldRepaint` always returned `true` on both painters | **High** | Implemented `ListEquality` comparison |
| 3 | Audio callback used growable `<double>[]` list for PCM conversion | **Medium** | Switched to pre-sized `Float64List(sampleCount)` |
| 4 | `_processAudioData` was `async void` (dangerous fire-and-forget) | **Medium** | Made synchronous; pitch detection uses `.then()` |
| 5 | FFT bar count used floating-point division (`fftData.length / 8`) | **Low** | Changed to integer division with guard |
| 6 | No windowing before FFT → spectral leakage | **Medium** | Added Hann window in `TunerEngine.computeFFT()` |
| 7 | FFT `setState` called at audio callback rate (30-60 fps) | **Medium** | Throttled to ~20 fps with frame interval timer |
| 8 | Full FFT spectrum rendered (mostly noise above ~5kHz) | **Low** | Downsampled to first 1/4 of bins (musically useful range) |
| 9 | Raw pitch detection jittered frame-to-frame | **Medium** | Added 5-sample median filter via `TunerEngine.smoothPitch()` |

### Architecture Improvements

| # | Change | Benefit |
|---|--------|---------|
| 1 | Extracted `TunerEngine` class (`lib/tuner_engine.dart`) | Pure Dart, fully testable without widgets. Contains all pitch detection math, note matching, cents calculation, FFT processing, and pitch history |
| 2 | `NoteDetectionResult` value class | Clean API — encapsulates note, pitch, cents, status |
| 3 | `TuningStatus` enum | Replaces magic strings for in-tune/sharp/flat |
| 4 | `_TunerPageState` is now a thin UI shell | Only handles audio service lifecycle and rendering |

### Code Quality Fixes

| # | Issue | Fix |
|---|-------|-----|
| 1 | ~12 `print()` statements in production code | Removed all |
| 2 | 9 uses of deprecated `Color.withOpacity()` | Replaced with `const Color(0xNN...)` or `Color.lerp` |
| 3 | 6 unused dependencies in pubspec.yaml | Removed `flutter_animate`, `glassmorphism`, `cupertino_icons`, `flutter_localizations`, `intl`, `permission_handler` (unused import) |
| 4 | `_instrumentTunings` was private static | Made `instrumentTunings` (public static const) for testability |
| 5 | `flutter analyze` had 6 issues | Fixed all — 0 warnings/errors remain |

### Features Added

| # | Feature | Details |
|---|---------|---------|
| 1 | Ukulele tuning | G4, C4, E4, A4 |
| 2 | Mandolin tuning | G3, D4, A4, E5 |
| 3 | Settings persistence | A4 frequency and instrument saved to SharedPreferences, restored on app start |

---

## Test Coverage

### Unit Tests (`test/tuner_logic_test.dart`) — 50+ tests

- `StringExtension.capitalize` — lowercase, uppercase, single char, empty
- `Instrument` enum — count, completeness
- `TunerEngine` construction — defaults, custom A4, history init
- Instrument tunings — all 6 instruments, note count, note values, noteOffset coverage
- `currentTuningStrings` — default and after instrument change
- Standard pitch calculation — A4, A3, A5, E2, C4, recalculation on A4 change, getFrequencyForNote
- `computeCents` — exact, sharp, flat, octave, small deviations, edge cases
- `detectNote` — in tune, sharp, flat, E2, zero pitch, negative pitch, lastResult, pitch history
- `NoteDetectionResult` — displayNote, statusText for all statuses, isEmpty
- `smoothPitch` — initial buffer, median calculation, spike filtering
- `pcmToFloat` — silence, max positive, negative, empty
- `computeFFT` — short input, valid input, peak bin for 440Hz sine, fftMagnitudes property
- `stripOctave` — normal, sharp, no octave
- `reset` — clears lastResult, fftMagnitudes, pitch history
- Note offset map — A4=0, consecutive, chromatic completeness

### Widget Tests (`test/widget_test.dart`) — 14 tests

- App renders with title, dark theme
- Initial state: Start Tuning, mic button, 0.00 Hz, A4 label
- Visualization labels: Pitch History, Frequency Spectrum
- Guitar string indicators rendered by default
- Instrument dropdown shows Guitar
- 6 play buttons for guitar strings
- Slider, CustomPaint, ElevatedButton present
- FFTPainter.shouldRepaint — identical vs different data
- PitchHistoryPainter.shouldRepaint — identical vs different data

---

## Remaining Optimization Opportunities (completed)

### Priority 1 — Architecture

- [x] **State management**: `TunerEngine` extends `ChangeNotifier`; UI uses `ListenableBuilder` — engine fully decoupled from widget lifecycle
- [x] **Abstract platform services**: Mobile and web `AudioService`/`ToneGeneratorService` now `implements` the abstract stub interface

### Priority 2 — Audio Processing

- [x] **Web: Replace `ScriptProcessorNode`**: Migrated to `AudioWorkletNode` with `ScriptProcessorNode` fallback for older browsers. Added `web/pcm_processor.js` worklet.

### Priority 3 — UI/UX

- [x] **Responsive layout**: Added `LayoutBuilder` with 600px breakpoint — two-column layout for tablet/desktop, single-column for phone
- [x] **Accessibility**: Added `Semantics` widgets to note display (live region), tuning meter, string play buttons, mic button, visualizations, and A4 slider
- [x] **Animated note transitions**: Wrapped note display in `AnimatedSwitcher` with fade transition

### Priority 4 — Testing

- [x] **Integration tests**: `test/integration_test.dart` — PCM→float→FFT pipeline, sequential detections, instrument switching, median filter + detection
- [x] **Golden tests**: `test/golden_painter_test.dart` — FFTPainter (peak, empty, uniform) and PitchHistoryPainter (sine, flat, single-point)
- [x] **Platform-specific tests**: `test/platform_service_test.dart` — stub interface contract, UnsupportedError on create(), conditional import compilation check

### Priority 5 — Build & Deploy

- [x] **CI pipeline**: `.github/workflows/ci.yml` — analyze, test, build-android, build-web jobs with Flutter stable + caching
- [x] **Web PWA optimization**: Updated manifest.json (proper name, description, categories), improved index.html (viewport, iOS meta tags, offline fallback page with timeout)
- [ ] **App size audit**: Run `flutter build --analyze-size` (one-time manual step)

---

## Execution Status

- [x] Fix all critical bugs (8 fixed)
- [x] Extract `TunerEngine` from monolithic widget (architecture refactor)
- [x] Add audio processing improvements (Hann window, median filter, FFT throttle, bin downsampling)
- [x] Fix performance hotspots (FFT caching, shouldRepaint, typed arrays)
- [x] Remove print statements and deprecated API usage
- [x] Remove unused dependencies (6 removed)
- [x] Add ukulele and mandolin tunings
- [x] Add SharedPreferences persistence
- [x] Write unit tests (50+ tests)
- [x] Write widget tests (14 tests)
- [x] Pass `flutter analyze` with 0 warnings/errors
- [x] Remaining items in Priority 1-5 above (all completed)

---

# Practice Studio roadmap (CT-00–CT-14)

Added 2026-12-13. This is the forward roadmap; the audit above records
earlier work. The product becomes a tuner **and** an offline instrument
practice assistant, initially for solo cello, without regressing the existing
tuner or live sounding-note display. Use the existing Flutter app and
Flutter-free Dart core; do not make a native library or model download a
prerequisite for monophonic practice.

## Evidence and design decisions

- The app already ships FFT-YIN (default), MPM, SWIPE′, greedy pYIN with a
  note-state HMM, overlap-correlation refinement, historical temperaments
  and Basic Pitch; optional CrispASR supplies five transcription backends.
  See [bench/REPORT.md](bench/REPORT.md), especially §§11, 13.1, 27,
  32, 37.3, 38 and 39. The README's old package-level YIN description
  is not the current implementation.
- On the selected steady MUSERC cello takes with reliable labels the
  historical YIN pipeline names 100% of reported notes, with 99.7% frame
  coverage, zero octave errors and 0.44-cent p90 needle jitter. These are
  **not** independent absolute-F0 accuracy results. MUSERC covers few
  pitches and two performers; its sensor calibration residuals (6.2 and
  12.1 cents) cannot establish sub-five-cent measurement accuracy.
- On GuitarSet held notes, overlap refinement reduced median absolute
  error from 2.45 to 2.05 cents, p90 from 7.70 to 6.45; the streaming
  pYIN note-state option improved held-note accuracy to 89.2% but delayed
  the first correct reading and did not improve every metric. Keep refined
  YIN as the tuner default. The five-frame median costs ~9% of cello
  vibrato excursion and ~32 ms relative tracking delay in the historical
  benchmark; retain an unsmoothed refined contour for analysis.
- Do not use quantized note output as a measured frequency: nominal-note
  references can make quantized output appear artificially perfect.
  Separate pitch measurement uncertainty, actual played pitch, nearest
  note, expected score note, and intonation relative to that expected
  target. Never snap a wrong performance to its expected note.
- The current TranscriptionResult describes only the notes sounding near
  the end of a window; its onset field is activation, not time.
  CrispASR NoteEvent has relative onset/offset times, but notesInTail()
  discards them. Adaptive live inference intervals and dropped busy
  windows are appropriate for the display, not an archival event stream.
- Use three modes: instant tuner (unchanged), live sounding-note display
  (unchanged), and opt-in Practice Studio (free playing or reference score).
  Practice analysis must run locally. Store derived data locally only
  with consent; optional raw-audio recording must be explicit, bounded,
  deletable, and documented in privacy text before release. No analytics.
- Keep production code and model weights commercially usable under
  MIT/BSD/Apache-2.0 or another explicitly approved permissive license.
  Audit code, exact weights, upstream notices and dataset usage separately;
  research-only/NC inputs must not enter the shipped path. SwiftF0 is an
  experiment, not a dependency, until weight rights and runtime parity
  are established. Prefer the existing pure-Dart ONNX runtime first.
- Keep measurement time (sample indices and actual capture rate) distinct
  from callback wall time and UI display time. Separate causal feedback
  from retrospective, optionally noncausal analysis. Make discontinuities,
  missing evidence and uncertain notes explicit. Do not silently drop
  audio or fabricate timestamps. Preserve pitch across temperament choices;
  assess against calibrated A4, temperament, or open-string/interval
  targets selected by the player. Begin with equal temperament.

## Roadmap and acceptance

Status legend: [ ] planned; [~] in progress or partial; [x] implemented and
verified within stated scope. Physical-device and hosted CI evidence are
tracked separately. All targets below are proposed acceptance gates, not
current measured performance.

| ID | Status | Deliverable / acceptance |
|---|---|---|
| CT-00a | [~] | Audio clock: expose actual capture sample rate; use it for pitch, FFT and resampling; request unprocessed music input on web and native where supported. Verify 44.1/48 kHz, no semitone-scale frequency bias. |
| CT-00b | [~] | Exact sample-hop scheduler and capture/model session isolation implemented; callback partition, cancellation, restart, device replacement and stale-result regressions verified locally. Explicit discontinuity/tail coverage and arbitrary PCM byte alignment remain open; see evidence below. |
| CT-00c | [~] | Band-limited resampling to model rates with streaming continuity, anti-alias and duration/clock tests. |
| CT-01 | [ ] | Flutter-free timestamped PitchFrame stream: sample index/rate, raw and refined Hz, voicing, confidence, RMS; retain rejected frames and separate display smoothing. Bounded storage and tests. |
| CT-02 | [ ] | Monophonic note-event segmentation with pYIN/HMM and refined YIN; continuous pitch contour, explicit rest states, uncertain passages, retrospective boundary correction. |
| CT-03 | [ ] | Bow attack and repeated-note segmentation: adaptive spectral flux/energy and periodicity, legato vs rearticulation; compare Basic Pitch onset head as optional evidence. |
| CT-04 | [ ] | Local practice-session lifecycle, start/stop/pause, cancel, replay and optional opt-in audio recording; bounded queues, session identity and privacy review. |
| CT-05 | [ ] | Per-note intonation center, robust spread, drift, stable-pitch time, proportion in tolerance, vibrato rate/width where identifiable. Distinguish pitch deviation from model uncertainty; configurable targets. |
| CT-06 | [ ] | Responsive live/post-session piano roll, cents coloring plus accessible textual labels, detail contour and playback cursor; EN/DE. |
| CT-07 | [ ] | SwiftF0 experiment (exact version/license audit; runtime compatibility, fixed hop, latency, confidence calibration, comparison against existing DSP); optional CREPE Full/FCPE research arms. Ship only a measured improvement. |
| CT-08 | [ ] | Preserve full Basic Pitch/CrispASR timed events and activation evidence; sample-clock window stitching/deduplication, final flush and coverage accounting; optional MT3 for polyphony. |
| CT-09 | [ ] | MIDI and MusicXML import/export; detailed JSON and CSV for continuous measurements. Explicit MIDI quantization/pitch-bend semantics, round-trip fixtures and safe parser bounds. |
| CT-10 | [ ] | Free transcription to staff notation: meter, tempo, key, rhythm quantization, rests, ties, bass/tenor clefs and manual editing; lossless original timing retained. |
| CT-11 | [ ] | Reference score alignment: monotonic DP with insertions, deletions, substitutions and tempo drift; wrong-note vs intonation vs rhythmic grading, no score-induced pitch bias. |
| CT-12 | [ ] | Algorithmically generated cello open strings, first-position scales, intervals, string crossings, repeated bows and sustained-note exercises; extend to other instruments. |
| CT-13 | [ ] | Opt-in local history and progress, per-note trends, deletion/export; no cloud dependency. |
| CT-14 | [ ] | Comparative qualification: native/web, physical mobile/desktop microphones, beginner and advanced performers, accessibility, CPU/memory, latency and license notices. |

### Evaluation plan

Reuse bench/bin/cello.dart, cello_vibrato.dart, precision.dart,
bench/lib/cello_sensor.dart, note_metrics.dart, note_state_hmm.dart,
and existing GuitarSet, MUSERC and MusicNet comparisons. Add synthetic
known-F0 cello-like signals and independently measured real recordings
(including C2/G2; quiet/strong bowing, repeated notes, slides, vibrato,
missing fundamentals, room noise, clipping, varied instruments/mics).
Split by performer rather than sorted-file prefix; keep recordings and
restricted data outside the repository. Measure steady vs attack separately,
report coverage, false alarms, gross/octave errors and confidence; report
both note-only F1 and onset+offset F1, timing and pitch errors on matched
notes, as well as end-to-end live latency and real-time cost. Include
baseline runs to protect existing tuner behavior.

Initial targets: synthetic clean median error ≤1 cent; independently
referenced sustained median ≤3 cents and p95 ≤10 cents; octave errors
≤0.5%; monophonic exercise note F1 ≥95% (50 ms onset / 50 cents,
also report offsets); median onset error ≤30 ms; repeated-note recall
≥95% with precision reported; live feedback p95 ≤120 ms (measure on
physical target hardware); correct pitch and duration at 44.1/48 kHz.
Do not declare these met on nominal label frequencies, simulator timing,
or a subset of a single performer. Adjust operating points only with
published evidence.

### Implementation sequence

Start CT-00 before adding any model or new UI. A 48 kHz browser stream
interpreted at 44.1 kHz would report 440 Hz as 404.25 Hz (~−147 cents).
Inspect and verify the actual capture clock, then decouple analysis from
callback sizes. Build CT-01–CT-06 as an independently useful pure-Dart
monophonic practice path; complete the exercise/score workflow
(CT-09–CT-12) before spending effort on optional models, except small
benchmark experiments. Preserve existing tuning/transcription behavior.
Update this table with exact evidence and links when each slice lands;
update README and privacy policy as functionality changes.

### CT-00 first implementation slice

- Request and verify the canonical 44.1 kHz Web Audio context before PCM
  callbacks. On 48 kHz hardware Web Audio performs the rate conversion;
  if the context cannot supply 44.1 kHz, reject startup instead of reporting
  incorrect pitches. Native capture requests the same PCM output contract.
  Request disabled speech processing on both platforms. This does not yet
  establish native hardware behavior or physical browser compatibility.
- SampleWindowScheduler provides exclusive sample indices and exact hops
  independent of callback partition; the tuner now uses it, and all initial
  capture blocks reach the transcription buffer. Reset the pitch scheduler,
  detector and decimator at capture boundaries. Async session guards are
  implemented in the continuation below. Full transcription event clocks
  and final flush remain open.
- Halfband retains decimation phase across odd-length callbacks. A general
  rate converter and replacing the remaining linear resampling are still
  open. Regression tests cover rate-contract rejection, chunk partitions,
  reset, and odd halfband input. Hosted CI and physical-device verification
  are pending; no milestone marked complete.

### CT-00 continuation: capture and model session isolation

Implemented in [PR #49](https://github.com/CrispStrobe/CrispTuner/pull/49),
2026-12-13:

- Flutter-free `CaptureSession` serializes permission, microphone startup,
  device validation, stop and disposal. Each request owns a generation;
  cancellation rejects old callbacks before asynchronous platform cleanup.
  Accept initial audio during startup, clean a partially opened microphone
  on failure, and retry failed cleanup before opening another stream.
- A pending start is cancellable from the microphone button. Pause/resume
  includes starts still awaiting permission or platform startup. Validate
  a selected device after permission; if it vanished, use the default input.
  Stop and failed startup clear pitch, FFT, sample windows and live note data.
  Long status messages wrap within the available width.
- Flutter-free `TranscriptionSession` serializes backend ownership and
  retains the user's mode selection across capture stops. A backend runs
  only when mode and capture are requested. Capture restart resets its note
  tracker through stop/start. Late success and error callbacks cannot update
  or disable another capture/model, and disabling during model startup is
  respected. Page disposal now releases model workers as well as audio.
- Fix the missing `SampleWindowScheduler` export used by the app. No new
  runtime/model dependency, recording, storage or network behavior is added.

Regression evidence:

- `test/audio_clock_test.dart`: 4 tests for rate rejection, exact sample
  windows, reset and streaming halfband phase.
- `test/capture_session_test.dart`: 14 tests covering delayed permission,
  startup, device enumeration and stop; stale callbacks; first audio;
  failure recovery; device fallback; disposal ordering.
- `test/transcription_session_test.dart`: 17 tests covering delayed startup,
  capture restart, backend replacement, current/stale inference failures,
  busy inference, shutdown failures and disposal.
- `test/session_lifecycle_ui_test.dart`: 7 tests through the running Flutter
  app, including stop during permission, pause during startup, stale model
  success/error after restart, disable during startup, failed-start pitch
  reset and disposal with pending startup.

Local qualification completed with Flutter 3.47.4 / Dart 3.13.3:

| Check | Result and scope |
|---|---|
| Flutter analysis | Passed; final `dart analyze lib test` reports no issues. |
| `flutter test --no-pub -x golden -x preview` | 310 passed, 2 skipped. The skips require `CRISPTUNER_CRISPASR_LIB` for native model integration; macOS goldens are a separate hosted gate. |
| `flutter build web --no-pub --release` | Passed for the default JavaScript release. Flutter WebAssembly and optional CrispASR WASM asset packaging are not qualified by this build. |
| Benchmark copy synchronization | Passed, no drift from the app's Flutter-free core. |
| Benchmark analysis and unit suite (Dart 3.14.3) | No analyzer issues; 30 tests passed. |

The hosted CI matrix remains pending; these are local verification results,
not evidence of completed platform builds or physical microphone acceptance.

CT-00 remains partial: the native output clock is requested rather than
independently observed; physical 44.1/48 kHz capture is unqualified; the
general streaming band-limited converter, explicit discontinuity/tail
accounting and PCM byte-boundary handling are still open. Full timed events
and final archival flushing belong to CT-08. CT-01 has not started yet.
