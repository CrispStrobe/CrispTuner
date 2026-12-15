// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'CrispTuner';

  @override
  String get startTuning => 'Start Tuning';

  @override
  String get listening => 'Listening…';

  @override
  String get inTune => 'In Tune ✓';

  @override
  String get inTuneRange => 'In-tune range';

  @override
  String get tooSharp => 'Too Sharp ↑';

  @override
  String get tooFlat => 'Too Flat ↓';

  @override
  String playing(String note) {
    return 'Playing $note';
  }

  @override
  String get micPermissionDenied => 'Microphone permission denied';

  @override
  String get pitchHistory => 'Pitch History';

  @override
  String get frequencySpectrum => 'Frequency Spectrum';

  @override
  String hertzValue(String hz) {
    return '$hz Hz';
  }

  @override
  String a4Label(String hz) {
    return 'A4: $hz Hz';
  }

  @override
  String get a4ReferenceFrequency => 'A4 reference frequency';

  @override
  String get instrumentGuitar => 'Guitar';

  @override
  String get instrumentCello => 'Cello';

  @override
  String get instrumentBass => 'Bass';

  @override
  String get instrumentViolin => 'Violin';

  @override
  String get instrumentUkulele => 'Ukulele';

  @override
  String get instrumentMandolin => 'Mandolin';

  @override
  String get defaultMicrophone => 'Default mic';

  @override
  String get selectMicrophone => 'Select microphone input';

  @override
  String noNoteDetected(String status) {
    return 'No note detected. $status';
  }

  @override
  String detectedNote(String note, String status) {
    return 'Detected note: $note. $status';
  }

  @override
  String tuningMeterLabel(String cents) {
    return 'Tuning meter: $cents cents';
  }

  @override
  String playReferenceTone(String note) {
    return 'Play reference tone $note';
  }

  @override
  String stopReferenceTone(String note) {
    return 'Stop playing $note';
  }

  @override
  String get startTuningButton => 'Start tuning';

  @override
  String get stopTuningButton => 'Stop tuning';

  @override
  String get settings => 'Settings';

  @override
  String get metronomeTitle => 'Metronome';

  @override
  String metronomeBpm(int bpm) {
    return '$bpm BPM';
  }

  @override
  String get metronomeSlower => 'Decrease tempo';

  @override
  String get metronomeFaster => 'Increase tempo';

  @override
  String get metronomeTapTempo => 'Tap tempo';

  @override
  String get metronomeBeats => 'Beats per bar';

  @override
  String get metronomeSubdivision => 'Subdivision';

  @override
  String get metronomeBeatOnly => 'Beat only';

  @override
  String get metronomeEighthNotes => 'Eighth notes';

  @override
  String get metronomeTriplets => 'Triplets';

  @override
  String get metronomeSixteenthNotes => 'Sixteenth notes';

  @override
  String get metronomeAccents => 'Accent beats';

  @override
  String metronomeAccentBeat(int beat) {
    return 'Accent beat $beat';
  }

  @override
  String get metronomeSound => 'Sound';

  @override
  String get metronomeStart => 'Start metronome';

  @override
  String get metronomeStop => 'Stop metronome';

  @override
  String metronomePulse(int beat, int beats, int part, int parts) {
    return 'Beat $beat/$beats · Subdivision $part/$parts';
  }

  @override
  String get about => 'About';

  @override
  String get aboutTitle => 'About CrispTuner';

  @override
  String get aboutTagline => 'Chromatic tuner with historical temperaments';

  @override
  String get aboutServiceProvider => 'Service Provider';

  @override
  String get aboutLicense => 'License';

  @override
  String get aboutLicenseBody =>
      'CrispTuner source code is licensed under the Mozilla Public License 2.0. The source code is available from the repository listed below.';

  @override
  String get aboutComponents => 'Open Source Components';

  @override
  String get aboutComponentsIntro =>
      'CrispTuner is built on these open source packages. The full license texts are available under “Open Source Licenses” below.';

  @override
  String get aboutHowItWorks => 'How It Works';

  @override
  String get aboutHowItWorksBody =>
      'Microphone audio is captured as 16-bit PCM at 44.1 kHz and accumulated into a 4096-sample window. That window is analysed with the YIN algorithm to estimate pitch, then passed through a 5-sample median filter so the reading stays steady. The width matters: YIN can only resolve frequencies above twice the sample rate divided by the window, so a narrower window would not reach the low B of a five-string bass at 30.9 Hz.\n\nThe result is matched to the nearest note by its position on a logarithmic pitch scale, against targets computed for your concert pitch and temperament, and the deviation is shown in cents. Each temperament is derived from the sizes of the twelve fifths that define it rather than from a table of published cent values, and is then anchored so that A sounds exactly where you set it.\n\nIn parallel a Hann-windowed FFT over the most recent 2048 samples drives the spectrum display.';

  @override
  String get aboutPrivacy => 'Privacy';

  @override
  String get aboutPrivacyBody =>
      'CrispTuner analyses microphone audio on your device and sends no audio. If you choose to keep audio for the next take, up to 120 seconds stay in memory for playback. You can delete the audio while keeping the note analysis. Replacing or discarding the take or closing the app clears the audio. Practice history saves only summaries you explicitly choose to keep. There are no accounts, analytics, ads or tracking. Optional model downloads are requested from Hugging Face when you confirm. Settings and saved practice summaries are kept locally.';

  @override
  String get aboutPrivacyPolicyLink => 'Read the full privacy policy';

  @override
  String get aboutDisclaimer => 'Disclaimer';

  @override
  String get aboutDisclaimerBody =>
      'This software is provided “as is”, without warranty of any kind. The authors are not liable for any damages arising from the use of this software.';

  @override
  String get aboutSourceCode => 'Source Code';

  @override
  String get aboutContributions =>
      'Contributions welcome. Please open an issue first for major changes.';

  @override
  String get aboutOpenSourceLicenses => 'Open Source Licenses';

  @override
  String get aboutCopied => 'Copied to clipboard';

  @override
  String visualizationLabel(String label) {
    return '$label visualization';
  }

  @override
  String get instrumentGuitar7 => '7-string guitar';

  @override
  String get instrumentBass5 => '5-string bass';

  @override
  String get instrumentViola => 'Viola';

  @override
  String get instrumentDoubleBass => 'Double bass';

  @override
  String get instrumentBanjo => 'Banjo';

  @override
  String get instrumentLabel => 'Instrument';

  @override
  String get tuningLabel => 'Tuning';

  @override
  String get tuningStandard => 'Standard';

  @override
  String get tuningHalfStepDown => 'Half step down';

  @override
  String get tuningWholeStepDown => 'Whole step down';

  @override
  String get tuningLowG => 'Low G';

  @override
  String get tuningBaritone => 'Baritone';

  @override
  String get tuningDTuning => 'D tuning';

  @override
  String get tuningSolo => 'Solo tuning';

  @override
  String get tuningTenor => 'Tenor';

  @override
  String get tuningOctave => 'Octave';

  @override
  String get tuningCrossAEAE => 'Cross-tuning AEAE';

  @override
  String get tuningCustom => 'Custom…';

  @override
  String get temperamentLabel => 'Temperament';

  @override
  String get temperamentKey => 'Key';

  @override
  String get temperamentEqual => 'Equal';

  @override
  String get temperamentPythagorean => 'Pythagorean';

  @override
  String get temperamentMeantone => '1/4-comma meantone';

  @override
  String get temperamentWerckmeister => 'Werckmeister III';

  @override
  String get temperamentKirnberger => 'Kirnberger III';

  @override
  String get temperamentVallotti => 'Vallotti';

  @override
  String get editCustomTuning => 'Edit custom tuning';

  @override
  String get customTuningTitle => 'Custom tuning';

  @override
  String get addString => 'Add string';

  @override
  String get removeString => 'Remove string';

  @override
  String get done => 'Done';

  @override
  String get resetTuning => 'Reset to standard';

  @override
  String stringNumber(String n) {
    return 'String $n';
  }

  @override
  String raiseSemitone(String note) {
    return 'Raise $note a semitone';
  }

  @override
  String lowerSemitone(String note) {
    return 'Lower $note a semitone';
  }

  @override
  String temperamentOffset(String note, String cents) {
    return '$note $cents ¢ vs equal';
  }

  @override
  String get detectorLabel => 'Pitch detector';

  @override
  String get detectorYin => 'YIN (recommended)';

  @override
  String get detectorMpm => 'MPM (more sensitive)';

  @override
  String get detectorSwipe => 'SWIPE′ (experimental)';

  @override
  String get detectorPyinNote => 'pYIN + note model (steadier on held notes)';

  @override
  String get transcriptionTitle => 'Note transcription';

  @override
  String get transcriptionEnable => 'Recognize notes';

  @override
  String get transcriptionListening => 'Listening for notes…';

  @override
  String get transcriptionUnsupported => 'Not available in the browser';

  @override
  String get transcriptionIntonationHint =>
      'Green notes are within your in-tune range. Tuning is measured on isolated notes.';

  @override
  String get transcriptionRecentNotes => 'Recent notes';

  @override
  String get transcriptionScore => 'Score';

  @override
  String get transcriptionPianoRoll => 'Piano roll';

  @override
  String get transcriptionFinishing => 'Analyzing the end of the take…';

  @override
  String transcriptionCoverage(int percent) {
    return 'Model analyzed $percent% of this take.';
  }

  @override
  String get rollPrevious => 'Earlier notes';

  @override
  String get rollNext => 'Later notes';

  @override
  String get rollFollow => 'Follow take or playback';

  @override
  String get rollTimeWindow => 'Visible time window';

  @override
  String get rollNoNotes => 'No recognized notes in this interval.';

  @override
  String get rollUncertainPitch => 'Uncertain pitch';

  @override
  String rollRange(int start, int end) {
    return '$start–$end s';
  }

  @override
  String rollNoteTiming(String start, String duration) {
    return 'Starts at $start s. Duration $duration s.';
  }

  @override
  String get practicePause => 'Pause take';

  @override
  String get practiceResume => 'Resume take';

  @override
  String get practiceFinish => 'Finish take';

  @override
  String get practiceReplay => 'Play synthesized notes';

  @override
  String practicePlayFromNote(String note) {
    return 'Play from $note';
  }

  @override
  String practicePlayOriginalFromNote(String note) {
    return 'Play original audio from $note';
  }

  @override
  String get practiceStopReplay => 'Stop playback';

  @override
  String get practiceDiscard => 'Discard take';

  @override
  String practiceKeepAudio(int seconds) {
    return 'Keep audio in memory for next take (up to $seconds s)';
  }

  @override
  String get practiceRecordingAudio => 'Keeping audio for replay';

  @override
  String practiceAudioLimit(int seconds) {
    return 'Kept the first $seconds seconds for replay';
  }

  @override
  String get practicePlayOriginal => 'Play original audio';

  @override
  String get practiceDeleteAudio => 'Delete take audio';

  @override
  String get practiceAudioPlaybackFailed => 'Could not play this take’s audio.';

  @override
  String practiceHistoryLimit(int count) {
    return 'Keeps the $count newest saved takes';
  }

  @override
  String get practiceHistoryTitle => 'Practice history';

  @override
  String get practiceHistorySave => 'Save to practice history';

  @override
  String get practiceHistorySaved => 'Saved to history';

  @override
  String get practiceHistoryEmpty =>
      'No saved takes. To keep a summary, choose Save to practice history after a take.';

  @override
  String get practiceHistoryFailed => 'Could not access practice history.';

  @override
  String get practiceHistoryDelete => 'Delete this saved summary?';

  @override
  String get practiceHistoryDeleteAction => 'Delete summary';

  @override
  String get practiceHistoryExport => 'Export practice history';

  @override
  String get practiceHistoryFreeTake => 'Free practice';

  @override
  String get practiceHistoryOpenPassage => 'Open saved passage';

  @override
  String practiceHistoryPassageStart(int start) {
    return 'From reference note $start';
  }

  @override
  String practiceHistoryPassageRange(int start, int end) {
    return 'Reference notes $start–$end';
  }

  @override
  String practiceHistoryMeasured(int measured, int total) {
    return '$measured of $total notes measured';
  }

  @override
  String practiceHistoryWithin(int count, int tolerance) {
    return '$count within ±$tolerance¢';
  }

  @override
  String practiceHistoryAverage(String cents) {
    return 'Mean absolute deviation $cents¢';
  }

  @override
  String practiceHistoryTrend(String before, String current) {
    return 'Mean absolute deviation was $before¢, now $current¢';
  }

  @override
  String get practiceExport => 'Export take';

  @override
  String get practiceExportPitchTrace => 'Pitch trace (CSV)';

  @override
  String get practiceExportModelTrace => 'Basic Pitch trace (JSONL)';

  @override
  String get practiceKeepModelTrace => 'Keep Basic Pitch trace for next take';

  @override
  String practiceKeepModelTraceDescription(int count) {
    return 'Keep up to $count analyzed windows in memory for diagnostic export.';
  }

  @override
  String get practiceKeepSoloModelScore =>
      'Prepare solo model score for next take';

  @override
  String get practiceKeepSoloModelScoreDescription =>
      'Use Basic Pitch and audio attacks to review one sounding note at a time.';

  @override
  String get practiceExportFailed => 'Could not save the take.';

  @override
  String get practiceImportReference => 'Import reference score';

  @override
  String get practiceViewReference => 'View reference';

  @override
  String get practicePreviewReference => 'Play reference melody';

  @override
  String get practicePreviewSpeed => 'Reference playback speed';

  @override
  String get practicePreviewLoop => 'Loop preview';

  @override
  String get practicePreviewClearStart => 'Clear preview start note';

  @override
  String get practicePreviewSetEnd => 'Set end note';

  @override
  String get practicePreviewChooseEnd =>
      'Tap an end note at or after the start.';

  @override
  String practicePreviewEndAt(String note) {
    return 'End at $note';
  }

  @override
  String get practicePreviewClearEnd => 'Clear end note';

  @override
  String practicePreviewAttack(String note, int index, int count) {
    return 'Playing $note · $index/$count';
  }

  @override
  String get practicePreviewRest => 'Rest';

  @override
  String get practiceRemoveReference => 'Remove reference';

  @override
  String get practiceImportFailed =>
      'Could not open this score. Choose a supported notation file up to 1 MB, such as MusicXML, MIDI, or ABC.';

  @override
  String get practiceComparison => 'Compare with take';

  @override
  String practiceComparisonFromNote(String note) {
    return 'Comparing from $note';
  }

  @override
  String practiceComparisonNoteRange(String startNote, String endNote) {
    return 'Comparing $startNote through $endNote';
  }

  @override
  String get practiceRetryPassage => 'Start another take of this passage';

  @override
  String get practiceHearReferencePassage => 'Hear reference passage';

  @override
  String get practiceComparisonPitchIssues => 'Pitch issues only';

  @override
  String get practiceComparisonTimingIssues => 'Timing issues only';

  @override
  String practiceComparisonTimingThreshold(int threshold) {
    return 'Show timing differences over $threshold ms';
  }

  @override
  String practiceComparisonNoTimingIssues(int threshold) {
    return 'No measured timing differences over $threshold ms.';
  }

  @override
  String get practiceComparisonTimingUnavailable =>
      'A timing estimate needs a matched note before and after.';

  @override
  String get practiceComparisonNoPitchIssues =>
      'No pitch issues found in the assessed notes.';

  @override
  String get practiceComparisonUsesEditedScore => 'Comparing the edited score';

  @override
  String get practiceComparisonUsesAssistedScore =>
      'Comparing the assisted score';

  @override
  String get practiceComparisonUsesSoloModelScore =>
      'Comparing the solo model score';

  @override
  String get practiceComparisonUsesTrimmedTails =>
      'Comparing the score with trimmed tails';

  @override
  String get practiceComparisonUnavailable =>
      'Comparison requires a single melody within the practice length limit.';

  @override
  String practiceComparisonSummary(
      int matched, int wrong, int missed, int added, int unassessed) {
    return '$matched matched · $wrong different · $missed missed · $added added · $unassessed unassessed';
  }

  @override
  String practiceComparisonWrong(String expected, String played) {
    return 'Expected $expected, heard $played';
  }

  @override
  String practiceComparisonMissed(String note) {
    return 'Missed $note';
  }

  @override
  String practiceComparisonAdded(String note) {
    return 'Added $note';
  }

  @override
  String practiceComparisonUnassessed(String note) {
    return 'Unassessed $note';
  }

  @override
  String practiceComparisonEarly(int milliseconds) {
    return '$milliseconds ms early';
  }

  @override
  String practiceComparisonLate(int milliseconds) {
    return '$milliseconds ms late';
  }

  @override
  String practiceComparisonReferenceAttack(
      int index, int count, String result) {
    return 'Reference attack $index of $count · $result';
  }

  @override
  String get practiceComparisonOnBeat => 'On time';

  @override
  String get practiceFollowRepeats => 'Follow repeats';

  @override
  String get practiceExercises => 'Exercises';

  @override
  String get practiceFirstPositionFingering => 'First-position fingering';

  @override
  String get practiceBassFingering => 'Double bass fingering';

  @override
  String get practiceBassHalfPosition => '(half position)';

  @override
  String get practiceBassScaleInstructions =>
      'Play up and down in half and first position.';

  @override
  String get practiceBassWrittenOctave =>
      'The staff is written one octave above the sound. Pitch feedback shows sounding notes.';

  @override
  String practiceMajorScale(String note) {
    return '$note major scale';
  }

  @override
  String practiceNaturalMinorScale(String note) {
    return '$note natural minor scale';
  }

  @override
  String practiceHarmonicMinorScale(String note) {
    return '$note harmonic minor scale';
  }

  @override
  String practiceMelodicMinorScale(String note) {
    return '$note melodic minor scale';
  }

  @override
  String practiceIntervalsFrom(String note) {
    return 'Intervals from $note';
  }

  @override
  String practiceIntervalsFromInstructions(String note) {
    return 'Return to the open $note string before each interval.';
  }

  @override
  String get practiceStartExercise => 'Start exercise';

  @override
  String practiceStartExerciseFromNote(String note) {
    return 'Start exercise from $note';
  }

  @override
  String get celloOpenStrings => 'Open strings';

  @override
  String get celloMelodicMinorInstructions =>
      'Raise the sixth and seventh degrees on the way up. Lower them on the way down.';

  @override
  String get practiceAdventInstructions =>
      'Play the melody as a solo. Change key or octave with the semitone controls.';

  @override
  String get practiceTransposeDown => 'Transpose down a semitone';

  @override
  String get practiceScaleTonic => 'Scale tonic';

  @override
  String get practiceTransposeUp => 'Transpose up a semitone';

  @override
  String practiceTransposeValue(String value) {
    return '$value semitones';
  }

  @override
  String get practiceCelloFingering => 'Cello fingering';

  @override
  String get practiceCelloOutOfRange => '—';

  @override
  String practicePlayTarget(String note) {
    return 'Play $note';
  }

  @override
  String get practiceWaitingForStablePitch =>
      'Sound heard · waiting for a stable pitch';

  @override
  String practiceTargetReading(String status, String cents) {
    return '$status · $cents';
  }

  @override
  String practiceWrongTarget(String note) {
    return 'Heard $note';
  }

  @override
  String get practicePreviousTarget => 'Previous target note';

  @override
  String get practiceNextTarget => 'Next target note';

  @override
  String get practiceHoldTarget => 'Hold target';

  @override
  String practiceLiveTarget(String note, int index, int count) {
    return 'Target $note · $index/$count';
  }

  @override
  String practiceOpenString(String string) {
    return 'Open $string string';
  }

  @override
  String practiceFingerOnString(
      String string, int finger, String note, String position) {
    return '$string string · finger $finger on $note $position';
  }

  @override
  String get practiceThumbPosition => '(thumb position)';

  @override
  String get practiceOpenReceived => 'Open received score';

  @override
  String get celloStringCrossings => 'String crossings';

  @override
  String get celloRepeatedBows => 'Repeated bows';

  @override
  String get celloSustainedNotes => 'Sustained notes';

  @override
  String get celloOpenStringsInstructions =>
      'Play the open strings from low to high and back down.';

  @override
  String get celloScaleInstructions => 'Play up and down in first position.';

  @override
  String get celloStringCrossingsInstructions =>
      'Alternate between adjacent open strings.';

  @override
  String get celloRepeatedBowsInstructions =>
      'Use a separate bow stroke for each eighth note.';

  @override
  String get celloSustainedNotesInstructions =>
      'Hold each note for four beats. Rest for four beats between notes.';

  @override
  String practiceComparisonShorter(int milliseconds) {
    return 'Held $milliseconds ms shorter';
  }

  @override
  String practiceComparisonLonger(int milliseconds) {
    return 'Held $milliseconds ms longer';
  }

  @override
  String get practiceComparisonOnLength => 'Length on target';

  @override
  String practiceReferenceStaff(int number, String instrument) {
    return 'Staff $number $instrument';
  }

  @override
  String get practiceLimit => '10-minute take limit reached.';

  @override
  String get transcriptionScoreStop => 'Stop listening to see the score.';

  @override
  String get transcriptionScoreGrid => 'Quarter-note tempo';

  @override
  String get practiceScoreMeter => 'Meter';

  @override
  String practiceUseSuggestedMeter(String meter) {
    return 'Use suggested meter ($meter)';
  }

  @override
  String get practiceScoreClef => 'Clef';

  @override
  String get practiceScoreKey => 'Key signature';

  @override
  String get practiceAssistedScore => 'Assisted score';

  @override
  String get practiceSoloModelScore => 'Solo model score';

  @override
  String get practiceSoloModelScorePreparing => 'Preparing solo score…';

  @override
  String get practiceSoloModelScoreFailed =>
      'Could not prepare the solo model score.';

  @override
  String get practiceTrimmedTails => 'Trim stale tails';

  @override
  String get practiceTrimTailsPreparing => 'Checking note endings…';

  @override
  String get practiceTrimTailsFailed => 'Could not check the note endings.';

  @override
  String practiceTrimmedTailCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count note endings shortened',
      one: '1 note ending shortened',
      zero: 'No note endings shortened',
    );
    return '$_temp0';
  }

  @override
  String practiceBasicPitchScoreSettings(String trimming, String recovery) {
    String _temp0 = intl.Intl.selectLogic(
      recovery,
      {
        'on': 'Weak attack recovery on',
        'other': 'Weak attack recovery off',
      },
    );
    return 'Basic Pitch · Overlap trimming $trimming · $_temp0';
  }

  @override
  String practiceUseSuggestedKey(String signature) {
    return 'Use suggested key signature ($signature)';
  }

  @override
  String practiceRemoveScoreNote(String note) {
    return 'Remove $note from score';
  }

  @override
  String practiceCorrectScorePitch(String note) {
    return 'Correct pitch for $note';
  }

  @override
  String practiceCorrectScoreDuration(String note) {
    return 'Correct duration for $note';
  }

  @override
  String get practiceLengthSixteenth => 'Sixteenth note';

  @override
  String get practiceLengthEighth => 'Eighth note';

  @override
  String get practiceLengthDottedEighth => 'Dotted eighth note';

  @override
  String get practiceLengthQuarter => 'Quarter note';

  @override
  String get practiceLengthDottedQuarter => 'Dotted quarter note';

  @override
  String get practiceLengthHalf => 'Half note';

  @override
  String get practiceLengthDottedHalf => 'Dotted half note';

  @override
  String get practiceLengthWhole => 'Whole note';

  @override
  String get practiceLengthCurrent => 'Current duration';

  @override
  String get practiceUndoScoreEdit => 'Undo score edit';

  @override
  String get practiceScoreEmpty => 'No notes in the score.';

  @override
  String get practiceClefAutomatic => 'Automatic';

  @override
  String get practiceClefBass => 'Bass clef';

  @override
  String get practiceClefTenor => 'Tenor clef';

  @override
  String get practiceClefAlto => 'Alto clef';

  @override
  String get practiceClefTreble => 'Treble clef';

  @override
  String get practiceKeyNoAccidentals => 'No sharps or flats';

  @override
  String transcriptionScoreBpm(int bpm) {
    return '$bpm BPM';
  }

  @override
  String get transcriptionShowCents => 'Show cents';

  @override
  String get transcriptionUnmeasured => 'Tuning unavailable';

  @override
  String get noteMetricsTitle => 'Note intonation';

  @override
  String get noteMetricsContour => 'Measured pitch contour in cents';

  @override
  String get noteMetricsTarget => 'Take tuning target';

  @override
  String get noteMetricsCenter => 'Median deviation';

  @override
  String get noteMetricsSpread => 'Pitch spread (10th–90th percentile)';

  @override
  String noteMetricsInRange(int cents) {
    return 'Measured time within ±$cents¢';
  }

  @override
  String get noteMetricsMeasured => 'Measured duration';

  @override
  String noteMetricsSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String get noteMetricsStable => 'Time to hold within range';

  @override
  String get noteMetricsNoStable => 'No 100 ms hold';

  @override
  String get noteMetricsDrift => 'Drift from first to last third';

  @override
  String get noteMetricsVibrato => 'Vibrato rate and width';

  @override
  String get noteMetricsNeedIsolated =>
      'This note needs at least three reliable pitch readings while sounding alone.';

  @override
  String transcriptionCentsValue(String cents) {
    return '$cents¢';
  }

  @override
  String get refinementLabel => 'Steadier reading';

  @override
  String get refinementDescription =>
      'Re-measures every reading for a steadier, more precise needle. Costs a little more processing.';

  @override
  String get transcriptionModelLabel => 'Transcription method';

  @override
  String get transcriptionModelHumming => 'Humming / singing';

  @override
  String get transcriptionModelAboutHumming =>
      'Tracks one voice through quiet hums and pitch slides. No download.';

  @override
  String get settingsReset => 'Reset to defaults';

  @override
  String get settingsTuner => 'Tuner';

  @override
  String get settingsReferenceSound => 'Reference tone';

  @override
  String get settingsPitchDetection => 'Pitch detection';

  @override
  String get referenceLoadInstrument => 'Load SoundFont/WAV';

  @override
  String get referenceLoadingInstrument => 'Loading sound…';

  @override
  String get referenceLoadInstrumentFailed =>
      'Could not load the sound. Choose an SF2 SoundFont or a 16-bit PCM WAV file.';

  @override
  String get referenceSoundFontPreset => 'SoundFont preset';

  @override
  String get referenceSampleRoot => 'Original note of the sample';

  @override
  String get referenceLoadBuiltInBank => 'Load Instruments';

  @override
  String get referenceLoadBuiltInBankFailed =>
      'Could not load the built-in reference instruments.';

  @override
  String get referencePreview => 'Play A4';

  @override
  String get referenceStopPreview => 'Stop A4';

  @override
  String get referenceTone => 'Sound source';

  @override
  String get referenceToneSine => 'Sine';

  @override
  String get referenceToneTriangle => 'Triangle';

  @override
  String get referenceToneOrgan => 'Soft organ';

  @override
  String get transcriptionModelSolo => 'Solo instrument';

  @override
  String get transcriptionModelAboutSolo =>
      'Tracks one note at a time with the selected pitch detector. No download.';

  @override
  String get transcriptionModelBuiltIn => 'Basic Pitch (built-in)';

  @override
  String get transcriptionModelAboutBuiltIn =>
      'Recognizes overlapping notes on-device. No download.';

  @override
  String get transcriptionTrimOverlaps => 'Overlap trimming';

  @override
  String get transcriptionTrimOff => 'Off';

  @override
  String get transcriptionTrimModerate => 'Moderate';

  @override
  String get transcriptionTrimStrong => 'Strong';

  @override
  String get transcriptionAssistAttacks => 'Recover weak note attacks';

  @override
  String get transcriptionAssistAttacksDescription =>
      'Recovers some notes when the model finds a clear attack and a weaker pitch signal.';

  @override
  String get transcriptionTrimOverlapsDescription =>
      'Shortens weak note endings when another pitch is strong. Try it if your score shows extra chords.';

  @override
  String transcriptionModelDownloadSize(String size) {
    return '$size MB download';
  }

  @override
  String transcriptionModelDownloadTitle(String model) {
    return 'Download $model?';
  }

  @override
  String transcriptionModelDownloadBody(String size) {
    return '$size MB from Hugging Face (huggingface.co). It is downloaded once and kept on this device. The request for the file is the only thing sent; no audio or settings leave the device.';
  }

  @override
  String get transcriptionModelDownloadConfirm => 'Download';

  @override
  String get transcriptionModelDownloadCancel => 'Cancel';

  @override
  String transcriptionModelDownloading(
      String model, String received, String total) {
    return 'Downloading $model: $received of $total MB';
  }

  @override
  String get transcriptionModelOnDevice => 'on this device';

  @override
  String get transcriptionModelRemove => 'Remove downloaded model';

  @override
  String get transcriptionModelAboutBasicPitch =>
      'The built-in model, run by the native engine — for comparing the two runtimes';

  @override
  String get transcriptionModelAboutPiano =>
      'Piano, in detail — the heaviest of the five to run';

  @override
  String get transcriptionModelAboutMt3 =>
      'Recognizes overlapping notes and identifies their instruments';

  @override
  String get transcriptionModelAboutOnsetsAndFrames =>
      'Piano, and the best balance of accuracy, size and speed';

  @override
  String get transcriptionModelAboutHft =>
      'The smallest of all, and the most accurate on piano';

  @override
  String get transcriptionModelSpeedAppleSilicon =>
      'Measured on an Apple Silicon Mac: keeps up with live playing. Speed on phones and tablets has not been measured.';

  @override
  String get transcriptionModelEnvOverride =>
      'Chosen by the CRISPTUNER_TRANSCRIPTION_BACKEND environment variable, which overrides this setting.';

  @override
  String get transcriptionLibraryMissing =>
      'This model needs the CrispASR engine, which this installation does not have.';

  @override
  String get transcriptionModelMissing =>
      'That model is not on this device yet and could not be downloaded. Check the connection and try again.';

  @override
  String get transcriptionModelMeasurementNote =>
      'Sizes and speeds measured on a desktop processor, not on a phone.';
}
