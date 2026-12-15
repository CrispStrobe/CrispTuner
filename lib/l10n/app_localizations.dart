import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en')
  ];

  /// Application name, shown in the title bar and task switcher
  ///
  /// In en, this message translates to:
  /// **'CrispTuner'**
  String get appTitle;

  /// Idle status shown before listening starts
  ///
  /// In en, this message translates to:
  /// **'Start Tuning'**
  String get startTuning;

  /// Status shown while the microphone is active but no note is detected
  ///
  /// In en, this message translates to:
  /// **'Listening…'**
  String get listening;

  /// Status shown when the detected pitch is within the selected tolerance
  ///
  /// In en, this message translates to:
  /// **'In Tune ✓'**
  String get inTune;

  /// No description provided for @inTuneRange.
  ///
  /// In en, this message translates to:
  /// **'In-tune range'**
  String get inTuneRange;

  /// Status shown when the detected pitch is above the target
  ///
  /// In en, this message translates to:
  /// **'Too Sharp ↑'**
  String get tooSharp;

  /// Status shown when the detected pitch is below the target
  ///
  /// In en, this message translates to:
  /// **'Too Flat ↓'**
  String get tooFlat;

  /// Status shown while a reference tone is sounding
  ///
  /// In en, this message translates to:
  /// **'Playing {note}'**
  String playing(String note);

  /// Status shown when the user declined microphone access
  ///
  /// In en, this message translates to:
  /// **'Microphone permission denied'**
  String get micPermissionDenied;

  /// No description provided for @pitchHistory.
  ///
  /// In en, this message translates to:
  /// **'Pitch History'**
  String get pitchHistory;

  /// No description provided for @frequencySpectrum.
  ///
  /// In en, this message translates to:
  /// **'Frequency Spectrum'**
  String get frequencySpectrum;

  /// A frequency reading, e.g. 440.00 Hz
  ///
  /// In en, this message translates to:
  /// **'{hz} Hz'**
  String hertzValue(String hz);

  /// Label above the A4 concert-pitch slider
  ///
  /// In en, this message translates to:
  /// **'A4: {hz} Hz'**
  String a4Label(String hz);

  /// Accessibility label for the A4 slider
  ///
  /// In en, this message translates to:
  /// **'A4 reference frequency'**
  String get a4ReferenceFrequency;

  /// No description provided for @instrumentGuitar.
  ///
  /// In en, this message translates to:
  /// **'Guitar'**
  String get instrumentGuitar;

  /// No description provided for @instrumentCello.
  ///
  /// In en, this message translates to:
  /// **'Cello'**
  String get instrumentCello;

  /// No description provided for @instrumentBass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get instrumentBass;

  /// No description provided for @instrumentViolin.
  ///
  /// In en, this message translates to:
  /// **'Violin'**
  String get instrumentViolin;

  /// No description provided for @instrumentUkulele.
  ///
  /// In en, this message translates to:
  /// **'Ukulele'**
  String get instrumentUkulele;

  /// No description provided for @instrumentMandolin.
  ///
  /// In en, this message translates to:
  /// **'Mandolin'**
  String get instrumentMandolin;

  /// No description provided for @defaultMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Default mic'**
  String get defaultMicrophone;

  /// No description provided for @selectMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Select microphone input'**
  String get selectMicrophone;

  /// Accessibility live-region text when nothing is detected
  ///
  /// In en, this message translates to:
  /// **'No note detected. {status}'**
  String noNoteDetected(String status);

  /// Accessibility live-region text announcing the detected note
  ///
  /// In en, this message translates to:
  /// **'Detected note: {note}. {status}'**
  String detectedNote(String note, String status);

  /// Accessibility label for the cents deviation meter
  ///
  /// In en, this message translates to:
  /// **'Tuning meter: {cents} cents'**
  String tuningMeterLabel(String cents);

  /// Accessibility label for a string's play button
  ///
  /// In en, this message translates to:
  /// **'Play reference tone {note}'**
  String playReferenceTone(String note);

  /// Accessibility label for a string's play button while sounding
  ///
  /// In en, this message translates to:
  /// **'Stop playing {note}'**
  String stopReferenceTone(String note);

  /// No description provided for @startTuningButton.
  ///
  /// In en, this message translates to:
  /// **'Start tuning'**
  String get startTuningButton;

  /// No description provided for @stopTuningButton.
  ///
  /// In en, this message translates to:
  /// **'Stop tuning'**
  String get stopTuningButton;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @metronomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Metronome'**
  String get metronomeTitle;

  /// No description provided for @metronomeBpm.
  ///
  /// In en, this message translates to:
  /// **'{bpm} BPM'**
  String metronomeBpm(int bpm);

  /// No description provided for @metronomeSlower.
  ///
  /// In en, this message translates to:
  /// **'Decrease tempo'**
  String get metronomeSlower;

  /// No description provided for @metronomeFaster.
  ///
  /// In en, this message translates to:
  /// **'Increase tempo'**
  String get metronomeFaster;

  /// No description provided for @metronomeTapTempo.
  ///
  /// In en, this message translates to:
  /// **'Tap tempo'**
  String get metronomeTapTempo;

  /// No description provided for @metronomeBeats.
  ///
  /// In en, this message translates to:
  /// **'Beats per bar'**
  String get metronomeBeats;

  /// No description provided for @metronomeSubdivision.
  ///
  /// In en, this message translates to:
  /// **'Subdivision'**
  String get metronomeSubdivision;

  /// No description provided for @metronomeBeatOnly.
  ///
  /// In en, this message translates to:
  /// **'Beat only'**
  String get metronomeBeatOnly;

  /// No description provided for @metronomeEighthNotes.
  ///
  /// In en, this message translates to:
  /// **'Eighth notes'**
  String get metronomeEighthNotes;

  /// No description provided for @metronomeTriplets.
  ///
  /// In en, this message translates to:
  /// **'Triplets'**
  String get metronomeTriplets;

  /// No description provided for @metronomeSixteenthNotes.
  ///
  /// In en, this message translates to:
  /// **'Sixteenth notes'**
  String get metronomeSixteenthNotes;

  /// No description provided for @metronomeAccents.
  ///
  /// In en, this message translates to:
  /// **'Accent beats'**
  String get metronomeAccents;

  /// No description provided for @metronomeAccentBeat.
  ///
  /// In en, this message translates to:
  /// **'Accent beat {beat}'**
  String metronomeAccentBeat(int beat);

  /// No description provided for @metronomeSound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get metronomeSound;

  /// No description provided for @metronomeStart.
  ///
  /// In en, this message translates to:
  /// **'Start metronome'**
  String get metronomeStart;

  /// No description provided for @metronomeStop.
  ///
  /// In en, this message translates to:
  /// **'Stop metronome'**
  String get metronomeStop;

  /// No description provided for @metronomePulse.
  ///
  /// In en, this message translates to:
  /// **'Beat {beat}/{beats} · Subdivision {part}/{parts}'**
  String metronomePulse(int beat, int beats, int part, int parts);

  /// Tooltip and title for the About screen
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About CrispTuner'**
  String get aboutTitle;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Chromatic tuner with historical temperaments'**
  String get aboutTagline;

  /// No description provided for @aboutServiceProvider.
  ///
  /// In en, this message translates to:
  /// **'Service Provider'**
  String get aboutServiceProvider;

  /// No description provided for @aboutLicense.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get aboutLicense;

  /// No description provided for @aboutLicenseBody.
  ///
  /// In en, this message translates to:
  /// **'CrispTuner source code is licensed under the Mozilla Public License 2.0. The source code is available from the repository listed below.'**
  String get aboutLicenseBody;

  /// No description provided for @aboutComponents.
  ///
  /// In en, this message translates to:
  /// **'Open Source Components'**
  String get aboutComponents;

  /// No description provided for @aboutComponentsIntro.
  ///
  /// In en, this message translates to:
  /// **'CrispTuner is built on these open source packages. The full license texts are available under “Open Source Licenses” below.'**
  String get aboutComponentsIntro;

  /// No description provided for @aboutHowItWorks.
  ///
  /// In en, this message translates to:
  /// **'How It Works'**
  String get aboutHowItWorks;

  /// No description provided for @aboutHowItWorksBody.
  ///
  /// In en, this message translates to:
  /// **'Microphone audio is captured as 16-bit PCM at 44.1 kHz and accumulated into a 4096-sample window. That window is analysed with the YIN algorithm to estimate pitch, then passed through a 5-sample median filter so the reading stays steady. The width matters: YIN can only resolve frequencies above twice the sample rate divided by the window, so a narrower window would not reach the low B of a five-string bass at 30.9 Hz.\n\nThe result is matched to the nearest note by its position on a logarithmic pitch scale, against targets computed for your concert pitch and temperament, and the deviation is shown in cents. Each temperament is derived from the sizes of the twelve fifths that define it rather than from a table of published cent values, and is then anchored so that A sounds exactly where you set it.\n\nIn parallel a Hann-windowed FFT over the most recent 2048 samples drives the spectrum display.'**
  String get aboutHowItWorksBody;

  /// No description provided for @aboutPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get aboutPrivacy;

  /// No description provided for @aboutPrivacyBody.
  ///
  /// In en, this message translates to:
  /// **'CrispTuner analyses microphone audio on your device and sends no audio. If you choose to keep audio for the next take, up to 120 seconds stay in memory for playback. You can delete the audio while keeping the note analysis. Replacing or discarding the take or closing the app clears the audio. Practice history saves only summaries you explicitly choose to keep. There are no accounts, analytics, ads or tracking. Optional model downloads are requested from Hugging Face when you confirm. Settings and saved practice summaries are kept locally.'**
  String get aboutPrivacyBody;

  /// No description provided for @aboutPrivacyPolicyLink.
  ///
  /// In en, this message translates to:
  /// **'Read the full privacy policy'**
  String get aboutPrivacyPolicyLink;

  /// No description provided for @aboutDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Disclaimer'**
  String get aboutDisclaimer;

  /// No description provided for @aboutDisclaimerBody.
  ///
  /// In en, this message translates to:
  /// **'This software is provided “as is”, without warranty of any kind. The authors are not liable for any damages arising from the use of this software.'**
  String get aboutDisclaimerBody;

  /// No description provided for @aboutSourceCode.
  ///
  /// In en, this message translates to:
  /// **'Source Code'**
  String get aboutSourceCode;

  /// No description provided for @aboutContributions.
  ///
  /// In en, this message translates to:
  /// **'Contributions welcome. Please open an issue first for major changes.'**
  String get aboutContributions;

  /// No description provided for @aboutOpenSourceLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open Source Licenses'**
  String get aboutOpenSourceLicenses;

  /// No description provided for @aboutCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get aboutCopied;

  /// Accessibility label for a chart
  ///
  /// In en, this message translates to:
  /// **'{label} visualization'**
  String visualizationLabel(String label);

  /// No description provided for @instrumentGuitar7.
  ///
  /// In en, this message translates to:
  /// **'7-string guitar'**
  String get instrumentGuitar7;

  /// No description provided for @instrumentBass5.
  ///
  /// In en, this message translates to:
  /// **'5-string bass'**
  String get instrumentBass5;

  /// No description provided for @instrumentViola.
  ///
  /// In en, this message translates to:
  /// **'Viola'**
  String get instrumentViola;

  /// No description provided for @instrumentDoubleBass.
  ///
  /// In en, this message translates to:
  /// **'Double bass'**
  String get instrumentDoubleBass;

  /// No description provided for @instrumentBanjo.
  ///
  /// In en, this message translates to:
  /// **'Banjo'**
  String get instrumentBanjo;

  /// No description provided for @instrumentLabel.
  ///
  /// In en, this message translates to:
  /// **'Instrument'**
  String get instrumentLabel;

  /// No description provided for @tuningLabel.
  ///
  /// In en, this message translates to:
  /// **'Tuning'**
  String get tuningLabel;

  /// No description provided for @tuningStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get tuningStandard;

  /// No description provided for @tuningHalfStepDown.
  ///
  /// In en, this message translates to:
  /// **'Half step down'**
  String get tuningHalfStepDown;

  /// No description provided for @tuningWholeStepDown.
  ///
  /// In en, this message translates to:
  /// **'Whole step down'**
  String get tuningWholeStepDown;

  /// No description provided for @tuningLowG.
  ///
  /// In en, this message translates to:
  /// **'Low G'**
  String get tuningLowG;

  /// No description provided for @tuningBaritone.
  ///
  /// In en, this message translates to:
  /// **'Baritone'**
  String get tuningBaritone;

  /// No description provided for @tuningDTuning.
  ///
  /// In en, this message translates to:
  /// **'D tuning'**
  String get tuningDTuning;

  /// No description provided for @tuningSolo.
  ///
  /// In en, this message translates to:
  /// **'Solo tuning'**
  String get tuningSolo;

  /// No description provided for @tuningTenor.
  ///
  /// In en, this message translates to:
  /// **'Tenor'**
  String get tuningTenor;

  /// No description provided for @tuningOctave.
  ///
  /// In en, this message translates to:
  /// **'Octave'**
  String get tuningOctave;

  /// No description provided for @tuningCrossAEAE.
  ///
  /// In en, this message translates to:
  /// **'Cross-tuning AEAE'**
  String get tuningCrossAEAE;

  /// No description provided for @tuningCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get tuningCustom;

  /// No description provided for @temperamentLabel.
  ///
  /// In en, this message translates to:
  /// **'Temperament'**
  String get temperamentLabel;

  /// No description provided for @temperamentKey.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get temperamentKey;

  /// No description provided for @temperamentEqual.
  ///
  /// In en, this message translates to:
  /// **'Equal'**
  String get temperamentEqual;

  /// No description provided for @temperamentPythagorean.
  ///
  /// In en, this message translates to:
  /// **'Pythagorean'**
  String get temperamentPythagorean;

  /// No description provided for @temperamentMeantone.
  ///
  /// In en, this message translates to:
  /// **'1/4-comma meantone'**
  String get temperamentMeantone;

  /// No description provided for @temperamentWerckmeister.
  ///
  /// In en, this message translates to:
  /// **'Werckmeister III'**
  String get temperamentWerckmeister;

  /// No description provided for @temperamentKirnberger.
  ///
  /// In en, this message translates to:
  /// **'Kirnberger III'**
  String get temperamentKirnberger;

  /// No description provided for @temperamentVallotti.
  ///
  /// In en, this message translates to:
  /// **'Vallotti'**
  String get temperamentVallotti;

  /// No description provided for @editCustomTuning.
  ///
  /// In en, this message translates to:
  /// **'Edit custom tuning'**
  String get editCustomTuning;

  /// No description provided for @customTuningTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom tuning'**
  String get customTuningTitle;

  /// No description provided for @addString.
  ///
  /// In en, this message translates to:
  /// **'Add string'**
  String get addString;

  /// No description provided for @removeString.
  ///
  /// In en, this message translates to:
  /// **'Remove string'**
  String get removeString;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @resetTuning.
  ///
  /// In en, this message translates to:
  /// **'Reset to standard'**
  String get resetTuning;

  /// Accessibility label for one string row in the custom tuning editor
  ///
  /// In en, this message translates to:
  /// **'String {n}'**
  String stringNumber(String n);

  /// Accessibility label for the raise-pitch button
  ///
  /// In en, this message translates to:
  /// **'Raise {note} a semitone'**
  String raiseSemitone(String note);

  /// Accessibility label for the lower-pitch button
  ///
  /// In en, this message translates to:
  /// **'Lower {note} a semitone'**
  String lowerSemitone(String note);

  /// Readout showing how far the current note sits from equal temperament
  ///
  /// In en, this message translates to:
  /// **'{note} {cents} ¢ vs equal'**
  String temperamentOffset(String note, String cents);

  /// Label for the setting that chooses which pitch-detection algorithm runs
  ///
  /// In en, this message translates to:
  /// **'Pitch detector'**
  String get detectorLabel;

  /// Name of the default pitch detector
  ///
  /// In en, this message translates to:
  /// **'YIN (recommended)'**
  String get detectorYin;

  /// Name of the alternative pitch detector, which reports on more frames but is wrong more often
  ///
  /// In en, this message translates to:
  /// **'MPM (more sensitive)'**
  String get detectorMpm;

  /// Name of the third pitch detector option, a spectral estimator that is measurably less accurate than YIN
  ///
  /// In en, this message translates to:
  /// **'SWIPE′ (experimental)'**
  String get detectorSwipe;

  /// Name of the fourth pitch detector option: pYIN with a streaming note model, steadier on a held note than YIN but slightly slower to respond
  ///
  /// In en, this message translates to:
  /// **'pYIN + note model (steadier on held notes)'**
  String get detectorPyinNote;

  /// Title of the panel for live and recent recognized notes
  ///
  /// In en, this message translates to:
  /// **'Note transcription'**
  String get transcriptionTitle;

  /// Label of the switch that turns polyphonic note detection on
  ///
  /// In en, this message translates to:
  /// **'Recognize notes'**
  String get transcriptionEnable;

  /// Shown in the transcription panel while it has not yet detected anything
  ///
  /// In en, this message translates to:
  /// **'Listening for notes…'**
  String get transcriptionListening;

  /// Shown instead of the chord transcription panel on the web, where the model cannot run fast enough
  ///
  /// In en, this message translates to:
  /// **'Not available in the browser'**
  String get transcriptionUnsupported;

  /// No description provided for @transcriptionIntonationHint.
  ///
  /// In en, this message translates to:
  /// **'Green notes are within your in-tune range. Tuning is measured on isolated notes.'**
  String get transcriptionIntonationHint;

  /// No description provided for @transcriptionRecentNotes.
  ///
  /// In en, this message translates to:
  /// **'Recent notes'**
  String get transcriptionRecentNotes;

  /// No description provided for @transcriptionScore.
  ///
  /// In en, this message translates to:
  /// **'Score'**
  String get transcriptionScore;

  /// No description provided for @transcriptionPianoRoll.
  ///
  /// In en, this message translates to:
  /// **'Piano roll'**
  String get transcriptionPianoRoll;

  /// No description provided for @transcriptionFinishing.
  ///
  /// In en, this message translates to:
  /// **'Analyzing the end of the take…'**
  String get transcriptionFinishing;

  /// No description provided for @transcriptionCoverage.
  ///
  /// In en, this message translates to:
  /// **'Model analyzed {percent}% of this take.'**
  String transcriptionCoverage(int percent);

  /// No description provided for @rollPrevious.
  ///
  /// In en, this message translates to:
  /// **'Earlier notes'**
  String get rollPrevious;

  /// No description provided for @rollNext.
  ///
  /// In en, this message translates to:
  /// **'Later notes'**
  String get rollNext;

  /// No description provided for @rollFollow.
  ///
  /// In en, this message translates to:
  /// **'Follow take or playback'**
  String get rollFollow;

  /// No description provided for @rollTimeWindow.
  ///
  /// In en, this message translates to:
  /// **'Visible time window'**
  String get rollTimeWindow;

  /// No description provided for @rollNoNotes.
  ///
  /// In en, this message translates to:
  /// **'No recognized notes in this interval.'**
  String get rollNoNotes;

  /// No description provided for @rollUncertainPitch.
  ///
  /// In en, this message translates to:
  /// **'Uncertain pitch'**
  String get rollUncertainPitch;

  /// No description provided for @rollRange.
  ///
  /// In en, this message translates to:
  /// **'{start}–{end} s'**
  String rollRange(int start, int end);

  /// No description provided for @rollNoteTiming.
  ///
  /// In en, this message translates to:
  /// **'Starts at {start} s. Duration {duration} s.'**
  String rollNoteTiming(String start, String duration);

  /// No description provided for @practicePause.
  ///
  /// In en, this message translates to:
  /// **'Pause take'**
  String get practicePause;

  /// No description provided for @practiceResume.
  ///
  /// In en, this message translates to:
  /// **'Resume take'**
  String get practiceResume;

  /// No description provided for @practiceFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish take'**
  String get practiceFinish;

  /// No description provided for @practiceReplay.
  ///
  /// In en, this message translates to:
  /// **'Play synthesized notes'**
  String get practiceReplay;

  /// No description provided for @practicePlayFromNote.
  ///
  /// In en, this message translates to:
  /// **'Play from {note}'**
  String practicePlayFromNote(String note);

  /// No description provided for @practicePlayOriginalFromNote.
  ///
  /// In en, this message translates to:
  /// **'Play original audio from {note}'**
  String practicePlayOriginalFromNote(String note);

  /// No description provided for @practiceStopReplay.
  ///
  /// In en, this message translates to:
  /// **'Stop playback'**
  String get practiceStopReplay;

  /// No description provided for @practiceDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard take'**
  String get practiceDiscard;

  /// No description provided for @practiceKeepAudio.
  ///
  /// In en, this message translates to:
  /// **'Keep audio in memory for next take (up to {seconds} s)'**
  String practiceKeepAudio(int seconds);

  /// No description provided for @practiceRecordingAudio.
  ///
  /// In en, this message translates to:
  /// **'Keeping audio for replay'**
  String get practiceRecordingAudio;

  /// No description provided for @practiceAudioLimit.
  ///
  /// In en, this message translates to:
  /// **'Kept the first {seconds} seconds for replay'**
  String practiceAudioLimit(int seconds);

  /// No description provided for @practicePlayOriginal.
  ///
  /// In en, this message translates to:
  /// **'Play original audio'**
  String get practicePlayOriginal;

  /// No description provided for @practiceDeleteAudio.
  ///
  /// In en, this message translates to:
  /// **'Delete take audio'**
  String get practiceDeleteAudio;

  /// No description provided for @practiceAudioPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not play this take’s audio.'**
  String get practiceAudioPlaybackFailed;

  /// No description provided for @practiceHistoryLimit.
  ///
  /// In en, this message translates to:
  /// **'Keeps the {count} newest saved takes'**
  String practiceHistoryLimit(int count);

  /// No description provided for @practiceHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Practice history'**
  String get practiceHistoryTitle;

  /// No description provided for @practiceHistorySave.
  ///
  /// In en, this message translates to:
  /// **'Save to practice history'**
  String get practiceHistorySave;

  /// No description provided for @practiceHistorySaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to history'**
  String get practiceHistorySaved;

  /// No description provided for @practiceHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No saved takes. To keep a summary, choose Save to practice history after a take.'**
  String get practiceHistoryEmpty;

  /// No description provided for @practiceHistoryFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not access practice history.'**
  String get practiceHistoryFailed;

  /// No description provided for @practiceHistoryDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete this saved summary?'**
  String get practiceHistoryDelete;

  /// No description provided for @practiceHistoryDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete summary'**
  String get practiceHistoryDeleteAction;

  /// No description provided for @practiceHistoryExport.
  ///
  /// In en, this message translates to:
  /// **'Export practice history'**
  String get practiceHistoryExport;

  /// No description provided for @practiceHistoryFreeTake.
  ///
  /// In en, this message translates to:
  /// **'Free practice'**
  String get practiceHistoryFreeTake;

  /// No description provided for @practiceHistoryOpenPassage.
  ///
  /// In en, this message translates to:
  /// **'Open saved passage'**
  String get practiceHistoryOpenPassage;

  /// No description provided for @practiceHistoryPassageStart.
  ///
  /// In en, this message translates to:
  /// **'From reference note {start}'**
  String practiceHistoryPassageStart(int start);

  /// No description provided for @practiceHistoryPassageRange.
  ///
  /// In en, this message translates to:
  /// **'Reference notes {start}–{end}'**
  String practiceHistoryPassageRange(int start, int end);

  /// No description provided for @practiceHistoryMeasured.
  ///
  /// In en, this message translates to:
  /// **'{measured} of {total} notes measured'**
  String practiceHistoryMeasured(int measured, int total);

  /// No description provided for @practiceHistoryWithin.
  ///
  /// In en, this message translates to:
  /// **'{count} within ±{tolerance}¢'**
  String practiceHistoryWithin(int count, int tolerance);

  /// No description provided for @practiceHistoryAverage.
  ///
  /// In en, this message translates to:
  /// **'Mean absolute deviation {cents}¢'**
  String practiceHistoryAverage(String cents);

  /// No description provided for @practiceHistoryTrend.
  ///
  /// In en, this message translates to:
  /// **'Mean absolute deviation was {before}¢, now {current}¢'**
  String practiceHistoryTrend(String before, String current);

  /// No description provided for @practiceExport.
  ///
  /// In en, this message translates to:
  /// **'Export take'**
  String get practiceExport;

  /// No description provided for @practiceExportPitchTrace.
  ///
  /// In en, this message translates to:
  /// **'Pitch trace (CSV)'**
  String get practiceExportPitchTrace;

  /// No description provided for @practiceExportModelTrace.
  ///
  /// In en, this message translates to:
  /// **'Basic Pitch trace (JSONL)'**
  String get practiceExportModelTrace;

  /// No description provided for @practiceKeepModelTrace.
  ///
  /// In en, this message translates to:
  /// **'Keep Basic Pitch trace for next take'**
  String get practiceKeepModelTrace;

  /// No description provided for @practiceKeepModelTraceDescription.
  ///
  /// In en, this message translates to:
  /// **'Keep up to {count} analyzed windows in memory for diagnostic export.'**
  String practiceKeepModelTraceDescription(int count);

  /// No description provided for @practiceKeepSoloModelScore.
  ///
  /// In en, this message translates to:
  /// **'Prepare solo model score for next take'**
  String get practiceKeepSoloModelScore;

  /// No description provided for @practiceKeepSoloModelScoreDescription.
  ///
  /// In en, this message translates to:
  /// **'Use Basic Pitch and audio attacks to review one sounding note at a time.'**
  String get practiceKeepSoloModelScoreDescription;

  /// No description provided for @practiceExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the take.'**
  String get practiceExportFailed;

  /// No description provided for @practiceImportReference.
  ///
  /// In en, this message translates to:
  /// **'Import reference score'**
  String get practiceImportReference;

  /// No description provided for @practiceViewReference.
  ///
  /// In en, this message translates to:
  /// **'View reference'**
  String get practiceViewReference;

  /// No description provided for @practicePreviewReference.
  ///
  /// In en, this message translates to:
  /// **'Play reference melody'**
  String get practicePreviewReference;

  /// No description provided for @practicePreviewSpeed.
  ///
  /// In en, this message translates to:
  /// **'Reference playback speed'**
  String get practicePreviewSpeed;

  /// No description provided for @practicePreviewLoop.
  ///
  /// In en, this message translates to:
  /// **'Loop preview'**
  String get practicePreviewLoop;

  /// No description provided for @practicePreviewClearStart.
  ///
  /// In en, this message translates to:
  /// **'Clear preview start note'**
  String get practicePreviewClearStart;

  /// No description provided for @practicePreviewSetEnd.
  ///
  /// In en, this message translates to:
  /// **'Set end note'**
  String get practicePreviewSetEnd;

  /// No description provided for @practicePreviewChooseEnd.
  ///
  /// In en, this message translates to:
  /// **'Tap an end note at or after the start.'**
  String get practicePreviewChooseEnd;

  /// No description provided for @practicePreviewEndAt.
  ///
  /// In en, this message translates to:
  /// **'End at {note}'**
  String practicePreviewEndAt(String note);

  /// No description provided for @practicePreviewClearEnd.
  ///
  /// In en, this message translates to:
  /// **'Clear end note'**
  String get practicePreviewClearEnd;

  /// No description provided for @practicePreviewAttack.
  ///
  /// In en, this message translates to:
  /// **'Playing {note} · {index}/{count}'**
  String practicePreviewAttack(String note, int index, int count);

  /// No description provided for @practicePreviewRest.
  ///
  /// In en, this message translates to:
  /// **'Rest'**
  String get practicePreviewRest;

  /// No description provided for @practiceRemoveReference.
  ///
  /// In en, this message translates to:
  /// **'Remove reference'**
  String get practiceRemoveReference;

  /// No description provided for @practiceImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this score. Choose a supported notation file up to 1 MB, such as MusicXML, MIDI, or ABC.'**
  String get practiceImportFailed;

  /// No description provided for @practiceComparison.
  ///
  /// In en, this message translates to:
  /// **'Compare with take'**
  String get practiceComparison;

  /// No description provided for @practiceComparisonFromNote.
  ///
  /// In en, this message translates to:
  /// **'Comparing from {note}'**
  String practiceComparisonFromNote(String note);

  /// No description provided for @practiceComparisonNoteRange.
  ///
  /// In en, this message translates to:
  /// **'Comparing {startNote} through {endNote}'**
  String practiceComparisonNoteRange(String startNote, String endNote);

  /// No description provided for @practiceRetryPassage.
  ///
  /// In en, this message translates to:
  /// **'Start another take of this passage'**
  String get practiceRetryPassage;

  /// No description provided for @practiceHearReferencePassage.
  ///
  /// In en, this message translates to:
  /// **'Hear reference passage'**
  String get practiceHearReferencePassage;

  /// No description provided for @practiceComparisonPitchIssues.
  ///
  /// In en, this message translates to:
  /// **'Pitch issues only'**
  String get practiceComparisonPitchIssues;

  /// No description provided for @practiceComparisonTimingIssues.
  ///
  /// In en, this message translates to:
  /// **'Timing issues only'**
  String get practiceComparisonTimingIssues;

  /// No description provided for @practiceComparisonTimingThreshold.
  ///
  /// In en, this message translates to:
  /// **'Show timing differences over {threshold} ms'**
  String practiceComparisonTimingThreshold(int threshold);

  /// No description provided for @practiceComparisonNoTimingIssues.
  ///
  /// In en, this message translates to:
  /// **'No measured timing differences over {threshold} ms.'**
  String practiceComparisonNoTimingIssues(int threshold);

  /// No description provided for @practiceComparisonTimingUnavailable.
  ///
  /// In en, this message translates to:
  /// **'A timing estimate needs a matched note before and after.'**
  String get practiceComparisonTimingUnavailable;

  /// No description provided for @practiceComparisonNoPitchIssues.
  ///
  /// In en, this message translates to:
  /// **'No pitch issues found in the assessed notes.'**
  String get practiceComparisonNoPitchIssues;

  /// No description provided for @practiceComparisonUsesEditedScore.
  ///
  /// In en, this message translates to:
  /// **'Comparing the edited score'**
  String get practiceComparisonUsesEditedScore;

  /// No description provided for @practiceComparisonUsesAssistedScore.
  ///
  /// In en, this message translates to:
  /// **'Comparing the assisted score'**
  String get practiceComparisonUsesAssistedScore;

  /// No description provided for @practiceComparisonUsesSoloModelScore.
  ///
  /// In en, this message translates to:
  /// **'Comparing the solo model score'**
  String get practiceComparisonUsesSoloModelScore;

  /// No description provided for @practiceComparisonUsesTrimmedTails.
  ///
  /// In en, this message translates to:
  /// **'Comparing the score with trimmed tails'**
  String get practiceComparisonUsesTrimmedTails;

  /// No description provided for @practiceComparisonUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Comparison requires a single melody within the practice length limit.'**
  String get practiceComparisonUnavailable;

  /// No description provided for @practiceComparisonSummary.
  ///
  /// In en, this message translates to:
  /// **'{matched} matched · {wrong} different · {missed} missed · {added} added · {unassessed} unassessed'**
  String practiceComparisonSummary(
      int matched, int wrong, int missed, int added, int unassessed);

  /// No description provided for @practiceComparisonWrong.
  ///
  /// In en, this message translates to:
  /// **'Expected {expected}, heard {played}'**
  String practiceComparisonWrong(String expected, String played);

  /// No description provided for @practiceComparisonMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed {note}'**
  String practiceComparisonMissed(String note);

  /// No description provided for @practiceComparisonAdded.
  ///
  /// In en, this message translates to:
  /// **'Added {note}'**
  String practiceComparisonAdded(String note);

  /// No description provided for @practiceComparisonUnassessed.
  ///
  /// In en, this message translates to:
  /// **'Unassessed {note}'**
  String practiceComparisonUnassessed(String note);

  /// No description provided for @practiceComparisonEarly.
  ///
  /// In en, this message translates to:
  /// **'{milliseconds} ms early'**
  String practiceComparisonEarly(int milliseconds);

  /// No description provided for @practiceComparisonLate.
  ///
  /// In en, this message translates to:
  /// **'{milliseconds} ms late'**
  String practiceComparisonLate(int milliseconds);

  /// No description provided for @practiceComparisonReferenceAttack.
  ///
  /// In en, this message translates to:
  /// **'Reference attack {index} of {count} · {result}'**
  String practiceComparisonReferenceAttack(int index, int count, String result);

  /// No description provided for @practiceComparisonOnBeat.
  ///
  /// In en, this message translates to:
  /// **'On time'**
  String get practiceComparisonOnBeat;

  /// No description provided for @practiceFollowRepeats.
  ///
  /// In en, this message translates to:
  /// **'Follow repeats'**
  String get practiceFollowRepeats;

  /// No description provided for @practiceExercises.
  ///
  /// In en, this message translates to:
  /// **'Exercises'**
  String get practiceExercises;

  /// No description provided for @practiceFirstPositionFingering.
  ///
  /// In en, this message translates to:
  /// **'First-position fingering'**
  String get practiceFirstPositionFingering;

  /// No description provided for @practiceBassFingering.
  ///
  /// In en, this message translates to:
  /// **'Double bass fingering'**
  String get practiceBassFingering;

  /// No description provided for @practiceBassHalfPosition.
  ///
  /// In en, this message translates to:
  /// **'(half position)'**
  String get practiceBassHalfPosition;

  /// No description provided for @practiceBassScaleInstructions.
  ///
  /// In en, this message translates to:
  /// **'Play up and down in half and first position.'**
  String get practiceBassScaleInstructions;

  /// No description provided for @practiceBassWrittenOctave.
  ///
  /// In en, this message translates to:
  /// **'The staff is written one octave above the sound. Pitch feedback shows sounding notes.'**
  String get practiceBassWrittenOctave;

  /// No description provided for @practiceMajorScale.
  ///
  /// In en, this message translates to:
  /// **'{note} major scale'**
  String practiceMajorScale(String note);

  /// No description provided for @practiceNaturalMinorScale.
  ///
  /// In en, this message translates to:
  /// **'{note} natural minor scale'**
  String practiceNaturalMinorScale(String note);

  /// No description provided for @practiceHarmonicMinorScale.
  ///
  /// In en, this message translates to:
  /// **'{note} harmonic minor scale'**
  String practiceHarmonicMinorScale(String note);

  /// No description provided for @practiceMelodicMinorScale.
  ///
  /// In en, this message translates to:
  /// **'{note} melodic minor scale'**
  String practiceMelodicMinorScale(String note);

  /// No description provided for @practiceIntervalsFrom.
  ///
  /// In en, this message translates to:
  /// **'Intervals from {note}'**
  String practiceIntervalsFrom(String note);

  /// No description provided for @practiceIntervalsFromInstructions.
  ///
  /// In en, this message translates to:
  /// **'Return to the open {note} string before each interval.'**
  String practiceIntervalsFromInstructions(String note);

  /// No description provided for @practiceStartExercise.
  ///
  /// In en, this message translates to:
  /// **'Start exercise'**
  String get practiceStartExercise;

  /// No description provided for @practiceStartExerciseFromNote.
  ///
  /// In en, this message translates to:
  /// **'Start exercise from {note}'**
  String practiceStartExerciseFromNote(String note);

  /// No description provided for @celloOpenStrings.
  ///
  /// In en, this message translates to:
  /// **'Open strings'**
  String get celloOpenStrings;

  /// No description provided for @celloMelodicMinorInstructions.
  ///
  /// In en, this message translates to:
  /// **'Raise the sixth and seventh degrees on the way up. Lower them on the way down.'**
  String get celloMelodicMinorInstructions;

  /// No description provided for @practiceAdventInstructions.
  ///
  /// In en, this message translates to:
  /// **'Play the melody as a solo. Change key or octave with the semitone controls.'**
  String get practiceAdventInstructions;

  /// No description provided for @practiceTransposeDown.
  ///
  /// In en, this message translates to:
  /// **'Transpose down a semitone'**
  String get practiceTransposeDown;

  /// No description provided for @practiceScaleTonic.
  ///
  /// In en, this message translates to:
  /// **'Scale tonic'**
  String get practiceScaleTonic;

  /// No description provided for @practiceTransposeUp.
  ///
  /// In en, this message translates to:
  /// **'Transpose up a semitone'**
  String get practiceTransposeUp;

  /// No description provided for @practiceTransposeValue.
  ///
  /// In en, this message translates to:
  /// **'{value} semitones'**
  String practiceTransposeValue(String value);

  /// No description provided for @practiceCelloFingering.
  ///
  /// In en, this message translates to:
  /// **'Cello fingering'**
  String get practiceCelloFingering;

  /// No description provided for @practiceCelloOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'—'**
  String get practiceCelloOutOfRange;

  /// No description provided for @practicePlayTarget.
  ///
  /// In en, this message translates to:
  /// **'Play {note}'**
  String practicePlayTarget(String note);

  /// No description provided for @practiceWaitingForStablePitch.
  ///
  /// In en, this message translates to:
  /// **'Sound heard · waiting for a stable pitch'**
  String get practiceWaitingForStablePitch;

  /// No description provided for @practiceTargetReading.
  ///
  /// In en, this message translates to:
  /// **'{status} · {cents}'**
  String practiceTargetReading(String status, String cents);

  /// No description provided for @practiceWrongTarget.
  ///
  /// In en, this message translates to:
  /// **'Heard {note}'**
  String practiceWrongTarget(String note);

  /// No description provided for @practicePreviousTarget.
  ///
  /// In en, this message translates to:
  /// **'Previous target note'**
  String get practicePreviousTarget;

  /// No description provided for @practiceNextTarget.
  ///
  /// In en, this message translates to:
  /// **'Next target note'**
  String get practiceNextTarget;

  /// No description provided for @practiceHoldTarget.
  ///
  /// In en, this message translates to:
  /// **'Hold target'**
  String get practiceHoldTarget;

  /// No description provided for @practiceLiveTarget.
  ///
  /// In en, this message translates to:
  /// **'Target {note} · {index}/{count}'**
  String practiceLiveTarget(String note, int index, int count);

  /// No description provided for @practiceOpenString.
  ///
  /// In en, this message translates to:
  /// **'Open {string} string'**
  String practiceOpenString(String string);

  /// No description provided for @practiceFingerOnString.
  ///
  /// In en, this message translates to:
  /// **'{string} string · finger {finger} on {note} {position}'**
  String practiceFingerOnString(
      String string, int finger, String note, String position);

  /// No description provided for @practiceThumbPosition.
  ///
  /// In en, this message translates to:
  /// **'(thumb position)'**
  String get practiceThumbPosition;

  /// No description provided for @practiceOpenReceived.
  ///
  /// In en, this message translates to:
  /// **'Open received score'**
  String get practiceOpenReceived;

  /// No description provided for @celloStringCrossings.
  ///
  /// In en, this message translates to:
  /// **'String crossings'**
  String get celloStringCrossings;

  /// No description provided for @celloRepeatedBows.
  ///
  /// In en, this message translates to:
  /// **'Repeated bows'**
  String get celloRepeatedBows;

  /// No description provided for @celloSustainedNotes.
  ///
  /// In en, this message translates to:
  /// **'Sustained notes'**
  String get celloSustainedNotes;

  /// No description provided for @celloOpenStringsInstructions.
  ///
  /// In en, this message translates to:
  /// **'Play the open strings from low to high and back down.'**
  String get celloOpenStringsInstructions;

  /// No description provided for @celloScaleInstructions.
  ///
  /// In en, this message translates to:
  /// **'Play up and down in first position.'**
  String get celloScaleInstructions;

  /// No description provided for @celloStringCrossingsInstructions.
  ///
  /// In en, this message translates to:
  /// **'Alternate between adjacent open strings.'**
  String get celloStringCrossingsInstructions;

  /// No description provided for @celloRepeatedBowsInstructions.
  ///
  /// In en, this message translates to:
  /// **'Use a separate bow stroke for each eighth note.'**
  String get celloRepeatedBowsInstructions;

  /// No description provided for @celloSustainedNotesInstructions.
  ///
  /// In en, this message translates to:
  /// **'Hold each note for four beats. Rest for four beats between notes.'**
  String get celloSustainedNotesInstructions;

  /// No description provided for @practiceComparisonShorter.
  ///
  /// In en, this message translates to:
  /// **'Held {milliseconds} ms shorter'**
  String practiceComparisonShorter(int milliseconds);

  /// No description provided for @practiceComparisonLonger.
  ///
  /// In en, this message translates to:
  /// **'Held {milliseconds} ms longer'**
  String practiceComparisonLonger(int milliseconds);

  /// No description provided for @practiceComparisonOnLength.
  ///
  /// In en, this message translates to:
  /// **'Length on target'**
  String get practiceComparisonOnLength;

  /// No description provided for @practiceReferenceStaff.
  ///
  /// In en, this message translates to:
  /// **'Staff {number} {instrument}'**
  String practiceReferenceStaff(int number, String instrument);

  /// No description provided for @practiceLimit.
  ///
  /// In en, this message translates to:
  /// **'10-minute take limit reached.'**
  String get practiceLimit;

  /// No description provided for @transcriptionScoreStop.
  ///
  /// In en, this message translates to:
  /// **'Stop listening to see the score.'**
  String get transcriptionScoreStop;

  /// No description provided for @transcriptionScoreGrid.
  ///
  /// In en, this message translates to:
  /// **'Quarter-note tempo'**
  String get transcriptionScoreGrid;

  /// No description provided for @practiceScoreMeter.
  ///
  /// In en, this message translates to:
  /// **'Meter'**
  String get practiceScoreMeter;

  /// No description provided for @practiceUseSuggestedMeter.
  ///
  /// In en, this message translates to:
  /// **'Use suggested meter ({meter})'**
  String practiceUseSuggestedMeter(String meter);

  /// No description provided for @practiceScoreClef.
  ///
  /// In en, this message translates to:
  /// **'Clef'**
  String get practiceScoreClef;

  /// No description provided for @practiceScoreKey.
  ///
  /// In en, this message translates to:
  /// **'Key signature'**
  String get practiceScoreKey;

  /// No description provided for @practiceAssistedScore.
  ///
  /// In en, this message translates to:
  /// **'Assisted score'**
  String get practiceAssistedScore;

  /// No description provided for @practiceSoloModelScore.
  ///
  /// In en, this message translates to:
  /// **'Solo model score'**
  String get practiceSoloModelScore;

  /// No description provided for @practiceSoloModelScorePreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing solo score…'**
  String get practiceSoloModelScorePreparing;

  /// No description provided for @practiceSoloModelScoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the solo model score.'**
  String get practiceSoloModelScoreFailed;

  /// No description provided for @practiceTrimmedTails.
  ///
  /// In en, this message translates to:
  /// **'Trim stale tails'**
  String get practiceTrimmedTails;

  /// No description provided for @practiceTrimTailsPreparing.
  ///
  /// In en, this message translates to:
  /// **'Checking note endings…'**
  String get practiceTrimTailsPreparing;

  /// No description provided for @practiceTrimTailsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check the note endings.'**
  String get practiceTrimTailsFailed;

  /// No description provided for @practiceTrimmedTailCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No note endings shortened} =1{1 note ending shortened} other{{count} note endings shortened}}'**
  String practiceTrimmedTailCount(int count);

  /// No description provided for @practiceBasicPitchScoreSettings.
  ///
  /// In en, this message translates to:
  /// **'Basic Pitch · Overlap trimming {trimming} · {recovery, select, on {Weak attack recovery on} other {Weak attack recovery off}}'**
  String practiceBasicPitchScoreSettings(String trimming, String recovery);

  /// No description provided for @practiceUseSuggestedKey.
  ///
  /// In en, this message translates to:
  /// **'Use suggested key signature ({signature})'**
  String practiceUseSuggestedKey(String signature);

  /// No description provided for @practiceRemoveScoreNote.
  ///
  /// In en, this message translates to:
  /// **'Remove {note} from score'**
  String practiceRemoveScoreNote(String note);

  /// No description provided for @practiceCorrectScorePitch.
  ///
  /// In en, this message translates to:
  /// **'Correct pitch for {note}'**
  String practiceCorrectScorePitch(String note);

  /// No description provided for @practiceCorrectScoreDuration.
  ///
  /// In en, this message translates to:
  /// **'Correct duration for {note}'**
  String practiceCorrectScoreDuration(String note);

  /// No description provided for @practiceLengthSixteenth.
  ///
  /// In en, this message translates to:
  /// **'Sixteenth note'**
  String get practiceLengthSixteenth;

  /// No description provided for @practiceLengthEighth.
  ///
  /// In en, this message translates to:
  /// **'Eighth note'**
  String get practiceLengthEighth;

  /// No description provided for @practiceLengthDottedEighth.
  ///
  /// In en, this message translates to:
  /// **'Dotted eighth note'**
  String get practiceLengthDottedEighth;

  /// No description provided for @practiceLengthQuarter.
  ///
  /// In en, this message translates to:
  /// **'Quarter note'**
  String get practiceLengthQuarter;

  /// No description provided for @practiceLengthDottedQuarter.
  ///
  /// In en, this message translates to:
  /// **'Dotted quarter note'**
  String get practiceLengthDottedQuarter;

  /// No description provided for @practiceLengthHalf.
  ///
  /// In en, this message translates to:
  /// **'Half note'**
  String get practiceLengthHalf;

  /// No description provided for @practiceLengthDottedHalf.
  ///
  /// In en, this message translates to:
  /// **'Dotted half note'**
  String get practiceLengthDottedHalf;

  /// No description provided for @practiceLengthWhole.
  ///
  /// In en, this message translates to:
  /// **'Whole note'**
  String get practiceLengthWhole;

  /// No description provided for @practiceLengthCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current duration'**
  String get practiceLengthCurrent;

  /// No description provided for @practiceUndoScoreEdit.
  ///
  /// In en, this message translates to:
  /// **'Undo score edit'**
  String get practiceUndoScoreEdit;

  /// No description provided for @practiceScoreEmpty.
  ///
  /// In en, this message translates to:
  /// **'No notes in the score.'**
  String get practiceScoreEmpty;

  /// No description provided for @practiceClefAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get practiceClefAutomatic;

  /// No description provided for @practiceClefBass.
  ///
  /// In en, this message translates to:
  /// **'Bass clef'**
  String get practiceClefBass;

  /// No description provided for @practiceClefTenor.
  ///
  /// In en, this message translates to:
  /// **'Tenor clef'**
  String get practiceClefTenor;

  /// No description provided for @practiceClefAlto.
  ///
  /// In en, this message translates to:
  /// **'Alto clef'**
  String get practiceClefAlto;

  /// No description provided for @practiceClefTreble.
  ///
  /// In en, this message translates to:
  /// **'Treble clef'**
  String get practiceClefTreble;

  /// No description provided for @practiceKeyNoAccidentals.
  ///
  /// In en, this message translates to:
  /// **'No sharps or flats'**
  String get practiceKeyNoAccidentals;

  /// No description provided for @transcriptionScoreBpm.
  ///
  /// In en, this message translates to:
  /// **'{bpm} BPM'**
  String transcriptionScoreBpm(int bpm);

  /// No description provided for @transcriptionShowCents.
  ///
  /// In en, this message translates to:
  /// **'Show cents'**
  String get transcriptionShowCents;

  /// No description provided for @transcriptionUnmeasured.
  ///
  /// In en, this message translates to:
  /// **'Tuning unavailable'**
  String get transcriptionUnmeasured;

  /// No description provided for @noteMetricsTitle.
  ///
  /// In en, this message translates to:
  /// **'Note intonation'**
  String get noteMetricsTitle;

  /// No description provided for @noteMetricsContour.
  ///
  /// In en, this message translates to:
  /// **'Measured pitch contour in cents'**
  String get noteMetricsContour;

  /// No description provided for @noteMetricsTarget.
  ///
  /// In en, this message translates to:
  /// **'Take tuning target'**
  String get noteMetricsTarget;

  /// No description provided for @noteMetricsCenter.
  ///
  /// In en, this message translates to:
  /// **'Median deviation'**
  String get noteMetricsCenter;

  /// No description provided for @noteMetricsSpread.
  ///
  /// In en, this message translates to:
  /// **'Pitch spread (10th–90th percentile)'**
  String get noteMetricsSpread;

  /// No description provided for @noteMetricsInRange.
  ///
  /// In en, this message translates to:
  /// **'Measured time within ±{cents}¢'**
  String noteMetricsInRange(int cents);

  /// No description provided for @noteMetricsMeasured.
  ///
  /// In en, this message translates to:
  /// **'Measured duration'**
  String get noteMetricsMeasured;

  /// No description provided for @noteMetricsSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String noteMetricsSeconds(String seconds);

  /// No description provided for @noteMetricsStable.
  ///
  /// In en, this message translates to:
  /// **'Time to hold within range'**
  String get noteMetricsStable;

  /// No description provided for @noteMetricsNoStable.
  ///
  /// In en, this message translates to:
  /// **'No 100 ms hold'**
  String get noteMetricsNoStable;

  /// No description provided for @noteMetricsDrift.
  ///
  /// In en, this message translates to:
  /// **'Drift from first to last third'**
  String get noteMetricsDrift;

  /// No description provided for @noteMetricsVibrato.
  ///
  /// In en, this message translates to:
  /// **'Vibrato rate and width'**
  String get noteMetricsVibrato;

  /// No description provided for @noteMetricsNeedIsolated.
  ///
  /// In en, this message translates to:
  /// **'This note needs at least three reliable pitch readings while sounding alone.'**
  String get noteMetricsNeedIsolated;

  /// Signed pitch deviation in cents shown alongside a recognized note
  ///
  /// In en, this message translates to:
  /// **'{cents}¢'**
  String transcriptionCentsValue(String cents);

  /// Label for the setting that re-measures each detected pitch for higher precision and a less jittery needle
  ///
  /// In en, this message translates to:
  /// **'Steadier reading'**
  String get refinementLabel;

  /// One-line explanation of the steadier-reading setting
  ///
  /// In en, this message translates to:
  /// **'Re-measures every reading for a steadier, more precise needle. Costs a little more processing.'**
  String get refinementDescription;

  /// Label for the setting that chooses which note-transcription model runs
  ///
  /// In en, this message translates to:
  /// **'Transcription method'**
  String get transcriptionModelLabel;

  /// No description provided for @transcriptionModelHumming.
  ///
  /// In en, this message translates to:
  /// **'Humming / singing'**
  String get transcriptionModelHumming;

  /// No description provided for @transcriptionModelAboutHumming.
  ///
  /// In en, this message translates to:
  /// **'Tracks one voice through quiet hums and pitch slides. No download.'**
  String get transcriptionModelAboutHumming;

  /// No description provided for @settingsReset.
  ///
  /// In en, this message translates to:
  /// **'Reset to defaults'**
  String get settingsReset;

  /// No description provided for @settingsTuner.
  ///
  /// In en, this message translates to:
  /// **'Tuner'**
  String get settingsTuner;

  /// No description provided for @settingsReferenceSound.
  ///
  /// In en, this message translates to:
  /// **'Reference tone'**
  String get settingsReferenceSound;

  /// No description provided for @settingsPitchDetection.
  ///
  /// In en, this message translates to:
  /// **'Pitch detection'**
  String get settingsPitchDetection;

  /// No description provided for @referenceLoadInstrument.
  ///
  /// In en, this message translates to:
  /// **'Load SoundFont/WAV'**
  String get referenceLoadInstrument;

  /// No description provided for @referenceLoadingInstrument.
  ///
  /// In en, this message translates to:
  /// **'Loading sound…'**
  String get referenceLoadingInstrument;

  /// No description provided for @referenceLoadInstrumentFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the sound. Choose an SF2 SoundFont or a 16-bit PCM WAV file.'**
  String get referenceLoadInstrumentFailed;

  /// No description provided for @referenceSoundFontPreset.
  ///
  /// In en, this message translates to:
  /// **'SoundFont preset'**
  String get referenceSoundFontPreset;

  /// No description provided for @referenceSampleRoot.
  ///
  /// In en, this message translates to:
  /// **'Original note of the sample'**
  String get referenceSampleRoot;

  /// No description provided for @referenceLoadBuiltInBank.
  ///
  /// In en, this message translates to:
  /// **'Load Instruments'**
  String get referenceLoadBuiltInBank;

  /// No description provided for @referenceLoadBuiltInBankFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the built-in reference instruments.'**
  String get referenceLoadBuiltInBankFailed;

  /// No description provided for @referencePreview.
  ///
  /// In en, this message translates to:
  /// **'Play A4'**
  String get referencePreview;

  /// No description provided for @referenceStopPreview.
  ///
  /// In en, this message translates to:
  /// **'Stop A4'**
  String get referenceStopPreview;

  /// No description provided for @referenceTone.
  ///
  /// In en, this message translates to:
  /// **'Sound source'**
  String get referenceTone;

  /// No description provided for @referenceToneSine.
  ///
  /// In en, this message translates to:
  /// **'Sine'**
  String get referenceToneSine;

  /// No description provided for @referenceToneTriangle.
  ///
  /// In en, this message translates to:
  /// **'Triangle'**
  String get referenceToneTriangle;

  /// No description provided for @referenceToneOrgan.
  ///
  /// In en, this message translates to:
  /// **'Soft organ'**
  String get referenceToneOrgan;

  /// No description provided for @transcriptionModelSolo.
  ///
  /// In en, this message translates to:
  /// **'Solo instrument'**
  String get transcriptionModelSolo;

  /// No description provided for @transcriptionModelAboutSolo.
  ///
  /// In en, this message translates to:
  /// **'Tracks one note at a time with the selected pitch detector. No download.'**
  String get transcriptionModelAboutSolo;

  /// The default transcription model, which ships with the app and needs no download
  ///
  /// In en, this message translates to:
  /// **'Basic Pitch (built-in)'**
  String get transcriptionModelBuiltIn;

  /// No description provided for @transcriptionModelAboutBuiltIn.
  ///
  /// In en, this message translates to:
  /// **'Recognizes overlapping notes on-device. No download.'**
  String get transcriptionModelAboutBuiltIn;

  /// No description provided for @transcriptionTrimOverlaps.
  ///
  /// In en, this message translates to:
  /// **'Overlap trimming'**
  String get transcriptionTrimOverlaps;

  /// No description provided for @transcriptionTrimOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get transcriptionTrimOff;

  /// No description provided for @transcriptionTrimModerate.
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get transcriptionTrimModerate;

  /// No description provided for @transcriptionTrimStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get transcriptionTrimStrong;

  /// No description provided for @transcriptionAssistAttacks.
  ///
  /// In en, this message translates to:
  /// **'Recover weak note attacks'**
  String get transcriptionAssistAttacks;

  /// No description provided for @transcriptionAssistAttacksDescription.
  ///
  /// In en, this message translates to:
  /// **'Recovers some notes when the model finds a clear attack and a weaker pitch signal.'**
  String get transcriptionAssistAttacksDescription;

  /// No description provided for @transcriptionTrimOverlapsDescription.
  ///
  /// In en, this message translates to:
  /// **'Shortens weak note endings when another pitch is strong. Try it if your score shows extra chords.'**
  String get transcriptionTrimOverlapsDescription;

  /// How much a transcription model weighs; it is fetched over the network the first time it is used
  ///
  /// In en, this message translates to:
  /// **'{size} MB download'**
  String transcriptionModelDownloadSize(String size);

  /// Title of the dialog that asks before downloading a transcription model
  ///
  /// In en, this message translates to:
  /// **'Download {model}?'**
  String transcriptionModelDownloadTitle(String model);

  /// Body of the dialog that asks before downloading a transcription model
  ///
  /// In en, this message translates to:
  /// **'{size} MB from Hugging Face (huggingface.co). It is downloaded once and kept on this device. The request for the file is the only thing sent; no audio or settings leave the device.'**
  String transcriptionModelDownloadBody(String size);

  /// Button that starts downloading a transcription model
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get transcriptionModelDownloadConfirm;

  /// Button that dismisses the download dialog, or stops a download in progress
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get transcriptionModelDownloadCancel;

  /// Progress of a transcription model download
  ///
  /// In en, this message translates to:
  /// **'Downloading {model}: {received} of {total} MB'**
  String transcriptionModelDownloading(
      String model, String received, String total);

  /// Shown instead of the download size once a transcription model has been downloaded
  ///
  /// In en, this message translates to:
  /// **'on this device'**
  String get transcriptionModelOnDevice;

  /// Button that deletes the selected downloaded transcription model from the device
  ///
  /// In en, this message translates to:
  /// **'Remove downloaded model'**
  String get transcriptionModelRemove;

  /// One line saying what the Basic Pitch model is good at
  ///
  /// In en, this message translates to:
  /// **'The built-in model, run by the native engine — for comparing the two runtimes'**
  String get transcriptionModelAboutBasicPitch;

  /// One line saying what the piano-transcription model is good at
  ///
  /// In en, this message translates to:
  /// **'Piano, in detail — the heaviest of the five to run'**
  String get transcriptionModelAboutPiano;

  /// One line saying what the MT3 model is good at
  ///
  /// In en, this message translates to:
  /// **'Recognizes overlapping notes and identifies their instruments'**
  String get transcriptionModelAboutMt3;

  /// One line saying what the Onsets and Frames model is good at
  ///
  /// In en, this message translates to:
  /// **'Piano, and the best balance of accuracy, size and speed'**
  String get transcriptionModelAboutOnsetsAndFrames;

  /// One line saying what the hFT-Transformer model is good at
  ///
  /// In en, this message translates to:
  /// **'The smallest of all, and the most accurate on piano'**
  String get transcriptionModelAboutHft;

  /// Speed note for a model measured under real time on an Apple Silicon Mac (CPU and Metal), but not on a phone or tablet
  ///
  /// In en, this message translates to:
  /// **'Measured on an Apple Silicon Mac: keeps up with live playing. Speed on phones and tablets has not been measured.'**
  String get transcriptionModelSpeedAppleSilicon;

  /// Shown under the disabled model picker when the environment has already chosen the backend
  ///
  /// In en, this message translates to:
  /// **'Chosen by the CRISPTUNER_TRANSCRIPTION_BACKEND environment variable, which overrides this setting.'**
  String get transcriptionModelEnvOverride;

  /// Shown when a transcription model cannot be used because the native library is absent
  ///
  /// In en, this message translates to:
  /// **'This model needs the CrispASR engine, which this installation does not have.'**
  String get transcriptionLibraryMissing;

  /// Shown when the model file is neither cached nor downloadable
  ///
  /// In en, this message translates to:
  /// **'That model is not on this device yet and could not be downloaded. Check the connection and try again.'**
  String get transcriptionModelMissing;

  /// Honesty note under the model picker: no measurement in this project comes from a phone
  ///
  /// In en, this message translates to:
  /// **'Sizes and speeds measured on a desktop processor, not on a phone.'**
  String get transcriptionModelMeasurementNote;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
