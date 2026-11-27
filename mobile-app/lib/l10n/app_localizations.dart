import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ur.dart';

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
    Locale('en'),
    Locale('ur'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'AgriVision'**
  String get appTitle;

  /// No description provided for @navScan.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get navScan;

  /// No description provided for @navDiary.
  ///
  /// In en, this message translates to:
  /// **'Diary'**
  String get navDiary;

  /// No description provided for @navAdvisor.
  ///
  /// In en, this message translates to:
  /// **'Advisor'**
  String get navAdvisor;

  /// No description provided for @switchLanguage.
  ///
  /// In en, this message translates to:
  /// **'اردو'**
  String get switchLanguage;

  /// No description provided for @switchLanguageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch to Urdu'**
  String get switchLanguageTooltip;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @todayInline.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get todayInline;

  /// No description provided for @yesterdayInline.
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get yesterdayInline;

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days} days ago'**
  String daysAgo(int days);

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo of a leaf'**
  String get takePhoto;

  /// No description provided for @chooseFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get chooseFromGallery;

  /// No description provided for @gettingReady.
  ///
  /// In en, this message translates to:
  /// **'Getting ready...'**
  String get gettingReady;

  /// No description provided for @pastScans.
  ///
  /// In en, this message translates to:
  /// **'Past scans'**
  String get pastScans;

  /// No description provided for @noScansYet.
  ///
  /// In en, this message translates to:
  /// **'No scans yet. Your scans are saved on this phone.'**
  String get noScansYet;

  /// No description provided for @stageChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the photo...'**
  String get stageChecking;

  /// No description provided for @stageMeasuring.
  ///
  /// In en, this message translates to:
  /// **'Measuring the rust...'**
  String get stageMeasuring;

  /// No description provided for @stageSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get stageSaving;

  /// No description provided for @stageDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get stageDone;

  /// No description provided for @scanFailed.
  ///
  /// In en, this message translates to:
  /// **'Scan failed: {error}'**
  String scanFailed(String error);

  /// No description provided for @modelsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the models: {error}'**
  String modelsFailed(String error);

  /// No description provided for @retakeNotLeafTitle.
  ///
  /// In en, this message translates to:
  /// **'This doesn\'t look like a crop leaf'**
  String get retakeNotLeafTitle;

  /// No description provided for @retakeUnsureTitle.
  ///
  /// In en, this message translates to:
  /// **'Not sure about this photo'**
  String get retakeUnsureTitle;

  /// No description provided for @retakeTips.
  ///
  /// In en, this message translates to:
  /// **'Please take another photo:\n\n•  one leaf, filling most of the picture\n•  in daylight, not in shade\n•  held still and in focus'**
  String get retakeTips;

  /// No description provided for @historyRustPercent.
  ///
  /// In en, this message translates to:
  /// **'{percent}% rust'**
  String historyRustPercent(String percent);

  /// No description provided for @scanResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan result'**
  String get scanResultTitle;

  /// No description provided for @deleteScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this scan?'**
  String get deleteScanTitle;

  /// No description provided for @deleteScanBody.
  ///
  /// In en, this message translates to:
  /// **'The photo and result will be removed from this phone.'**
  String get deleteScanBody;

  /// No description provided for @dummyModelBanner.
  ///
  /// In en, this message translates to:
  /// **'Test build: the crop check is not trained yet, so only wheat stripe rust is checked.'**
  String get dummyModelBanner;

  /// No description provided for @showRustInRed.
  ///
  /// In en, this message translates to:
  /// **'Show rust in red'**
  String get showRustInRed;

  /// No description provided for @noStripeRustFound.
  ///
  /// In en, this message translates to:
  /// **'No stripe rust found'**
  String get noStripeRustFound;

  /// No description provided for @percentSure.
  ///
  /// In en, this message translates to:
  /// **'{percent}% sure'**
  String percentSure(int percent);

  /// No description provided for @leafAreaWithRust.
  ///
  /// In en, this message translates to:
  /// **'Leaf area with rust'**
  String get leafAreaWithRust;

  /// No description provided for @severity.
  ///
  /// In en, this message translates to:
  /// **'Severity'**
  String get severity;

  /// No description provided for @cobbScore.
  ///
  /// In en, this message translates to:
  /// **'Cobb score'**
  String get cobbScore;

  /// No description provided for @severityHealthy.
  ///
  /// In en, this message translates to:
  /// **'Healthy'**
  String get severityHealthy;

  /// No description provided for @severityTrace.
  ///
  /// In en, this message translates to:
  /// **'Trace'**
  String get severityTrace;

  /// No description provided for @severityVeryLow.
  ///
  /// In en, this message translates to:
  /// **'Very low'**
  String get severityVeryLow;

  /// No description provided for @severityLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get severityLow;

  /// No description provided for @severityModerate.
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get severityModerate;

  /// No description provided for @severityHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get severityHigh;

  /// No description provided for @severityVeryHigh.
  ///
  /// In en, this message translates to:
  /// **'Very high'**
  String get severityVeryHigh;

  /// No description provided for @severitySevere.
  ///
  /// In en, this message translates to:
  /// **'Severe'**
  String get severitySevere;

  /// No description provided for @whatToDo.
  ///
  /// In en, this message translates to:
  /// **'What to do'**
  String get whatToDo;

  /// No description provided for @noAdviceYet.
  ///
  /// In en, this message translates to:
  /// **'No advice written for this problem yet. Ask the Advisor tab or your local extension officer.'**
  String get noAdviceYet;

  /// No description provided for @aboutYourCrop.
  ///
  /// In en, this message translates to:
  /// **'About your crop'**
  String get aboutYourCrop;

  /// No description provided for @cropStage.
  ///
  /// In en, this message translates to:
  /// **'Crop stage'**
  String get cropStage;

  /// No description provided for @varietyQuestion.
  ///
  /// In en, this message translates to:
  /// **'Is your variety resistant to yellow rust?'**
  String get varietyQuestion;

  /// No description provided for @dontKnow.
  ///
  /// In en, this message translates to:
  /// **'Don\'t know'**
  String get dontKnow;

  /// No description provided for @stageTillering.
  ///
  /// In en, this message translates to:
  /// **'Tillering (plants spreading)'**
  String get stageTillering;

  /// No description provided for @stageJointing.
  ///
  /// In en, this message translates to:
  /// **'Stem growing (jointing)'**
  String get stageJointing;

  /// No description provided for @stageFlagLeaf.
  ///
  /// In en, this message translates to:
  /// **'Flag leaf out / boot'**
  String get stageFlagLeaf;

  /// No description provided for @stageHeading.
  ///
  /// In en, this message translates to:
  /// **'Ear out / flowering'**
  String get stageHeading;

  /// No description provided for @stageGrainFill.
  ///
  /// In en, this message translates to:
  /// **'Grain filling (milky or doughy)'**
  String get stageGrainFill;

  /// No description provided for @stageRipening.
  ///
  /// In en, this message translates to:
  /// **'Ripening (turning yellow)'**
  String get stageRipening;

  /// No description provided for @varietySusceptible.
  ///
  /// In en, this message translates to:
  /// **'No, it gets rust easily'**
  String get varietySusceptible;

  /// No description provided for @varietyModerate.
  ///
  /// In en, this message translates to:
  /// **'Somewhat resistant'**
  String get varietyModerate;

  /// No description provided for @varietyResistant.
  ///
  /// In en, this message translates to:
  /// **'Yes, resistant'**
  String get varietyResistant;

  /// No description provided for @decisionNoSpray.
  ///
  /// In en, this message translates to:
  /// **'No spray needed'**
  String get decisionNoSpray;

  /// No description provided for @decisionMonitor.
  ///
  /// In en, this message translates to:
  /// **'Keep watching'**
  String get decisionMonitor;

  /// No description provided for @decisionSpray.
  ///
  /// In en, this message translates to:
  /// **'Spray recommended'**
  String get decisionSpray;

  /// No description provided for @weatherLoading.
  ///
  /// In en, this message translates to:
  /// **'Checking the last 3 days of weather...'**
  String get weatherLoading;

  /// No description provided for @weatherFavourable.
  ///
  /// In en, this message translates to:
  /// **'Weather: the last 3 days had cool, damp hours that let rust spread ({hours} h in a row).'**
  String weatherFavourable(int hours);

  /// No description provided for @weatherHot.
  ///
  /// In en, this message translates to:
  /// **'Weather: hot days recently. Rust slows down in heat.'**
  String get weatherHot;

  /// No description provided for @weatherNoRisk.
  ///
  /// In en, this message translates to:
  /// **'Weather: no rust-spreading conditions in the last 3 days.'**
  String get weatherNoRisk;

  /// No description provided for @weatherOffline.
  ///
  /// In en, this message translates to:
  /// **'Weather: not available (offline).'**
  String get weatherOffline;

  /// No description provided for @weatherNoLocation.
  ///
  /// In en, this message translates to:
  /// **'Weather: not available (no location for this scan).'**
  String get weatherNoLocation;

  /// No description provided for @lastSprayNone.
  ///
  /// In en, this message translates to:
  /// **'Last spray: none logged. Log sprays in the Diary tab.'**
  String get lastSprayNone;

  /// No description provided for @lastSpray.
  ///
  /// In en, this message translates to:
  /// **'Last spray: {when}.'**
  String lastSpray(String when);

  /// No description provided for @lastSprayWithProduct.
  ///
  /// In en, this message translates to:
  /// **'Last spray: {when} ({product}).'**
  String lastSprayWithProduct(String when, String product);

  /// No description provided for @checkAgainInDays.
  ///
  /// In en, this message translates to:
  /// **'Check the field again in {days} days.'**
  String checkAgainInDays(int days);

  /// No description provided for @fungicidesTitle.
  ///
  /// In en, this message translates to:
  /// **'Fungicides used for yellow rust in Pakistan'**
  String get fungicidesTitle;

  /// No description provided for @pickOneProduct.
  ///
  /// In en, this message translates to:
  /// **'Pick one. Buy by the active ingredient on the label, not the brand.'**
  String get pickOneProduct;

  /// No description provided for @fracGroup.
  ///
  /// In en, this message translates to:
  /// **'FRAC group {groups}'**
  String fracGroup(String groups);

  /// No description provided for @phiDays.
  ///
  /// In en, this message translates to:
  /// **'Wait {days} days after spraying before harvest.'**
  String phiDays(int days);

  /// No description provided for @phiReadLabel.
  ///
  /// In en, this message translates to:
  /// **'Waiting days before harvest: read the label.'**
  String get phiReadLabel;

  /// No description provided for @notReviewedWarning.
  ///
  /// In en, this message translates to:
  /// **'This advice has not yet been checked by an agronomist. Confirm with your local agriculture extension officer before spraying.'**
  String get notReviewedWarning;

  /// No description provided for @whySources.
  ///
  /// In en, this message translates to:
  /// **'Why? ({count} sources)'**
  String whySources(int count);

  /// No description provided for @iSprayedButton.
  ///
  /// In en, this message translates to:
  /// **'I sprayed'**
  String get iSprayedButton;

  /// No description provided for @activitySprayed.
  ///
  /// In en, this message translates to:
  /// **'Sprayed'**
  String get activitySprayed;

  /// No description provided for @activityIrrigated.
  ///
  /// In en, this message translates to:
  /// **'Irrigated'**
  String get activityIrrigated;

  /// No description provided for @activityFertilised.
  ///
  /// In en, this message translates to:
  /// **'Fertilised'**
  String get activityFertilised;

  /// No description provided for @logSpray.
  ///
  /// In en, this message translates to:
  /// **'I sprayed'**
  String get logSpray;

  /// No description provided for @logIrrigate.
  ///
  /// In en, this message translates to:
  /// **'I irrigated'**
  String get logIrrigate;

  /// No description provided for @logFertilise.
  ///
  /// In en, this message translates to:
  /// **'I fertilised'**
  String get logFertilise;

  /// No description provided for @whatDidYouDo.
  ///
  /// In en, this message translates to:
  /// **'What did you do today?'**
  String get whatDidYouDo;

  /// No description provided for @diaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Diary'**
  String get diaryTitle;

  /// No description provided for @diaryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing logged yet. Logging your sprays helps the app know when you can spray again.'**
  String get diaryEmpty;

  /// No description provided for @savedActivity.
  ///
  /// In en, this message translates to:
  /// **'Saved: {activity}'**
  String savedActivity(String activity);

  /// No description provided for @deleteEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this entry?'**
  String get deleteEntryTitle;

  /// No description provided for @activityWhen.
  ///
  /// In en, this message translates to:
  /// **'{activity}: when?'**
  String activityWhen(String activity);

  /// No description provided for @otherDay.
  ///
  /// In en, this message translates to:
  /// **'Other day'**
  String get otherDay;

  /// No description provided for @whichFungicide.
  ///
  /// In en, this message translates to:
  /// **'Which fungicide?'**
  String get whichFungicide;

  /// No description provided for @otherFungicide.
  ///
  /// In en, this message translates to:
  /// **'Another one / don\'t know'**
  String get otherFungicide;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;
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
      <String>['en', 'ur'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ur':
      return AppLocalizationsUr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
