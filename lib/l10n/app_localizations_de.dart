// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get appTitle => 'CrispTuner';

  @override
  String get startTuning => 'Stimmen beginnen';

  @override
  String get listening => 'Höre zu…';

  @override
  String get inTune => 'Gestimmt ✓';

  @override
  String get inTuneRange => 'Stimmbereich';

  @override
  String get tooSharp => 'Zu hoch ↑';

  @override
  String get tooFlat => 'Zu tief ↓';

  @override
  String playing(String note) {
    return '$note erklingt';
  }

  @override
  String get micPermissionDenied => 'Mikrofonzugriff verweigert';

  @override
  String get pitchHistory => 'Tonhöhenverlauf';

  @override
  String get frequencySpectrum => 'Frequenzspektrum';

  @override
  String hertzValue(String hz) {
    return '$hz Hz';
  }

  @override
  String a4Label(String hz) {
    return 'A4: $hz Hz';
  }

  @override
  String get a4ReferenceFrequency => 'A4-Referenzfrequenz';

  @override
  String get instrumentGuitar => 'Gitarre';

  @override
  String get instrumentCello => 'Cello';

  @override
  String get instrumentBass => 'Bass';

  @override
  String get instrumentViolin => 'Geige';

  @override
  String get instrumentUkulele => 'Ukulele';

  @override
  String get instrumentMandolin => 'Mandoline';

  @override
  String get defaultMicrophone => 'Standardmikrofon';

  @override
  String get selectMicrophone => 'Mikrofoneingang wählen';

  @override
  String noNoteDetected(String status) {
    return 'Kein Ton erkannt. $status';
  }

  @override
  String detectedNote(String note, String status) {
    return 'Erkannter Ton: $note. $status';
  }

  @override
  String tuningMeterLabel(String cents) {
    return 'Stimmanzeige: $cents Cent';
  }

  @override
  String playReferenceTone(String note) {
    return 'Referenzton $note abspielen';
  }

  @override
  String stopReferenceTone(String note) {
    return 'Wiedergabe von $note stoppen';
  }

  @override
  String get startTuningButton => 'Stimmen starten';

  @override
  String get stopTuningButton => 'Stimmen stoppen';

  @override
  String get settings => 'Einstellungen';

  @override
  String get metronomeTitle => 'Metronom';

  @override
  String metronomeBpm(int bpm) {
    return '$bpm BPM';
  }

  @override
  String get metronomeSlower => 'Tempo verringern';

  @override
  String get metronomeFaster => 'Tempo erhöhen';

  @override
  String get metronomeTapTempo => 'Tempo tippen';

  @override
  String get metronomeBeats => 'Schläge pro Takt';

  @override
  String get metronomeSubdivision => 'Unterteilung';

  @override
  String get metronomeBeatOnly => 'Nur Grundschlag';

  @override
  String get metronomeEighthNotes => 'Achtel';

  @override
  String get metronomeTriplets => 'Triolen';

  @override
  String get metronomeSixteenthNotes => 'Sechzehntel';

  @override
  String get metronomeAccents => 'Betonungen';

  @override
  String metronomeAccentBeat(int beat) {
    return 'Schlag $beat betonen';
  }

  @override
  String get metronomeSound => 'Ton';

  @override
  String get metronomeStart => 'Metronom starten';

  @override
  String get metronomeStop => 'Metronom stoppen';

  @override
  String metronomePulse(int beat, int beats, int part, int parts) {
    return 'Schlag $beat/$beats · Unterteilung $part/$parts';
  }

  @override
  String get about => 'Über';

  @override
  String get aboutTitle => 'Über CrispTuner';

  @override
  String get aboutTagline =>
      'Chromatisches Stimmgerät mit historischen Temperaturen';

  @override
  String get aboutServiceProvider => 'Diensteanbieter';

  @override
  String get aboutLicense => 'Lizenz';

  @override
  String get aboutLicenseBody =>
      'Der Quellcode von CrispTuner steht unter der Mozilla Public License 2.0. Er ist im unten angegebenen Repository verfügbar.';

  @override
  String get aboutComponents => 'Open-Source-Komponenten';

  @override
  String get aboutComponentsIntro =>
      'CrispTuner baut auf diesen Open-Source-Paketen auf. Die vollständigen Lizenztexte finden Sie unten unter „Open-Source-Lizenzen“.';

  @override
  String get aboutHowItWorks => 'Funktionsweise';

  @override
  String get aboutHowItWorksBody =>
      'Das Mikrofonsignal wird als 16-Bit-PCM mit 44,1 kHz aufgenommen und in einem Fenster von 4096 Samples gesammelt. Dieses Fenster wird mit dem YIN-Algorithmus analysiert und anschließend durch einen Medianfilter über 5 Werte geglättet. Die Fensterbreite ist entscheidend: YIN erfasst nur Frequenzen oberhalb der doppelten Abtastrate geteilt durch die Fensterlänge – ein schmaleres Fenster würde das tiefe H eines 5-saitigen Basses bei 30,9 Hz nicht mehr erreichen.\n\nDer ermittelte Ton wird über seine Position auf einer logarithmischen Tonhöhenskala dem nächstgelegenen Ton zugeordnet – anhand von Zielfrequenzen, die aus Kammerton und Temperatur berechnet werden –, und die Abweichung wird in Cent angezeigt. Jede Temperatur wird aus den Größen der zwölf Quinten hergeleitet, die sie definieren, und so verankert, dass das A genau dort klingt, wo Sie es eingestellt haben.\n\nParallel dazu speist eine Hann-gefensterte FFT über die letzten 2048 Samples die Spektrumanzeige.';

  @override
  String get aboutPrivacy => 'Datenschutz';

  @override
  String get aboutPrivacyBody =>
      'CrispTuner wertet Mikrofonaudio auf deinem Gerät aus und überträgt kein Audio. Wenn du das Audio des nächsten Durchgangs behalten möchtest, bleiben bis zu 120 Sekunden zur Wiedergabe im Arbeitsspeicher. Du kannst das Audio löschen und die Notenanalyse behalten. Beim Ersetzen oder Verwerfen des Durchgangs sowie beim Schließen der App wird das Audio gelöscht. Der Übungsverlauf speichert nur ausdrücklich ausgewählte Zusammenfassungen. Es gibt keine Konten, Analysen, Werbung oder Tracking. Optionale Modelle werden nach deiner Bestätigung von Hugging Face heruntergeladen. Einstellungen und gespeicherte Übungszusammenfassungen bleiben lokal.';

  @override
  String get aboutPrivacyPolicyLink =>
      'Vollständige Datenschutzerklärung lesen';

  @override
  String get aboutDisclaimer => 'Haftungsausschluss';

  @override
  String get aboutDisclaimerBody =>
      'Diese Software wird „wie besehen“ und ohne jegliche Gewährleistung bereitgestellt. Die Autoren haften nicht für Schäden, die aus der Nutzung dieser Software entstehen.';

  @override
  String get aboutSourceCode => 'Quellcode';

  @override
  String get aboutContributions =>
      'Beiträge sind willkommen. Bitte eröffnen Sie vor größeren Änderungen zuerst ein Issue.';

  @override
  String get aboutOpenSourceLicenses => 'Open-Source-Lizenzen';

  @override
  String get aboutCopied => 'In die Zwischenablage kopiert';

  @override
  String visualizationLabel(String label) {
    return 'Visualisierung: $label';
  }

  @override
  String get instrumentGuitar7 => '7-saitige Gitarre';

  @override
  String get instrumentBass5 => '5-saitiger Bass';

  @override
  String get instrumentViola => 'Bratsche';

  @override
  String get instrumentDoubleBass => 'Kontrabass';

  @override
  String get instrumentBanjo => 'Banjo';

  @override
  String get instrumentLabel => 'Instrument';

  @override
  String get tuningLabel => 'Stimmung';

  @override
  String get tuningStandard => 'Standard';

  @override
  String get tuningHalfStepDown => 'Einen Halbton tiefer';

  @override
  String get tuningWholeStepDown => 'Einen Ganzton tiefer';

  @override
  String get tuningLowG => 'Tiefes G';

  @override
  String get tuningBaritone => 'Bariton';

  @override
  String get tuningDTuning => 'D-Stimmung';

  @override
  String get tuningSolo => 'Solostimmung';

  @override
  String get tuningTenor => 'Tenor';

  @override
  String get tuningOctave => 'Oktav';

  @override
  String get tuningCrossAEAE => 'Skordatur AEAE';

  @override
  String get tuningCustom => 'Eigene …';

  @override
  String get temperamentLabel => 'Temperatur';

  @override
  String get temperamentKey => 'Tonart';

  @override
  String get temperamentEqual => 'Gleichstufig';

  @override
  String get temperamentPythagorean => 'Pythagoreisch';

  @override
  String get temperamentMeantone => '1/4-Komma-mitteltönig';

  @override
  String get temperamentWerckmeister => 'Werckmeister III';

  @override
  String get temperamentKirnberger => 'Kirnberger III';

  @override
  String get temperamentVallotti => 'Vallotti';

  @override
  String get editCustomTuning => 'Eigene Stimmung bearbeiten';

  @override
  String get customTuningTitle => 'Eigene Stimmung';

  @override
  String get addString => 'Saite hinzufügen';

  @override
  String get removeString => 'Saite entfernen';

  @override
  String get done => 'Fertig';

  @override
  String get resetTuning => 'Auf Standard zurücksetzen';

  @override
  String stringNumber(String n) {
    return 'Saite $n';
  }

  @override
  String raiseSemitone(String note) {
    return '$note einen Halbton höher';
  }

  @override
  String lowerSemitone(String note) {
    return '$note einen Halbton tiefer';
  }

  @override
  String temperamentOffset(String note, String cents) {
    return '$note $cents ¢ ggü. gleichstufig';
  }

  @override
  String get detectorLabel => 'Tonhöhenerkennung';

  @override
  String get detectorYin => 'YIN (empfohlen)';

  @override
  String get detectorMpm => 'MPM (empfindlicher)';

  @override
  String get detectorSwipe => 'SWIPE′ (experimentell)';

  @override
  String get detectorPyinNote =>
      'pYIN + Notenmodell (ruhiger bei gehaltenen Tönen)';

  @override
  String get transcriptionTitle => 'Notenerkennung';

  @override
  String get transcriptionEnable => 'Noten erkennen';

  @override
  String get transcriptionListening => 'Warte auf Töne …';

  @override
  String get transcriptionUnsupported => 'Im Browser nicht verfügbar';

  @override
  String get transcriptionIntonationHint =>
      'Grüne Töne liegen im Stimmbereich. Die Abweichung wird bei einzeln erklingenden Tönen gemessen.';

  @override
  String get transcriptionRecentNotes => 'Zuletzt erkannte Noten';

  @override
  String get transcriptionScore => 'Notenblatt';

  @override
  String get transcriptionPianoRoll => 'Pianorolle';

  @override
  String get transcriptionFinishing => 'Das Ende der Aufnahme wird analysiert…';

  @override
  String transcriptionCoverage(int percent) {
    return 'Das Modell hat $percent % der Aufnahme analysiert.';
  }

  @override
  String get rollPrevious => 'Frühere Noten';

  @override
  String get rollNext => 'Spätere Noten';

  @override
  String get rollFollow => 'Übung oder Wiedergabe folgen';

  @override
  String get rollTimeWindow => 'Sichtbarer Zeitraum';

  @override
  String get rollNoNotes => 'Keine erkannten Noten in diesem Zeitraum.';

  @override
  String get rollUncertainPitch => 'Unklare Tonhöhe';

  @override
  String rollRange(int start, int end) {
    return '$start–$end s';
  }

  @override
  String rollNoteTiming(String start, String duration) {
    return 'Beginnt bei $start s. Dauer $duration s.';
  }

  @override
  String get practicePause => 'Übung pausieren';

  @override
  String get practiceResume => 'Übung fortsetzen';

  @override
  String get practiceFinish => 'Übung beenden';

  @override
  String get practiceReplay => 'Synthetische Noten abspielen';

  @override
  String practicePlayFromNote(String note) {
    return 'Ab $note abspielen';
  }

  @override
  String practicePlayOriginalFromNote(String note) {
    return 'Originalaufnahme ab $note abspielen';
  }

  @override
  String get practiceStopReplay => 'Wiedergabe stoppen';

  @override
  String get practiceDiscard => 'Übung verwerfen';

  @override
  String practiceKeepAudio(int seconds) {
    return 'Audio des nächsten Durchgangs im Speicher behalten (bis $seconds s)';
  }

  @override
  String get practiceRecordingAudio => 'Audio für die Wiedergabe wird behalten';

  @override
  String practiceAudioLimit(int seconds) {
    return 'Die ersten $seconds Sekunden sind zur Wiedergabe verfügbar';
  }

  @override
  String get practicePlayOriginal => 'Originalaudio abspielen';

  @override
  String get practiceDeleteAudio => 'Audio des Durchgangs löschen';

  @override
  String get practiceAudioPlaybackFailed =>
      'Das Audio des Durchgangs konnte nicht abgespielt werden.';

  @override
  String practiceHistoryLimit(int count) {
    return 'Behält die $count neuesten gespeicherten Durchgänge';
  }

  @override
  String get practiceHistoryTitle => 'Übungsverlauf';

  @override
  String get practiceHistorySave => 'Im Übungsverlauf speichern';

  @override
  String get practiceHistorySaved => 'Im Verlauf gespeichert';

  @override
  String get practiceHistoryEmpty =>
      'Keine gespeicherten Durchgänge. Wähle nach dem Spielen „Im Übungsverlauf speichern“.';

  @override
  String get practiceHistoryFailed =>
      'Der Übungsverlauf konnte nicht geöffnet oder geändert werden.';

  @override
  String get practiceHistoryDelete =>
      'Diese gespeicherte Zusammenfassung löschen?';

  @override
  String get practiceHistoryDeleteAction => 'Zusammenfassung löschen';

  @override
  String get practiceHistoryExport => 'Übungsverlauf exportieren';

  @override
  String get practiceHistoryFreeTake => 'Freies Üben';

  @override
  String get practiceHistoryOpenPassage => 'Gespeicherte Passage öffnen';

  @override
  String practiceHistoryPassageStart(int start) {
    return 'Ab Referenzton $start';
  }

  @override
  String practiceHistoryPassageRange(int start, int end) {
    return 'Referenztöne $start–$end';
  }

  @override
  String practiceHistoryMeasured(int measured, int total) {
    return '$measured von $total Tönen gemessen';
  }

  @override
  String practiceHistoryWithin(int count, int tolerance) {
    return '$count innerhalb von ±$tolerance¢';
  }

  @override
  String practiceHistoryAverage(String cents) {
    return 'Mittlere absolute Abweichung $cents¢';
  }

  @override
  String practiceHistoryTrend(String before, String current) {
    return 'Mittlere absolute Abweichung vorher $before¢, jetzt $current¢';
  }

  @override
  String get practiceExport => 'Übung exportieren';

  @override
  String get practiceExportPitchTrace => 'Tonhöhenverlauf (CSV)';

  @override
  String get practiceExportModelTrace => 'Basic-Pitch-Modellverlauf (JSONL)';

  @override
  String get practiceKeepModelTrace =>
      'Basic-Pitch-Modellverlauf für den nächsten Durchgang behalten';

  @override
  String practiceKeepModelTraceDescription(int count) {
    return 'Bis zu $count Analysefenster für den Diagnoseexport im Speicher behalten.';
  }

  @override
  String get practiceKeepSoloModelScore =>
      'Solo-Modellpartitur für den nächsten Durchgang vorbereiten';

  @override
  String get practiceKeepSoloModelScoreDescription =>
      'Basic Pitch und akustische Toneinsätze auswerten, um jeweils einen klingenden Ton darzustellen.';

  @override
  String get practiceExportFailed =>
      'Die Übung konnte nicht gespeichert werden.';

  @override
  String get practiceImportReference => 'Referenznoten importieren';

  @override
  String get practiceViewReference => 'Referenz anzeigen';

  @override
  String get practicePreviewReference => 'Referenzmelodie abspielen';

  @override
  String get practicePreviewSpeed => 'Wiedergabegeschwindigkeit der Referenz';

  @override
  String get practicePreviewLoop => 'Vorschau wiederholen';

  @override
  String get practicePreviewClearStart => 'Startton der Vorschau abwählen';

  @override
  String get practicePreviewSetEnd => 'Endton festlegen';

  @override
  String get practicePreviewChooseEnd =>
      'Tippe auf den Startton oder einen späteren Ton.';

  @override
  String practicePreviewEndAt(String note) {
    return 'Ende bei $note';
  }

  @override
  String get practicePreviewClearEnd => 'Endton abwählen';

  @override
  String practicePreviewAttack(String note, int index, int count) {
    return '$note erklingt · $index/$count';
  }

  @override
  String get practicePreviewRest => 'Pause';

  @override
  String get practiceRemoveReference => 'Referenz entfernen';

  @override
  String get practiceImportFailed =>
      'Die Noten konnten nicht geöffnet werden. Wähle eine unterstützte Notendatei bis 1 MB, zum Beispiel MusicXML, MIDI oder ABC.';

  @override
  String get practiceComparison => 'Mit Übung vergleichen';

  @override
  String practiceComparisonFromNote(String note) {
    return 'Vergleich ab $note';
  }

  @override
  String practiceComparisonNoteRange(String startNote, String endNote) {
    return 'Vergleich von $startNote bis $endNote';
  }

  @override
  String get practiceRetryPassage => 'Neue Aufnahme dieser Passage starten';

  @override
  String get practiceHearReferencePassage => 'Referenzpassage anhören';

  @override
  String get practiceComparisonPitchIssues => 'Nur Tonhöhenfehler';

  @override
  String get practiceComparisonTimingIssues => 'Nur Timing-Abweichungen';

  @override
  String practiceComparisonTimingThreshold(int threshold) {
    return 'Timing-Abweichungen über $threshold ms anzeigen';
  }

  @override
  String practiceComparisonNoTimingIssues(int threshold) {
    return 'Keine gemessenen Timing-Abweichungen über $threshold ms.';
  }

  @override
  String get practiceComparisonTimingUnavailable =>
      'Für eine Timing-Schätzung ist davor und danach jeweils ein passender Ton nötig.';

  @override
  String get practiceComparisonNoPitchIssues =>
      'Keine Tonhöhenfehler in den bewerteten Tönen gefunden.';

  @override
  String get practiceComparisonUsesEditedScore =>
      'Vergleich mit der bearbeiteten Partitur';

  @override
  String get practiceComparisonUsesAssistedScore =>
      'Vergleich mit der assistierten Partitur';

  @override
  String get practiceComparisonUsesSoloModelScore =>
      'Vergleich mit der Solo-Modellpartitur';

  @override
  String get practiceComparisonUsesTrimmedTails =>
      'Vergleich mit der Partitur mit gekürzten Notenenden';

  @override
  String get practiceComparisonUnavailable =>
      'Der Vergleich ist für eine einzelne Melodie innerhalb der maximalen Übungslänge verfügbar.';

  @override
  String practiceComparisonSummary(
      int matched, int wrong, int missed, int added, int unassessed) {
    return '$matched passend · $wrong abweichend · $missed fehlend · $added zusätzlich · $unassessed unbewertet';
  }

  @override
  String practiceComparisonWrong(String expected, String played) {
    return '$expected erwartet, $played erkannt';
  }

  @override
  String practiceComparisonMissed(String note) {
    return '$note fehlt';
  }

  @override
  String practiceComparisonAdded(String note) {
    return '$note zusätzlich';
  }

  @override
  String practiceComparisonUnassessed(String note) {
    return '$note unbewertet';
  }

  @override
  String practiceComparisonEarly(int milliseconds) {
    return '$milliseconds ms zu früh';
  }

  @override
  String practiceComparisonLate(int milliseconds) {
    return '$milliseconds ms zu spät';
  }

  @override
  String practiceComparisonReferenceAttack(
      int index, int count, String result) {
    return 'Referenzton $index von $count · $result';
  }

  @override
  String get practiceComparisonOnBeat => 'Im Takt';

  @override
  String get practiceFollowRepeats => 'Wiederholungen beachten';

  @override
  String get practiceExercises => 'Übungen';

  @override
  String get practiceFirstPositionFingering => 'Fingersatz der ersten Lage';

  @override
  String get practiceBassFingering => 'Kontrabass-Fingersatz';

  @override
  String get practiceBassHalfPosition => '(halbe Lage)';

  @override
  String get practiceBassScaleInstructions =>
      'Spiele auf- und abwärts in der halben und ersten Lage.';

  @override
  String get practiceBassWrittenOctave =>
      'Die Noten stehen eine Oktave höher, als sie klingen. Die Tonhöhenanzeige zeigt die klingenden Töne.';

  @override
  String practiceMajorScale(String note) {
    return '$note-Dur-Tonleiter';
  }

  @override
  String practiceNaturalMinorScale(String note) {
    return '$note-Moll, natürlich';
  }

  @override
  String practiceHarmonicMinorScale(String note) {
    return '$note-Moll, harmonisch';
  }

  @override
  String practiceMelodicMinorScale(String note) {
    return '$note-Moll, melodisch';
  }

  @override
  String practiceIntervalsFrom(String note) {
    return 'Intervalle von $note aus';
  }

  @override
  String practiceIntervalsFromInstructions(String note) {
    return 'Kehre vor jedem Intervall zur leeren $note-Saite zurück.';
  }

  @override
  String get practiceStartExercise => 'Übung starten';

  @override
  String practiceStartExerciseFromNote(String note) {
    return 'Übung ab $note starten';
  }

  @override
  String get celloOpenStrings => 'Leere Saiten';

  @override
  String get celloMelodicMinorInstructions =>
      'Erhöhe aufwärts die sechste und siebte Stufe. Spiele sie abwärts wieder erniedrigt.';

  @override
  String get practiceAdventInstructions =>
      'Spiele die Melodie einstimmig. Tonart und Oktave lassen sich in Halbtonschritten ändern.';

  @override
  String get practiceTransposeDown => 'Einen Halbton nach unten transponieren';

  @override
  String get practiceScaleTonic => 'Grundton der Tonleiter';

  @override
  String get practiceTransposeUp => 'Einen Halbton nach oben transponieren';

  @override
  String practiceTransposeValue(String value) {
    return '$value Halbtöne';
  }

  @override
  String get practiceCelloFingering => 'Cello-Fingersatz';

  @override
  String get practiceCelloOutOfRange => '—';

  @override
  String practicePlayTarget(String note) {
    return 'Spiele $note';
  }

  @override
  String get practiceWaitingForStablePitch =>
      'Klang hörbar · warte auf eine stabile Tonhöhe';

  @override
  String practiceTargetReading(String status, String cents) {
    return '$status · $cents';
  }

  @override
  String practiceWrongTarget(String note) {
    return 'Erkannt: $note';
  }

  @override
  String get practicePreviousTarget => 'Vorheriger Zielton';

  @override
  String get practiceNextTarget => 'Nächster Zielton';

  @override
  String get practiceHoldTarget => 'Zielton halten';

  @override
  String practiceLiveTarget(String note, int index, int count) {
    return 'Zielton $note · $index/$count';
  }

  @override
  String practiceOpenString(String string) {
    return 'Leere $string-Saite';
  }

  @override
  String practiceFingerOnString(
      String string, int finger, String note, String position) {
    return '$string-Saite · Finger $finger auf $note $position';
  }

  @override
  String get practiceThumbPosition => '(Daumenlage)';

  @override
  String get practiceOpenReceived => 'Empfangene Noten öffnen';

  @override
  String get celloStringCrossings => 'Saitenwechsel';

  @override
  String get celloRepeatedBows => 'Wiederholte Bogenstriche';

  @override
  String get celloSustainedNotes => 'Lange Töne';

  @override
  String get celloOpenStringsInstructions =>
      'Spiele die leeren Saiten von tief nach hoch und wieder zurück.';

  @override
  String get celloScaleInstructions =>
      'Spiele die Tonleiter in der ersten Lage auf- und abwärts.';

  @override
  String get celloStringCrossingsInstructions =>
      'Wechsle zwischen benachbarten leeren Saiten.';

  @override
  String get celloRepeatedBowsInstructions =>
      'Spiele jede Achtelnote mit einem eigenen Bogenstrich.';

  @override
  String get celloSustainedNotesInstructions =>
      'Halte jeden Ton vier Schläge lang. Pausiere zwischen den Tönen vier Schläge.';

  @override
  String practiceComparisonShorter(int milliseconds) {
    return '$milliseconds ms kürzer gehalten';
  }

  @override
  String practiceComparisonLonger(int milliseconds) {
    return '$milliseconds ms länger gehalten';
  }

  @override
  String get practiceComparisonOnLength => 'Passende Tondauer';

  @override
  String practiceReferenceStaff(int number, String instrument) {
    return 'System $number $instrument';
  }

  @override
  String get practiceLimit => 'Das Limit von 10 Minuten ist erreicht.';

  @override
  String get transcriptionScoreStop =>
      'Beende die Aufnahme, um das Notenblatt zu sehen.';

  @override
  String get transcriptionScoreGrid => 'Viertelnoten-Tempo';

  @override
  String get practiceScoreMeter => 'Taktart';

  @override
  String practiceUseSuggestedMeter(String meter) {
    return 'Vorgeschlagene Taktart übernehmen ($meter)';
  }

  @override
  String get practiceScoreClef => 'Notenschlüssel';

  @override
  String get practiceScoreKey => 'Tonartvorzeichen';

  @override
  String get practiceAssistedScore => 'Partitur mit Modellhilfe';

  @override
  String get practiceSoloModelScore => 'Solo-Modellpartitur';

  @override
  String get practiceSoloModelScorePreparing =>
      'Solo-Modellpartitur wird vorbereitet…';

  @override
  String get practiceSoloModelScoreFailed =>
      'Die Solo-Modellpartitur konnte nicht vorbereitet werden.';

  @override
  String get practiceTrimmedTails => 'Veraltete Notenenden kürzen';

  @override
  String get practiceTrimTailsPreparing => 'Notenenden werden geprüft…';

  @override
  String get practiceTrimTailsFailed =>
      'Die Notenenden konnten nicht geprüft werden.';

  @override
  String practiceTrimmedTailCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Notenenden gekürzt',
      one: '1 Notenende gekürzt',
      zero: 'Keine Notenenden gekürzt',
    );
    return '$_temp0';
  }

  @override
  String practiceBasicPitchScoreSettings(String trimming, String recovery) {
    String _temp0 = intl.Intl.selectLogic(
      recovery,
      {
        'on': 'Erkennung schwacher Notenansätze ein',
        'other': 'Erkennung schwacher Notenansätze aus',
      },
    );
    return 'Basic Pitch · Überlappungskürzung $trimming · $_temp0';
  }

  @override
  String practiceUseSuggestedKey(String signature) {
    return 'Vorgeschlagene Vorzeichen übernehmen ($signature)';
  }

  @override
  String practiceRemoveScoreNote(String note) {
    return '$note aus der Partitur entfernen';
  }

  @override
  String practiceCorrectScorePitch(String note) {
    return 'Tonhöhe von $note korrigieren';
  }

  @override
  String practiceCorrectScoreDuration(String note) {
    return 'Notenwert von $note korrigieren';
  }

  @override
  String get practiceLengthSixteenth => 'Sechzehntelnote';

  @override
  String get practiceLengthEighth => 'Achtelnote';

  @override
  String get practiceLengthDottedEighth => 'Punktierte Achtelnote';

  @override
  String get practiceLengthQuarter => 'Viertelnote';

  @override
  String get practiceLengthDottedQuarter => 'Punktierte Viertelnote';

  @override
  String get practiceLengthHalf => 'Halbe Note';

  @override
  String get practiceLengthDottedHalf => 'Punktierte halbe Note';

  @override
  String get practiceLengthWhole => 'Ganze Note';

  @override
  String get practiceLengthCurrent => 'Aktueller Notenwert';

  @override
  String get practiceUndoScoreEdit => 'Bearbeitung rückgängig machen';

  @override
  String get practiceScoreEmpty => 'Die Partitur enthält keine Noten.';

  @override
  String get practiceClefAutomatic => 'Automatisch';

  @override
  String get practiceClefBass => 'Bassschlüssel';

  @override
  String get practiceClefTenor => 'Tenorschlüssel';

  @override
  String get practiceClefAlto => 'Altschlüssel';

  @override
  String get practiceClefTreble => 'Violinschlüssel';

  @override
  String get practiceKeyNoAccidentals => 'Keine Vorzeichen';

  @override
  String transcriptionScoreBpm(int bpm) {
    return '$bpm BPM';
  }

  @override
  String get transcriptionShowCents => 'Cent anzeigen';

  @override
  String get transcriptionUnmeasured => 'Stimmung nicht messbar';

  @override
  String get noteMetricsTitle => 'Intonation der Note';

  @override
  String get noteMetricsContour => 'Gemessener Tonhöhenverlauf in Cent';

  @override
  String get noteMetricsTarget => 'Zieltonhöhe der Übung';

  @override
  String get noteMetricsCenter => 'Median der Abweichung';

  @override
  String get noteMetricsSpread => 'Tonhöhenspanne (10.–90. Perzentil)';

  @override
  String noteMetricsInRange(int cents) {
    return 'Gemessene Zeit innerhalb ±$cents¢';
  }

  @override
  String get noteMetricsMeasured => 'Gemessene Dauer';

  @override
  String noteMetricsSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String get noteMetricsStable => 'Zeit bis zur stabilen Tonhöhe';

  @override
  String get noteMetricsNoStable => 'Weniger als 100 ms gehalten';

  @override
  String get noteMetricsDrift => 'Drift vom ersten zum letzten Drittel';

  @override
  String get noteMetricsVibrato => 'Vibratofrequenz und -breite';

  @override
  String get noteMetricsNeedIsolated =>
      'Für diese Note sind mindestens drei verlässliche Tonhöhenmessungen ohne gleichzeitig klingende Noten nötig.';

  @override
  String transcriptionCentsValue(String cents) {
    return '$cents¢';
  }

  @override
  String get refinementLabel => 'Ruhigere Anzeige';

  @override
  String get refinementDescription =>
      'Misst jede Anzeige nach — ruhiger und genauer, mit etwas mehr Rechenaufwand.';

  @override
  String get transcriptionModelLabel => 'Notenerkennungsmethode';

  @override
  String get transcriptionModelHumming => 'Summen / Singen';

  @override
  String get transcriptionModelAboutHumming =>
      'Erkennt eine Stimme auch bei leisem Summen und gleitender Tonhöhe. Kein Download.';

  @override
  String get settingsReset => 'Zurücksetzen';

  @override
  String get settingsTuner => 'Stimmgerät';

  @override
  String get settingsReferenceSound => 'Referenzton';

  @override
  String get settingsPitchDetection => 'Tonhöhenerkennung';

  @override
  String get referenceLoadInstrument => 'SoundFont/WAV laden';

  @override
  String get referenceLoadingInstrument => 'Klang wird geladen…';

  @override
  String get referenceLoadInstrumentFailed =>
      'Klang konnte nicht geladen werden. Wähle eine SF2-SoundFont- oder eine 16-Bit-PCM-WAV-Datei.';

  @override
  String get referenceSoundFontPreset => 'SoundFont-Instrument';

  @override
  String get referenceSampleRoot => 'Originalton des Samples';

  @override
  String get referenceLoadBuiltInBank => 'Instrumente laden';

  @override
  String get referenceLoadBuiltInBankFailed =>
      'Die integrierten Referenzinstrumente konnten nicht geladen werden.';

  @override
  String get referencePreview => 'A4 spielen';

  @override
  String get referenceStopPreview => 'A4 stoppen';

  @override
  String get referenceTone => 'Klangquelle';

  @override
  String get referenceToneSine => 'Sinus';

  @override
  String get referenceToneTriangle => 'Dreieck';

  @override
  String get referenceToneOrgan => 'Sanfte Orgel';

  @override
  String get transcriptionModelSolo => 'Soloinstrument';

  @override
  String get transcriptionModelAboutSolo =>
      'Erkennt jeweils eine Note mit der gewählten Tonhöhenerkennung. Kein Download.';

  @override
  String get transcriptionModelBuiltIn => 'Basic Pitch (integriert)';

  @override
  String get transcriptionModelAboutBuiltIn =>
      'Erkennt gleichzeitig klingende Noten direkt auf dem Gerät. Kein Download.';

  @override
  String get transcriptionTrimOverlaps => 'Notenüberlappungen kürzen';

  @override
  String get transcriptionTrimOff => 'Aus';

  @override
  String get transcriptionTrimModerate => 'Moderat';

  @override
  String get transcriptionTrimStrong => 'Stark';

  @override
  String get transcriptionAssistAttacks => 'Schwache Notenansätze erkennen';

  @override
  String get transcriptionAssistAttacksDescription =>
      'Ergänzt schwach erkannte Noten in der Partitur, wenn das Modell einen deutlichen Ansatz erkennt.';

  @override
  String get transcriptionTrimOverlapsDescription =>
      'Kürzt schwache Notenenden, wenn ein anderer Ton deutlich erklingt. Probiere es aus, wenn die Partitur zusätzliche Akkorde zeigt.';

  @override
  String transcriptionModelDownloadSize(String size) {
    return '$size MB Download';
  }

  @override
  String transcriptionModelDownloadTitle(String model) {
    return '$model herunterladen?';
  }

  @override
  String transcriptionModelDownloadBody(String size) {
    return '$size MB von Hugging Face (huggingface.co). Das Modell wird einmal geladen und bleibt auf diesem Gerät. Gesendet wird nur die Anfrage nach der Datei; weder Audio noch Einstellungen verlassen das Gerät.';
  }

  @override
  String get transcriptionModelDownloadConfirm => 'Herunterladen';

  @override
  String get transcriptionModelDownloadCancel => 'Abbrechen';

  @override
  String transcriptionModelDownloading(
      String model, String received, String total) {
    return '$model wird geladen: $received von $total MB';
  }

  @override
  String get transcriptionModelOnDevice => 'auf dem Gerät';

  @override
  String get transcriptionModelRemove => 'Geladenes Modell entfernen';

  @override
  String get transcriptionModelAboutBasicPitch =>
      'Das eingebaute Modell auf der nativen Engine — zum Vergleich beider Laufzeiten';

  @override
  String get transcriptionModelAboutPiano =>
      'Klavier, sehr genau — das rechenintensivste der fünf';

  @override
  String get transcriptionModelAboutMt3 =>
      'Erkennt gleichzeitig klingende Noten und ihre Instrumente';

  @override
  String get transcriptionModelAboutOnsetsAndFrames =>
      'Klavier, mit dem besten Verhältnis aus Genauigkeit, Größe und Tempo';

  @override
  String get transcriptionModelAboutHft =>
      'Das kleinste Modell und bei Klavier das genaueste';

  @override
  String get transcriptionModelSpeedAppleSilicon =>
      'Auf einem Apple-Silicon-Mac gemessen: schnell genug für Live-Spiel. Auf Telefon und Tablet nicht gemessen.';

  @override
  String get transcriptionModelEnvOverride =>
      'Durch die Umgebungsvariable CRISPTUNER_TRANSCRIPTION_BACKEND festgelegt; diese Einstellung wird dadurch übergangen.';

  @override
  String get transcriptionLibraryMissing =>
      'Dieses Modell benötigt die CrispASR-Engine, die in dieser Installation fehlt.';

  @override
  String get transcriptionModelMissing =>
      'Dieses Modell liegt noch nicht auf dem Gerät und konnte nicht geladen werden. Verbindung prüfen und erneut versuchen.';

  @override
  String get transcriptionModelMeasurementNote =>
      'Größen und Geschwindigkeiten auf einem Desktop-Prozessor gemessen, nicht auf einem Telefon.';
}
