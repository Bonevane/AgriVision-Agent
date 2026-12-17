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
  /// **'Time to spray'**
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

  /// No description provided for @weatherNoPhoneLocation.
  ///
  /// In en, this message translates to:
  /// **'Weather not used: the app can\'t read the phone\'s location. Rust spreads faster in damp weather, so allow location for better advice.'**
  String get weatherNoPhoneLocation;

  /// No description provided for @allowLocation.
  ///
  /// In en, this message translates to:
  /// **'Allow location'**
  String get allowLocation;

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

  /// No description provided for @rustLegend.
  ///
  /// In en, this message translates to:
  /// **'Red = rust'**
  String get rustLegend;

  /// No description provided for @holdForOriginal.
  ///
  /// In en, this message translates to:
  /// **'Hold: original'**
  String get holdForOriginal;

  /// No description provided for @howMuchRust.
  ///
  /// In en, this message translates to:
  /// **'How much rust?'**
  String get howMuchRust;

  /// No description provided for @scaleClean.
  ///
  /// In en, this message translates to:
  /// **'Clean'**
  String get scaleClean;

  /// No description provided for @scaleLittle.
  ///
  /// In en, this message translates to:
  /// **'A little'**
  String get scaleLittle;

  /// No description provided for @scaleMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get scaleMedium;

  /// No description provided for @scaleMuch.
  ///
  /// In en, this message translates to:
  /// **'A lot'**
  String get scaleMuch;

  /// No description provided for @scaleSevere.
  ///
  /// In en, this message translates to:
  /// **'Severe'**
  String get scaleSevere;

  /// No description provided for @fractionTiny.
  ///
  /// In en, this message translates to:
  /// **'a tiny part'**
  String get fractionTiny;

  /// No description provided for @fractionTenth.
  ///
  /// In en, this message translates to:
  /// **'about a tenth'**
  String get fractionTenth;

  /// No description provided for @fractionFifth.
  ///
  /// In en, this message translates to:
  /// **'about a fifth'**
  String get fractionFifth;

  /// No description provided for @fractionThird.
  ///
  /// In en, this message translates to:
  /// **'about a third'**
  String get fractionThird;

  /// No description provided for @fractionHalf.
  ///
  /// In en, this message translates to:
  /// **'about half'**
  String get fractionHalf;

  /// No description provided for @fractionMost.
  ///
  /// In en, this message translates to:
  /// **'most'**
  String get fractionMost;

  /// No description provided for @rustShareSentence.
  ///
  /// In en, this message translates to:
  /// **'{fraction} of the leaf has rust'**
  String rustShareSentence(String fraction);

  /// No description provided for @chipDampNights.
  ///
  /// In en, this message translates to:
  /// **'Cool, damp nights'**
  String get chipDampNights;

  /// No description provided for @chipHotDays.
  ///
  /// In en, this message translates to:
  /// **'Hot days'**
  String get chipHotDays;

  /// No description provided for @chipDryWeather.
  ///
  /// In en, this message translates to:
  /// **'No rust weather'**
  String get chipDryWeather;

  /// No description provided for @chipNoSprayYet.
  ///
  /// In en, this message translates to:
  /// **'No spray yet'**
  String get chipNoSprayYet;

  /// No description provided for @chipSprayedAgo.
  ///
  /// In en, this message translates to:
  /// **'Sprayed {when}'**
  String chipSprayedAgo(String when);

  /// No description provided for @varietyLabel.
  ///
  /// In en, this message translates to:
  /// **'Wheat variety'**
  String get varietyLabel;

  /// No description provided for @tellUs.
  ///
  /// In en, this message translates to:
  /// **'Tell us'**
  String get tellUs;

  /// No description provided for @change.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get change;

  /// No description provided for @otherVariety.
  ///
  /// In en, this message translates to:
  /// **'Another'**
  String get otherVariety;

  /// No description provided for @whichMedicine.
  ///
  /// In en, this message translates to:
  /// **'Which medicine?'**
  String get whichMedicine;

  /// No description provided for @orSameIngredient.
  ///
  /// In en, this message translates to:
  /// **'or any with the same ingredient'**
  String get orSameIngredient;

  /// No description provided for @perTank.
  ///
  /// In en, this message translates to:
  /// **'One tank (16 L)'**
  String get perTank;

  /// No description provided for @perTankPending.
  ///
  /// In en, this message translates to:
  /// **'[expert to confirm]'**
  String get perTankPending;

  /// No description provided for @perAcre.
  ///
  /// In en, this message translates to:
  /// **'One acre'**
  String get perAcre;

  /// No description provided for @amountGrams.
  ///
  /// In en, this message translates to:
  /// **'{amount} g'**
  String amountGrams(String amount);

  /// No description provided for @amountMl.
  ///
  /// In en, this message translates to:
  /// **'{amount} ml'**
  String amountMl(String amount);

  /// No description provided for @showDealer.
  ///
  /// In en, this message translates to:
  /// **'Show to the dealer'**
  String get showDealer;

  /// No description provided for @otherMedicines.
  ///
  /// In en, this message translates to:
  /// **'Other medicines'**
  String get otherMedicines;

  /// No description provided for @askAboutThis.
  ///
  /// In en, this message translates to:
  /// **'Ask about this'**
  String get askAboutThis;

  /// No description provided for @expertDetails.
  ///
  /// In en, this message translates to:
  /// **'Details for experts'**
  String get expertDetails;

  /// No description provided for @listen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get listen;

  /// No description provided for @stageQuestion.
  ///
  /// In en, this message translates to:
  /// **'Does your crop look like this?'**
  String get stageQuestion;

  /// No description provided for @stageShortTillering.
  ///
  /// In en, this message translates to:
  /// **'Tillering'**
  String get stageShortTillering;

  /// No description provided for @stageShortJointing.
  ///
  /// In en, this message translates to:
  /// **'Stem growing'**
  String get stageShortJointing;

  /// No description provided for @stageShortFlagLeaf.
  ///
  /// In en, this message translates to:
  /// **'Flag leaf'**
  String get stageShortFlagLeaf;

  /// No description provided for @stageShortHeading.
  ///
  /// In en, this message translates to:
  /// **'Ears out'**
  String get stageShortHeading;

  /// No description provided for @stageShortGrainFill.
  ///
  /// In en, this message translates to:
  /// **'Grain filling'**
  String get stageShortGrainFill;

  /// No description provided for @stageShortRipening.
  ///
  /// In en, this message translates to:
  /// **'Ripening'**
  String get stageShortRipening;

  /// No description provided for @iNeedThis.
  ///
  /// In en, this message translates to:
  /// **'I need this medicine'**
  String get iNeedThis;

  /// No description provided for @yourArea.
  ///
  /// In en, this message translates to:
  /// **'Your area'**
  String get yourArea;

  /// No description provided for @acres.
  ///
  /// In en, this message translates to:
  /// **'acres'**
  String get acres;

  /// No description provided for @totalAmount.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get totalAmount;

  /// No description provided for @dealerNote.
  ///
  /// In en, this message translates to:
  /// **'Check the amount against the packet. This screen is large so it reads in sunlight.'**
  String get dealerNote;

  /// No description provided for @increase.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get increase;

  /// No description provided for @decrease.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get decrease;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @askExpertTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask an expert'**
  String get askExpertTitle;

  /// No description provided for @askExpertBody.
  ///
  /// In en, this message translates to:
  /// **'The full advice for this problem isn\'t in the app yet. Talk to your agriculture officer before spraying.'**
  String get askExpertBody;

  /// No description provided for @askAdvisorRow.
  ///
  /// In en, this message translates to:
  /// **'Ask the app\'s advisor'**
  String get askAdvisorRow;

  /// No description provided for @speakQuestion.
  ///
  /// In en, this message translates to:
  /// **'Ask by speaking'**
  String get speakQuestion;

  /// No description provided for @wrongRetake.
  ///
  /// In en, this message translates to:
  /// **'Looks wrong? Take another photo'**
  String get wrongRetake;

  /// No description provided for @appIsSure.
  ///
  /// In en, this message translates to:
  /// **'The app is {percent} sure'**
  String appIsSure(String percent);

  /// No description provided for @greeting.
  ///
  /// In en, this message translates to:
  /// **'Assalam o Alaikum'**
  String get greeting;

  /// No description provided for @todayTitle.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get todayTitle;

  /// No description provided for @todayCheckField.
  ///
  /// In en, this message translates to:
  /// **'Check your field again'**
  String get todayCheckField;

  /// No description provided for @todayCheckFieldWhy.
  ///
  /// In en, this message translates to:
  /// **'It\'s been {days} days since your last scan'**
  String todayCheckFieldWhy(int days);

  /// No description provided for @todayCheckInDays.
  ///
  /// In en, this message translates to:
  /// **'Next field check in {days} days'**
  String todayCheckInDays(int days);

  /// No description provided for @todaySprayProtecting.
  ///
  /// In en, this message translates to:
  /// **'Your spray is protecting the crop'**
  String get todaySprayProtecting;

  /// No description provided for @todaySprayDaysLeft.
  ///
  /// In en, this message translates to:
  /// **'{days} more days'**
  String todaySprayDaysLeft(int days);

  /// No description provided for @todaySprayWornOff.
  ///
  /// In en, this message translates to:
  /// **'Your last spray has worn off'**
  String get todaySprayWornOff;

  /// No description provided for @todayDidYouSpray.
  ///
  /// In en, this message translates to:
  /// **'Did you spray?'**
  String get todayDidYouSpray;

  /// No description provided for @yesSprayed.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get yesSprayed;

  /// No description provided for @notYet.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get notYet;

  /// No description provided for @worksOffline.
  ///
  /// In en, this message translates to:
  /// **'Works without internet'**
  String get worksOffline;

  /// No description provided for @fromGallery.
  ///
  /// In en, this message translates to:
  /// **'From gallery'**
  String get fromGallery;

  /// No description provided for @seeAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get seeAll;

  /// No description provided for @firstScanHint.
  ///
  /// In en, this message translates to:
  /// **'Take a close photo of one wheat leaf. The app tells you if it has rust and what to do.'**
  String get firstScanHint;

  /// No description provided for @verdictChipSpray.
  ///
  /// In en, this message translates to:
  /// **'Spray'**
  String get verdictChipSpray;

  /// No description provided for @verdictChipWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get verdictChipWatch;

  /// No description provided for @verdictChipOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get verdictChipOk;

  /// No description provided for @photoGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Take a good photo like this'**
  String get photoGuideTitle;

  /// No description provided for @photoGuideGood.
  ///
  /// In en, this message translates to:
  /// **'One leaf, close up, filling the picture'**
  String get photoGuideGood;

  /// No description provided for @photoGuideFar.
  ///
  /// In en, this message translates to:
  /// **'Too far'**
  String get photoGuideFar;

  /// No description provided for @photoGuideBlurry.
  ///
  /// In en, this message translates to:
  /// **'Blurry'**
  String get photoGuideBlurry;

  /// No description provided for @photoGuideDark.
  ///
  /// In en, this message translates to:
  /// **'Too dark'**
  String get photoGuideDark;

  /// No description provided for @photoGuideDaylight.
  ///
  /// In en, this message translates to:
  /// **'In daylight, not in shade'**
  String get photoGuideDaylight;

  /// No description provided for @photoGuideSteady.
  ///
  /// In en, this message translates to:
  /// **'Hold the phone still'**
  String get photoGuideSteady;

  /// No description provided for @openCamera.
  ///
  /// In en, this message translates to:
  /// **'Open the camera'**
  String get openCamera;

  /// No description provided for @photoTips.
  ///
  /// In en, this message translates to:
  /// **'Photo tips'**
  String get photoTips;

  /// No description provided for @processingTitle.
  ///
  /// In en, this message translates to:
  /// **'Checking the photo'**
  String get processingTitle;

  /// No description provided for @stepLeafFound.
  ///
  /// In en, this message translates to:
  /// **'Wheat leaf found'**
  String get stepLeafFound;

  /// No description provided for @stepChecking.
  ///
  /// In en, this message translates to:
  /// **'Looking at the photo'**
  String get stepChecking;

  /// No description provided for @stepMeasuring.
  ///
  /// In en, this message translates to:
  /// **'Measuring the rust'**
  String get stepMeasuring;

  /// No description provided for @stepAdvice.
  ///
  /// In en, this message translates to:
  /// **'Preparing advice'**
  String get stepAdvice;

  /// No description provided for @processingHint.
  ///
  /// In en, this message translates to:
  /// **'No internet needed · about {seconds} seconds'**
  String processingHint(int seconds);

  /// No description provided for @retakeCloserTitle.
  ///
  /// In en, this message translates to:
  /// **'A bit closer'**
  String get retakeCloserTitle;

  /// No description provided for @retakeNotLeafBody.
  ///
  /// In en, this message translates to:
  /// **'This doesn\'t look like a crop leaf. Show one leaf, close up.'**
  String get retakeNotLeafBody;

  /// No description provided for @retakeUnsureBody.
  ///
  /// In en, this message translates to:
  /// **'The app isn\'t sure about this photo. Take it closer, in daylight.'**
  String get retakeUnsureBody;

  /// No description provided for @yourPhoto.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get yourPhoto;

  /// No description provided for @likeThis.
  ///
  /// In en, this message translates to:
  /// **'Like this'**
  String get likeThis;

  /// No description provided for @takeAgain.
  ///
  /// In en, this message translates to:
  /// **'Take the photo again'**
  String get takeAgain;

  /// No description provided for @scanFailedFriendly.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get scanFailedFriendly;

  /// No description provided for @modelsFailedFriendly.
  ///
  /// In en, this message translates to:
  /// **'The app couldn\'t start its checker. Close the app and open it again.'**
  String get modelsFailedFriendly;

  /// No description provided for @chooseLanguage.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get chooseLanguage;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// No description provided for @punjabi.
  ///
  /// In en, this message translates to:
  /// **'Punjabi'**
  String get punjabi;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Spot wheat rust, spray at the right time'**
  String get welcomeTitle;

  /// No description provided for @welcomeStep1.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of one leaf'**
  String get welcomeStep1;

  /// No description provided for @welcomeStep1Sub.
  ///
  /// In en, this message translates to:
  /// **'Close up, in daylight'**
  String get welcomeStep1Sub;

  /// No description provided for @welcomeStep2.
  ///
  /// In en, this message translates to:
  /// **'The app measures the rust'**
  String get welcomeStep2;

  /// No description provided for @welcomeStep2Sub.
  ///
  /// In en, this message translates to:
  /// **'How much of the leaf is affected'**
  String get welcomeStep2Sub;

  /// No description provided for @welcomeStep3.
  ///
  /// In en, this message translates to:
  /// **'Spray or not'**
  String get welcomeStep3;

  /// No description provided for @welcomeStep3Sub.
  ///
  /// In en, this message translates to:
  /// **'Which medicine, how much'**
  String get welcomeStep3Sub;

  /// No description provided for @locationTitle.
  ///
  /// In en, this message translates to:
  /// **'Your location, for the weather'**
  String get locationTitle;

  /// No description provided for @locationBody.
  ///
  /// In en, this message translates to:
  /// **'The local weather tells whether rust will spread. Only a rough location goes to a free weather service; nothing else about you does.'**
  String get locationBody;

  /// No description provided for @allowAndStart.
  ///
  /// In en, this message translates to:
  /// **'Allow and start'**
  String get allowAndStart;

  /// No description provided for @startWithoutLocation.
  ///
  /// In en, this message translates to:
  /// **'Start without location'**
  String get startWithoutLocation;

  /// No description provided for @advisorDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Download the advisor ({size})?'**
  String advisorDownloadTitle(String size);

  /// No description provided for @advisorDownloadBody.
  ///
  /// In en, this message translates to:
  /// **'This is a one-time download, about as much data as 3 hours of video. Use Wi-Fi if you can. After that the advisor works without internet.'**
  String get advisorDownloadBody;

  /// No description provided for @advisorDownloadConfirm.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get advisorDownloadConfirm;

  /// No description provided for @thisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get thisWeek;

  /// No description provided for @earlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get earlier;

  /// No description provided for @protectionDaysLeft.
  ///
  /// In en, this message translates to:
  /// **'{days} more days of protection'**
  String protectionDaysLeft(int days);

  /// No description provided for @sprayedOnDay.
  ///
  /// In en, this message translates to:
  /// **'Sprayed {when}'**
  String sprayedOnDay(String when);

  /// No description provided for @checkAgainOn.
  ///
  /// In en, this message translates to:
  /// **'Check again {date}'**
  String checkAgainOn(String date);

  /// No description provided for @entryDeleted.
  ///
  /// In en, this message translates to:
  /// **'Entry deleted'**
  String get entryDeleted;

  /// No description provided for @advisorIntroTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask about your wheat'**
  String get advisorIntroTitle;

  /// No description provided for @advisorIntroBody.
  ///
  /// In en, this message translates to:
  /// **'Ask by speaking, in Urdu or English. The advisor answers from checked farming sources and runs on your phone.'**
  String get advisorIntroBody;

  /// No description provided for @advisorStart.
  ///
  /// In en, this message translates to:
  /// **'Start the advisor'**
  String get advisorStart;

  /// No description provided for @advisorDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the advisor'**
  String get advisorDownloading;

  /// No description provided for @advisorPreparing.
  ///
  /// In en, this message translates to:
  /// **'Getting the advisor ready'**
  String get advisorPreparing;

  /// No description provided for @advisorPreparingLines.
  ///
  /// In en, this message translates to:
  /// **'Getting the advisor ready|Waking Bashir up...|Bashir is tying his turban...|Feeding the buffaloes first...|Filling the tea flask...|Starting the tractor...|Sharpening the sickle...|Nearly there...'**
  String get advisorPreparingLines;

  /// No description provided for @advisorFailed.
  ///
  /// In en, this message translates to:
  /// **'The advisor couldn\'t start. Check the internet and try again.'**
  String get advisorFailed;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @holdToSpeak.
  ///
  /// In en, this message translates to:
  /// **'Hold and speak'**
  String get holdToSpeak;

  /// No description provided for @tapToSpeak.
  ///
  /// In en, this message translates to:
  /// **'Tap and speak'**
  String get tapToSpeak;

  /// No description provided for @tapToStop.
  ///
  /// In en, this message translates to:
  /// **'Listening. Tap when you are done'**
  String get tapToStop;

  /// No description provided for @voiceCheck.
  ///
  /// In en, this message translates to:
  /// **'Check your question, then send'**
  String get voiceCheck;

  /// No description provided for @voiceDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get voiceDiscard;

  /// No description provided for @voiceEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get voiceEdit;

  /// No description provided for @voiceNothingHeard.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t hear anything. Tap the microphone and try again.'**
  String get voiceNothingHeard;

  /// No description provided for @listening.
  ///
  /// In en, this message translates to:
  /// **'Listening...'**
  String get listening;

  /// No description provided for @typeQuestion.
  ///
  /// In en, this message translates to:
  /// **'Type instead'**
  String get typeQuestion;

  /// No description provided for @askWithPhoto.
  ///
  /// In en, this message translates to:
  /// **'Ask with a photo'**
  String get askWithPhoto;

  /// No description provided for @typeHint.
  ///
  /// In en, this message translates to:
  /// **'Type your question'**
  String get typeHint;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @voiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Voice isn\'t available on this phone. Please type instead.'**
  String get voiceUnavailable;

  /// No description provided for @voiceNeedsInternet.
  ///
  /// In en, this message translates to:
  /// **'Voice typing needs internet on this phone. Please type your question instead.'**
  String get voiceNeedsInternet;

  /// No description provided for @youCanAsk.
  ///
  /// In en, this message translates to:
  /// **'You can ask'**
  String get youCanAsk;

  /// No description provided for @suggestMix.
  ///
  /// In en, this message translates to:
  /// **'How do I mix the spray?'**
  String get suggestMix;

  /// No description provided for @suggestVariety.
  ///
  /// In en, this message translates to:
  /// **'Which variety resists rust?'**
  String get suggestVariety;

  /// No description provided for @suggestWater.
  ///
  /// In en, this message translates to:
  /// **'When should I irrigate?'**
  String get suggestWater;

  /// No description provided for @suggestWeather.
  ///
  /// In en, this message translates to:
  /// **'Is the weather good for rust this week?'**
  String get suggestWeather;

  /// No description provided for @toolPhoto.
  ///
  /// In en, this message translates to:
  /// **'Checking the photo'**
  String get toolPhoto;

  /// No description provided for @toolKnowledge.
  ///
  /// In en, this message translates to:
  /// **'Looking in farming sources'**
  String get toolKnowledge;

  /// No description provided for @toolWeather.
  ///
  /// In en, this message translates to:
  /// **'Checking the weather'**
  String get toolWeather;

  /// No description provided for @toolWeb.
  ///
  /// In en, this message translates to:
  /// **'Searching the internet'**
  String get toolWeb;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking...'**
  String get thinking;

  /// No description provided for @thinkingLines.
  ///
  /// In en, this message translates to:
  /// **'Thinking...|Bashir is thinking...|Ruminating...|Chewing on it like a buffalo...|Combobulating...|Percolating...|Mulling it over...|Ploughing through it...|Germinating...|Winnowing...|Threshing it out...|Marinating...|Letting the answer ripen...|Taking a walk round the field...|Harvesting an answer...'**
  String get thinkingLines;

  /// No description provided for @runsOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Runs on your phone'**
  String get runsOnPhone;

  /// No description provided for @photoAttached.
  ///
  /// In en, this message translates to:
  /// **'Photo attached'**
  String get photoAttached;

  /// No description provided for @removePhoto.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get removePhoto;

  /// No description provided for @voiceReadUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This phone has no voice for this language. Ask someone to read it, or install a voice in the phone\'s settings.'**
  String get voiceReadUnavailable;

  /// No description provided for @stopListening.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopListening;

  /// No description provided for @myFieldTitle.
  ///
  /// In en, this message translates to:
  /// **'My field'**
  String get myFieldTitle;

  /// No description provided for @whenSown.
  ///
  /// In en, this message translates to:
  /// **'When did you sow?'**
  String get whenSown;

  /// No description provided for @sowStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get sowStart;

  /// No description provided for @sowMiddle.
  ///
  /// In en, this message translates to:
  /// **'Middle'**
  String get sowMiddle;

  /// No description provided for @sowEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get sowEnd;

  /// No description provided for @exactDate.
  ///
  /// In en, this message translates to:
  /// **'Pick the exact date'**
  String get exactDate;

  /// No description provided for @sownOnDate.
  ///
  /// In en, this message translates to:
  /// **'Sown {date}'**
  String sownOnDate(String date);

  /// No description provided for @fieldDay.
  ///
  /// In en, this message translates to:
  /// **'Day {days} after sowing'**
  String fieldDay(int days);

  /// No description provided for @cropNowAbout.
  ///
  /// In en, this message translates to:
  /// **'Your crop now, about'**
  String get cropNowAbout;

  /// No description provided for @stageEstimateNote.
  ///
  /// In en, this message translates to:
  /// **'Worked out from the sowing date. If your crop looks different, change it on a result.'**
  String get stageEstimateNote;

  /// No description provided for @skipForNow.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get skipForNow;

  /// No description provided for @addSowingDate.
  ///
  /// In en, this message translates to:
  /// **'Add your sowing date'**
  String get addSowingDate;

  /// No description provided for @addSowingDateWhy.
  ///
  /// In en, this message translates to:
  /// **'Then the app knows your crop\'s stage'**
  String get addSowingDateWhy;

  /// No description provided for @newSeasonSowing.
  ///
  /// In en, this message translates to:
  /// **'New crop? Add the sowing date'**
  String get newSeasonSowing;

  /// No description provided for @stageFromSowing.
  ///
  /// In en, this message translates to:
  /// **'Crop stage · day {days} after sowing'**
  String stageFromSowing(int days);

  /// No description provided for @editField.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get editField;

  /// No description provided for @fieldSaved.
  ///
  /// In en, this message translates to:
  /// **'Field saved'**
  String get fieldSaved;

  /// No description provided for @whyAndSafety.
  ///
  /// In en, this message translates to:
  /// **'Why, and safety'**
  String get whyAndSafety;

  /// No description provided for @notReviewedShort.
  ///
  /// In en, this message translates to:
  /// **'Not yet checked by an agronomist'**
  String get notReviewedShort;

  /// No description provided for @questionQueued.
  ///
  /// In en, this message translates to:
  /// **'Your question will be asked as soon as the advisor is ready.'**
  String get questionQueued;

  /// No description provided for @askAboutScanShown.
  ///
  /// In en, this message translates to:
  /// **'What should I do about this scan?'**
  String get askAboutScanShown;

  /// No description provided for @toolSprayAdvice.
  ///
  /// In en, this message translates to:
  /// **'Working out the spray advice'**
  String get toolSprayAdvice;

  /// No description provided for @toolFarmRecord.
  ///
  /// In en, this message translates to:
  /// **'Looking at your diary and scans'**
  String get toolFarmRecord;

  /// No description provided for @stepSprayAdvice.
  ///
  /// In en, this message translates to:
  /// **'Spray advice'**
  String get stepSprayAdvice;

  /// No description provided for @stepFarmRecord.
  ///
  /// In en, this message translates to:
  /// **'Your diary'**
  String get stepFarmRecord;

  /// No description provided for @stepPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get stepPhoto;

  /// No description provided for @stepGuide.
  ///
  /// In en, this message translates to:
  /// **'Farming guide'**
  String get stepGuide;

  /// No description provided for @stepWeather.
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get stepWeather;

  /// No description provided for @stepWeb.
  ///
  /// In en, this message translates to:
  /// **'Internet'**
  String get stepWeb;

  /// No description provided for @advisorStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped.'**
  String get advisorStopped;

  /// No description provided for @advisorTimedOut.
  ///
  /// In en, this message translates to:
  /// **'That took too long. Try a shorter question.'**
  String get advisorTimedOut;

  /// No description provided for @advisorCouldNotAnswer.
  ///
  /// In en, this message translates to:
  /// **'The advisor could not answer this. Try asking another way.'**
  String get advisorCouldNotAnswer;

  /// No description provided for @advisorNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'The app is still loading. Ask again in a moment.'**
  String get advisorNotLoaded;

  /// No description provided for @doseNotFromApp.
  ///
  /// In en, this message translates to:
  /// **'This amount is not from the app\'s spray advice. Check it on the packet or with the agriculture officer.'**
  String get doseNotFromApp;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get newConversation;

  /// No description provided for @fromGuide.
  ///
  /// In en, this message translates to:
  /// **'From the farming guide'**
  String get fromGuide;

  /// No description provided for @readAnswer.
  ///
  /// In en, this message translates to:
  /// **'Read the answer aloud'**
  String get readAnswer;

  /// No description provided for @pastConversations.
  ///
  /// In en, this message translates to:
  /// **'Past conversations'**
  String get pastConversations;

  /// No description provided for @noPastConversations.
  ///
  /// In en, this message translates to:
  /// **'No saved conversations yet. Your conversations are saved on this phone.'**
  String get noPastConversations;

  /// No description provided for @deleteConversationTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation?'**
  String get deleteConversationTitle;

  /// No description provided for @deleteConversationBody.
  ///
  /// In en, this message translates to:
  /// **'It will be removed from this phone. This cannot be undone.'**
  String get deleteConversationBody;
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
