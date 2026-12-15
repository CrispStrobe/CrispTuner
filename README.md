# CrispTuner 🎸

A precise chromatic instrument tuner built with Flutter — real-time pitch
detection, alternate and custom tunings, historical temperaments, frequency
analysis and reference tone generation, on iOS, macOS, Android, Windows, Linux
and the web.

## Features

- **Eleven instruments** — guitar, 7-string guitar, bass, 5-string bass,
  ukulele, banjo, mandolin, violin, viola, cello, double bass.
- **Over thirty tunings** — Drop D/C/A, DADGAD, Open G/D/E/C, half and whole
  step down, low-G and baritone ukulele, banjo double C, cello and double-bass
  solo tunings — plus a **custom tuning** of up to twelve strings, edited a
  semitone at a time and saved.
- **Six historical temperaments** — equal, Pythagorean, quarter-comma
  meantone, Werckmeister III, Kirnberger III, Vallotti — in any key, with a
  live readout of how far the current note sits from equal temperament.
- **Real-time pitch detection** — FFT-YIN by default, with MPM, SWIPE′ and
  pYIN note-state alternatives, period refinement and a 5-sample median filter.
- **Tuning meter** — shows the measured deviation and a green in-tune range
  of ±2, ±5 (default), or ±10 cents.
- **Note transcription** — review recent notes as they are recognized, or
  stop listening and switch to **Score** for staff notation of the take.
  Isolated notes with a reliable pitch reading are colour-coded against
  your tuning target, with optional signed cents.
- **Live visualisations** — pitch-history graph and frequency spectrum.
- **Reference tones** — phase-continuous sine waves for every string of the
  selected tuning, at the calibrated pitch *and* temperament.
- **Adjustable concert pitch** — 415–465 Hz.
- **Microphone selection** when more than one input is available.
- **Accessible** — VoiceOver labels throughout; the detected note is a live
  region.
- **Light and dark themes**, English and German.

### Two things worth knowing about the maths

**Temperaments are derived, not copied.** Each one is defined by the sizes of
the twelve fifths around the circle (`lib/temperament.dart`), and the cent
deviations fall out of that. Published tables for these temperaments disagree
in the last decimal and sometimes in which note is taken as zero; deriving them
means the result can be checked against a textbook, which
`test/temperament_test.dart` does. Every temperament is then anchored so **A is
exactly the concert pitch you set**, in every key.

**Notes are found logarithmically.** The nearest note comes from the pitch's
position on a log scale, not from scanning for the smallest linear frequency
difference. The boundary between two semitones is their geometric mean, not
their arithmetic one — between A4 and A♯4 the two differ by 0.19 Hz, and a
linear search hands that whole band to the lower note.

## Privacy

The app collects nothing. Audio is analysed on-device in real time. The app
sends no audio. You can choose to keep up to 120 seconds of the next take
in memory for replay. The current take also keeps recognized notes and pitch
measurements in memory. Discarding or replacing the take clears them. **Save to practice history** explicitly saves a local
summary of recognized pitches and intonation. History summaries can be exported
or deleted. There are no accounts, analytics, ads or tracking. Settings are
saved locally. The one network request the app can make is
downloading an optional transcription model from Hugging Face, after you choose
one and confirm.

Policy: [`web/privacy.html`](web/privacy.html) → https://crisptuner.vercel.app/privacy.html

## Technical stack

| Piece | Package |
|---|---|
| Pitch detection | Pure-Dart FFT-YIN / MPM / SWIPE′ / pYIN, 4096-sample window |
| FFT / spectrum | `fftea` |
| Microphone capture (mobile/desktop) | `record` |
| Reference tone output | `flutter_pcm_sound` |
| Web audio | `AudioWorkletNode`, with a `ScriptProcessorNode` fallback |
| Settings | `shared_preferences` |

### Architecture

`lib/tuner_core.dart` holds the maths — note naming, cents, the tempered
nearest-note search, the median filter and the rolling sample window — and
imports **no Flutter whatsoever**, so it runs under a plain `dart run`.
`lib/temperament.dart` and `lib/tunings.dart` are likewise Flutter-free.
`TunerEngine` (`lib/tuner_engine.dart`) adds the mutable state and extends
`ChangeNotifier`, so the UI in `lib/main.dart` is a thin shell driven by a
`ListenableBuilder`. Platform audio lives behind an abstract interface
(`audio_service_stub.dart`) with conditional imports selecting the mobile or web
implementation.

Audio pipeline: PCM16 @ 44.1 kHz → `Float64List` → a 4096-sample
`SampleWindowScheduler` with exact 1024-sample hops → the selected detector →
period refinement → median filter → nearest-note match against the tempered
targets → cents. Frames and sample indices are independent of callback
partition, and transcription receives the first audio block too. In parallel,
a Hann-windowed 2048-point FFT over the most recent samples feeds the spectrum
display, throttled to ~20 fps. Capture joins PCM samples split across callbacks.
The browser prefers a 44.1 kHz AudioContext and converts other context rates
before analysis. Both capture implementations request disabled speech
processing. CrispASR uses band-limited conversion for 16 kHz models.
Native delivered-rate and physical-device qualification remain open.

`CaptureSession` and `TranscriptionSession` own asynchronous microphone and
model lifecycles without a Flutter dependency. Stopping, pausing, replacing a
backend or disposing the page invalidates old callbacks immediately, while
platform cleanup and startup run in order. The microphone button can cancel a
pending permission/start request. An unplugged selected microphone falls back
to the default input. The chord-mode selection survives capture stops, but its
worker runs only while capture is requested; restarting resets the worker's
note history. This remains a live display, without an archival event stream or
recording.

## Running locally

```bash
flutter pub get
flutter run -d macos      # or ios / android / chrome
```

If CocoaPods fails with a missing `nkf` gem, a stale `GEM_HOME`/`GEM_PATH` from
a Ruby version manager is shadowing Homebrew's Ruby. Clear them:

```bash
env -u GEM_HOME -u GEM_PATH -u RUBYOPT flutter run -d macos
```

### Transcription methods

Choose a method in Settings, then enable **Recognize notes**. **Solo
instrument** uses the tuner's selected pitch detector to track one note at a
time, including repeated attacks separated by a dip in level. It needs no
download and is the browser default. **Basic Pitch (built-in)** ships with the
app and is the default on native platforms. It recognizes overlapping notes.

The score uses the timestamps and MIDI pitches from the selected method.
Choose the original playing tempo for the 4/4 sixteenth-note rhythm grid.
The score uses approximate rhythms and presents overlapping notes on one staff.
Tap a note in **Score** or **Recent notes** to see its tuning target, measured
deviation, spread and time within tolerance. Enable **Show cents** to label
the staff. Score rendering uses [crisp_notation](https://pub.dev/packages/crisp_notation).

**Piano roll** shows recognized note timings during capture and follows
the selected score during review. Tap a bar for its measured pitch
contour. The cursor follows synthesized playback.

Solo takes show **Uncertain pitch** on a separate lane where sound was
present but the tracker could not settle on a note. Quiet gaps stay empty.
The lane is available even when a passage has no recognized notes. JSON
exports these intervals with their original sample positions.

Pause a take to release the microphone, then resume to continue its score.
Pauses do not add rests to the score. Stop listening to finish, or discard the
take to clear it. A take supports up to 10 minutes of captured audio.
**Play synthesized notes** plays the selected score at the take's tuning
reference, including overlaps and edits. It uses captured note timings,
so you can hear changes such as shortened endings before exporting.
To start at a passage, tap a note in **Score** or **Piano roll** and
choose **Play from** that note. If you kept the original audio, you can
also play it from the note's onset within the retained part of the take.
Model-based takes show how much of the audio the model analyzed. During
slow inference, the app keeps up to two older windows for score review.
Stopping or pausing can process those windows and the latest audio within
three seconds, including takes shorter than the first live preview. If the
buffer fills or the time runs out, the score can still have gaps.

With note recognition enabled, use **Import reference score** before
recording, or after stopping. The importer accepts files up to 1 MiB in
MusicXML (.musicxml, .xml, .mxl), MIDI, ABC, LilyPond, Humdrum **kern**,
MEI, MuseScore (.mscx, .mscz), Guitar Pro (.gp, .gp3–.gp5, .gpif), and GABC.
Choose a staff in a multi-staff score. MIDI tracks are combined onto a single
staff on a sixteenth-note grid. **View reference** reopens the score while you
review your take.
After finishing a take, **Compare with take** lists which notes matched,
which were different, missed or added, and any unassessed gaps in model
coverage. It also shows available cents measurements and early or late
onsets and shorter or longer holds relative to the surrounding notes.
Select a result to see its color on the corresponding reference measure.
The attack number distinguishes repeated passes through the same measure.
**Pitch issues only** shows wrong, missed and extra notes, plus matched
notes measured outside your in-tune tolerance. The summary still counts
the whole take, including unassessed notes.
**Timing issues only** shows matched notes whose measured onset or length
differs by more than 50 ms from the local pulse.
Use the play button on a comparison row to hear the transcribed score
from that played note. The headphones button plays the same passage from
the original audio when it was retained. Both actions return to the
take controls.
Comparison uses the score selected in take review, including the assisted
score and any pitch or duration corrections. Removed notes are excluded.
For a single melody, comparison follows repeats, alternate endings and
score navigation. Turn off **Follow repeats** if you played straight through.

With note recognition enabled, open **Exercises** from the music
library icon and choose cello, violin, viola or double bass. The standard-tuning
exercises cover open strings, one-octave scales, intervals, string
crossings, repeated bows and sustained notes. Cello and double bass use bass
clef, violin uses treble and viola uses alto. The scores show 60 BPM as a
starting pulse.
**Start exercise** begins a take. Finish the take and use **View
reference** → **Compare with take** to review it at your own tempo.

Open **Metronome** from the toolbar for 30–300 BPM, tap tempo, 1–16
beats per bar, and eighth-note, triplet, or sixteenth-note subdivisions.
Tap any beat number to toggle its accent. The metronome keeps running
when you close its controls. Turn off **Sound** for visual cues during a
take.

Tap a notehead and choose **Start exercise from** to begin the live guide
at that passage. The take comparison starts at the same note.
After selecting a start, use **Set end note** and tap the last note you
want to practice. Preview, loop, live guidance, and comparison use both
endpoints. Use the microphone button to finish the take.
Choose **Hear reference passage** in the comparison to hear the expected
notes at the take's tuning reference and return to your selected result.
Choose **Start another take of this passage** in the comparison to record
again with the same endpoints.
**Play reference melody** lets you hear a solo exercise or imported staff
before recording. It follows the selected transposition, written tempo,
rests and repeats, using the tuner's current pitch reference.
Choose 50%, 75% or 100% speed before starting the preview. The speed
changes how long you hear notes and rests and leaves the score tempo intact.
The preview shows the current measure and highlights the sounding note.
The highlight clears during rests, and stopping restores the full score.
Tap a note in the full score to play from that passage. Clear the selection
to play from the beginning. In a repeated passage, playback starts at the
selected notehead's first occurrence. Selecting a tied continuation starts
at the beginning of the tie.
Enable **Loop preview** to repeat the melody or selected passage. The
preview plays through any written ending rests before it restarts.

The same library includes transposable natural, harmonic and melodic minor
scales. The cello library also has three Advent melodies. Melodic minor rises with a raised
sixth and seventh and descends as natural minor. In a reference score, use **−/+** to change the pitch by
semitones and turn on fingering to show the suggested string and finger
numbers. Cello suggestions cover C2 through A5. Violin and viola suggestions
cover first position, including open strings. Double bass uses E–A–D–G
tuning and Simandl half- and first-position fingering. Its exercise staff
uses the written octave and the live readout shows sounding notes.
[Double bass fingering chart](https://duetstudio.io/learn/double-bass/fingerings.pdf#page=1)
A note outside the fingering range can still be practiced with live pitch feedback.
The live guide shows the current measure during a solo take and colors
the target note as you play. It displays the suggested fingering and how
many cents sharp or flat you are. With audible sound and an uncertain pitch,
it shows that it is waiting for a stable reading. It follows adjacent
recognized notes. Previously measured notes in the live measure keep
their tuning colors. **Show cents** also labels their last stable
readings. A quiet break or a detected new bow attack can advance
to the next occurrence of the same pitch. Tap a notehead in the live
measure to change the target, or use the previous and next buttons to
navigate across measures. Select **Hold target** to keep tuning the
selected note while the take records. Tap the chip again to resume
automatic following. The noteheads and navigation buttons work in both
modes.

On iPad and iPhone, export a score from CometBeat and choose a compatible
app from the system document menu. CrispTuner also opens supported score files
from Files and other apps that offer **Open In**. On Android, compatible apps
can send scores through the system share chooser. If a practice take is in
progress, open the received score after finishing the take.

The built-in Advent melodies are adapted from CC0 editions without their
lyrics or accompaniment. Sources are [Lasst uns froh und munter sein](https://www.kinder-wollen-singen.de/lieder/lasst-uns-froh-und-munter-sein/),
[O du fröhliche](https://commons.wikimedia.org/wiki/File:O_du_fr%C3%B6hliche.mid)
and [Leise rieselt der Schnee](https://www.kinder-wollen-singen.de/lieder/leise-rieselt-der-schnee/).

After finishing a take, open **Score** to adjust the quarter-note tempo,
meter, clef and key signature. A take started from a reference uses its
opening meter, clef and standard key signature where supported. Free takes
start with 4/4 and an automatically chosen bass or treble clef. When the
recognized notes strongly support one key signature, **Use suggested key
signature** applies its sharps or flats. You can also choose a signature
manually. For cello you can choose tenor clef. The sixteenth-note grid
starts at the first recognized note. Key spelling and clef changes preserve
the measured pitches and cents.

At the current quarter-note tempo, a free take with clear recurring
accents can offer **Use suggested meter** for 2/4, 3/4, 4/4, or 6/8.
Choose the meter manually when the tempo or accents are ambiguous.

For a take recorded with the built-in **Basic Pitch** model and the **YIN**
pitch detector, turn on **Assisted score** after the last analysis finishes.
It uses the solo pitch track for note identities and model attacks to adjust
timing. The score remeasures cents for those note boundaries. The switch
changes the written score and its MusicXML and MIDI exports. Live exercise
feedback and the performance views continue to use their existing inputs.

To leave a false detection out of the written score, tap its notehead and
choose **Remove from score** in the note details.

Use the pencil in the note details to correct a recognized pitch. The
written note keeps its timing and gets a cents reading when the capture
contains enough pitch evidence for the corrected note.

Use the duration icon in the note details to choose a written length
from a sixteenth note to a whole note. CrispTuner uses the current
score tempo and keeps the note's onset. The available lengths preserve
the next attack on the same pitch. The revised interval gets a fresh
cents reading where the captured pitch supports one.

**Undo score edit** reverses the latest removal, pitch correction or
duration correction. MusicXML and MIDI export the edited score. JSON keeps
the original events and includes the corrected score separately. The Piano
roll and practice comparison continue to show the recorded performance.

**Export take** saves MusicXML, MIDI, JSON or CSV. MusicXML carries the
chosen notation and the cents labels when **Show cents** is on. MIDI carries
the tempo and meter and uses equal-tempered note numbers. JSON records
the score settings, original sample timings, model coverage, instrument
and velocity metadata, measured cents, and which events were excluded
from the score. CSV contains the accepted pitch observations and their
capture sample positions.

JSON for a selected passage includes a `referencePassage` object with the
reference title, built-in exercise ID when available, staff index,
transposition in semitones, and start and optional end attack indices.
Indices start at zero. Attack indices follow the expanded repeat order,
and the end attack is inclusive.

Choose **Pitch trace (CSV)** to export every standard tuner frame in the
take, including silence and low-confidence readings. Rows include the
analysis window and segment start on the capture clock, detector, raw and
refined frequencies, confidence, loudness, and whether the tuner accepted
the frame. Missing frequencies are blank. A pause creates a new analysis
segment without adding elapsed pause time to the take.

For takes analyzed with refined YIN, note review can use a shorter window
for C2 and higher when the standard window provides too few isolated
measurements. The note keeps its recognized pitch and timing. JSON marks
the measurement window on notes that use the shorter readings and includes
their pitch observations.

When **Assisted score** is selected, JSON includes its score events alongside
the original recognized events. Each score view has its own removal history
for the current take.

For solo practice with built-in Basic Pitch, enable **Prepare solo model
score for next take** in Settings. After recording, open **Score** and
select **Solo model score**. This view follows one sounding pitch at a
time and uses acoustic attacks to correct some late starts. It keeps its
own edits. MusicXML and MIDI follow the selected score, and JSON keeps
the original recognized events alongside its solo score events.
The solo model score treats notes played before and after a pause as
separate attacks, including consecutive notes at the same pitch.
Reference comparison leaves missing notes unassessed in gaps in the solo
model's activation data. JSON includes those analyzed ranges under
`scoreModelCoverage` when the solo score is selected.

For the built-in Basic Pitch score, enable **Recover weak note attacks**
in Settings before starting a take. The model can add an attack when
its onset signal is clear and the corresponding pitch signal is weaker.
This can add extra overlapping notes. Choose **Moderate** or **Strong**
under **Overlap trimming** to shorten weak note endings when another
pitch is strong. **Moderate** keeps more weak overlaps. Existing enabled
trimming preferences carry over as **Strong**. Both settings apply to
timed score events.

The JSON take export includes `basicPitchScoreSettings` when all
analyzed model windows used the same built-in Basic Pitch settings.
These settings describe the original model events in `events`.
The original **Score** view shows the same settings for the finished take.
When an alternate score is selected, `scoreSource` identifies that
view separately.

On a finished built-in Basic Pitch **Score**, choose **Trim stale tails**
to check whether newer windows support a different pitch near a note's
ending. The view reports how many endings it shortened and remeasures
their intonation. The selected view supplies reference comparison,
MusicXML and MIDI. JSON keeps the original events and includes the
revised events with `scoreSource` set to `trimmedTails`.

Before tuning or starting an exercise, enable note recognition and choose
**Keep audio in memory for next take** if you want to hear your original
performance later. **Play original audio** plays the first 120 seconds of
accepted capture, excluding pauses. Use **Delete take audio** to keep just
the note analysis. This is available on Android, iOS, macOS and the web.
The original audio is cleared when you replace or discard the take or
close the app, and stays out of exports and practice history.

For diagnostics with built-in Basic Pitch, enable **Keep Basic Pitch trace
for next take** in settings before recording. Choose **Basic Pitch trace
(JSONL)** under **Export take** to save up to eight completed model windows
with their note, onset and pitch-contour activations. The trace stays in
memory until you replace or discard the take or close the app.

Choose **Save to practice history** after a take to keep a score-independent
summary of note counts and measured tuning deviations. **Practice history**
retains the 50 newest saved takes and shows per-pitch changes against the
previous compatible take, using the same exercise or melody, transposition,
instrument, recognition method, tuning target, and tolerance. Passage
summaries show the reference note range and compare against the same
passage. The history JSON includes that range and its staff and
transposition. Open a built-in exercise summary and choose **Open saved
passage** to load that section again. History never saves microphone audio.

**MT3** adds instrument identification. It uses CrispASR with Apache-2.0
weights from [Magenta's MT3](https://huggingface.co/cstr/mt3-GGUF). The
optional piano models and the CrispASR version of Basic Pitch use the same
runtime. A plain `flutter run` works without it. To include CrispASR, run
once per platform before building:

```bash
tool/crispasr/build.sh apple     # iOS + macOS (downloads the release xcframework)
tool/crispasr/build.sh android   # needs ANDROID_NDK_HOME (r27+)
tool/crispasr/build.sh linux
tool/crispasr/build.sh windows   # from Git Bash, with Visual Studio's C++ tools
tool/crispasr/build.sh wasm      # needs emsdk; then build web with
                                 #   --dart-define=CRISPTUNER_CRISPASR_WASM=true
```

The release workflows do this through `.github/actions/crispasr`. The CrispASR
version is pinned in `tool/crispasr/version.env`. The models themselves are
never bundled: each is downloaded from Hugging Face the first time it is
chosen, after the app asks, and checked against a pinned SHA-256
(`lib/crispasr_model.dart`).

## Headless probe

`tool/tuner_probe.dart` runs the *real* detection pipeline — YIN, the median
filter, and the tempered nearest-note search — against a WAV file or a
synthesised tone, from a terminal. No device, no simulator, no microphone:

```bash
dart run tool/tuner_probe.dart --note E2                  # a plucked low E
dart run tool/tuner_probe.dart --note E2 --detune -31     # …pulled flat
dart run tool/tuner_probe.dart --note C#4 --temperament quarterCommaMeantone
dart run tool/tuner_probe.dart --wav /tmp/guitar.wav
dart run tool/tuner_probe.dart --note B0 --buffer 2048    # see the old floor
```

It prints a per-frame table with an ASCII meter and a summary. This is only
possible because the maths lives in `lib/tuner_core.dart`, which imports no
Flutter at all — `TunerEngine` is the `ChangeNotifier` wrapper around it. Move
the maths back behind Flutter and the probe stops running, which is the point.

It earns its keep: it is what found that a 2048-sample YIN window cannot
resolve anything below 43.07 Hz, so a bass guitar's open low E (41.20 Hz) was
being reported as an F and a five-string's low B (30.87 Hz) produced no reading
at all. Hence the 4096-sample window.

## UI previews

To eyeball layout without a device:

```bash
flutter test -t preview --update-goldens
```

writes phone, tablet, light, dark and dense-settings renders to
`test/goldens/preview/`. These are previews, not assertions.

## Tests

```bash
flutter test              # everything
flutter test -x golden    # skip golden images (what CI runs on Linux)
flutter test -t golden    # golden images only (macOS — where they were recorded)
```

Golden images are renderer-specific, so the checked-in PNGs are macOS renders and
CI verifies them on a macOS runner. After an intentional painter change, re-record
with `flutter test --update-goldens -t golden` and eyeball the result.

## Releasing

| Workflow | Trigger | Does |
|---|---|---|
| `ci.yml` | push / PR | analyze, test, build every platform |
| `release.yml` | tag `v*` | cross-platform binaries → GitHub Release |
| `ios-release.yml` | tag `v*` | signed IPA → App Store Connect |
| `macos-release.yml` | tag `macos-v*` | signed `.pkg` → App Store Connect |
| `deploy-vercel.yml` | push to `main` | web build → Vercel |

Both store workflows also accept a manual run with `dry_run=true`, which builds
and signs without uploading — use that to validate signing safely.

Bump `version:` in `pubspec.yaml` before tagging: Apple rejects a duplicate
`CFBundleVersion`, and once a version is approved the marketing version
(`x.y.z`) must increase too, not just the build number.

See [`APPSTORE.md`](APPSTORE.md) for the store submission state and the steps
that still need a human.

## License

CrispTuner source is governed by the Mozilla Public License, version 2.0.
See [LICENSE](LICENSE) for the full text. Third-party components use their
respective licenses and notices, including the bundled
[Basic Pitch license](assets/models/basic_pitch.LICENSE.txt).

## Acknowledgments

- YIN pitch detection algorithm by Alain de Cheveigné
- FFT implementation by the `fftea` package authors

## Roadmap

See [PLAN.md](PLAN.md#practice-studio-roadmap-ct-00ct-14) for the offline
Practice Studio roadmap and [bench/REPORT.md](bench/REPORT.md) for measured
pitch and transcription results. Practice recording and score assessment
are planned, not current features.
