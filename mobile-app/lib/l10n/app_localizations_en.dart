// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'AgriVision';

  @override
  String get navScan => 'Scan';

  @override
  String get navDiary => 'Diary';

  @override
  String get navAdvisor => 'Advisor';

  @override
  String get switchLanguage => 'اردو';

  @override
  String get switchLanguageTooltip => 'Switch to Urdu';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get ok => 'OK';

  @override
  String get undo => 'Undo';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get todayInline => 'today';

  @override
  String get yesterdayInline => 'yesterday';

  @override
  String daysAgo(int days) {
    return '$days days ago';
  }

  @override
  String get takePhoto => 'Take photo of a leaf';

  @override
  String get chooseFromGallery => 'Choose from gallery';

  @override
  String get gettingReady => 'Getting ready...';

  @override
  String get pastScans => 'Past scans';

  @override
  String get noScansYet => 'No scans yet. Your scans are saved on this phone.';

  @override
  String get stageChecking => 'Checking the photo...';

  @override
  String get stageMeasuring => 'Measuring the rust...';

  @override
  String get stageSaving => 'Saving...';

  @override
  String get stageDone => 'Done';

  @override
  String scanFailed(String error) {
    return 'Scan failed: $error';
  }

  @override
  String modelsFailed(String error) {
    return 'Could not load the models: $error';
  }

  @override
  String get retakeNotLeafTitle => 'This doesn\'t look like a crop leaf';

  @override
  String get retakeUnsureTitle => 'Not sure about this photo';

  @override
  String get retakeTips =>
      'Please take another photo:\n\n•  one leaf, filling most of the picture\n•  in daylight, not in shade\n•  held still and in focus';

  @override
  String historyRustPercent(String percent) {
    return '$percent% rust';
  }

  @override
  String get scanResultTitle => 'Scan result';

  @override
  String get deleteScanTitle => 'Delete this scan?';

  @override
  String get deleteScanBody =>
      'The photo and result will be removed from this phone.';

  @override
  String get dummyModelBanner =>
      'Test build: the crop check is not trained yet, so only wheat stripe rust is checked.';

  @override
  String get showRustInRed => 'Show rust in red';

  @override
  String get noStripeRustFound => 'No stripe rust found';

  @override
  String percentSure(int percent) {
    return '$percent% sure';
  }

  @override
  String get leafAreaWithRust => 'Leaf area with rust';

  @override
  String get severity => 'Severity';

  @override
  String get cobbScore => 'Cobb score';

  @override
  String get severityHealthy => 'Healthy';

  @override
  String get severityTrace => 'Trace';

  @override
  String get severityVeryLow => 'Very low';

  @override
  String get severityLow => 'Low';

  @override
  String get severityModerate => 'Moderate';

  @override
  String get severityHigh => 'High';

  @override
  String get severityVeryHigh => 'Very high';

  @override
  String get severitySevere => 'Severe';

  @override
  String get whatToDo => 'What to do';

  @override
  String get noAdviceYet =>
      'No advice written for this problem yet. Ask the Advisor tab or your local extension officer.';

  @override
  String get aboutYourCrop => 'About your crop';

  @override
  String get cropStage => 'Crop stage';

  @override
  String get varietyQuestion => 'Is your variety resistant to yellow rust?';

  @override
  String get dontKnow => 'Don\'t know';

  @override
  String get stageTillering => 'Tillering (plants spreading)';

  @override
  String get stageJointing => 'Stem growing (jointing)';

  @override
  String get stageFlagLeaf => 'Flag leaf out / boot';

  @override
  String get stageHeading => 'Ear out / flowering';

  @override
  String get stageGrainFill => 'Grain filling (milky or doughy)';

  @override
  String get stageRipening => 'Ripening (turning yellow)';

  @override
  String get varietySusceptible => 'No, it gets rust easily';

  @override
  String get varietyModerate => 'Somewhat resistant';

  @override
  String get varietyResistant => 'Yes, resistant';

  @override
  String get decisionNoSpray => 'No spray needed';

  @override
  String get decisionMonitor => 'Keep watching';

  @override
  String get decisionSpray => 'Spray recommended';

  @override
  String get weatherLoading => 'Checking the last 3 days of weather...';

  @override
  String weatherFavourable(int hours) {
    return 'Weather: the last 3 days had cool, damp hours that let rust spread ($hours h in a row).';
  }

  @override
  String get weatherHot =>
      'Weather: hot days recently. Rust slows down in heat.';

  @override
  String get weatherNoRisk =>
      'Weather: no rust-spreading conditions in the last 3 days.';

  @override
  String get weatherOffline => 'Weather: not available (offline).';

  @override
  String get weatherNoLocation =>
      'Weather: not available (no location for this scan).';

  @override
  String get lastSprayNone =>
      'Last spray: none logged. Log sprays in the Diary tab.';

  @override
  String lastSpray(String when) {
    return 'Last spray: $when.';
  }

  @override
  String lastSprayWithProduct(String when, String product) {
    return 'Last spray: $when ($product).';
  }

  @override
  String checkAgainInDays(int days) {
    return 'Check the field again in $days days.';
  }

  @override
  String get fungicidesTitle => 'Fungicides used for yellow rust in Pakistan';

  @override
  String get pickOneProduct =>
      'Pick one. Buy by the active ingredient on the label, not the brand.';

  @override
  String fracGroup(String groups) {
    return 'FRAC group $groups';
  }

  @override
  String phiDays(int days) {
    return 'Wait $days days after spraying before harvest.';
  }

  @override
  String get phiReadLabel => 'Waiting days before harvest: read the label.';

  @override
  String get notReviewedWarning =>
      'This advice has not yet been checked by an agronomist. Confirm with your local agriculture extension officer before spraying.';

  @override
  String whySources(int count) {
    return 'Why? ($count sources)';
  }

  @override
  String get iSprayedButton => 'I sprayed';

  @override
  String get activitySprayed => 'Sprayed';

  @override
  String get activityIrrigated => 'Irrigated';

  @override
  String get activityFertilised => 'Fertilised';

  @override
  String get logSpray => 'I sprayed';

  @override
  String get logIrrigate => 'I irrigated';

  @override
  String get logFertilise => 'I fertilised';

  @override
  String get whatDidYouDo => 'What did you do today?';

  @override
  String get diaryTitle => 'Diary';

  @override
  String get diaryEmpty =>
      'Nothing logged yet. Logging your sprays helps the app know when you can spray again.';

  @override
  String savedActivity(String activity) {
    return 'Saved: $activity';
  }

  @override
  String get deleteEntryTitle => 'Delete this entry?';

  @override
  String activityWhen(String activity) {
    return '$activity: when?';
  }

  @override
  String get otherDay => 'Other day';

  @override
  String get whichFungicide => 'Which fungicide?';

  @override
  String get otherFungicide => 'Another one / don\'t know';

  @override
  String get save => 'Save';
}
