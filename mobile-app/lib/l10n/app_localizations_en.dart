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
  String get decisionSpray => 'Time to spray';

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
  String get weatherNoPhoneLocation =>
      'Weather not used: the app can\'t read the phone\'s location. Rust spreads faster in damp weather, so allow location for better advice.';

  @override
  String get allowLocation => 'Allow location';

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

  @override
  String get rustLegend => 'Red = rust';

  @override
  String get holdForOriginal => 'Hold: original';

  @override
  String get howMuchRust => 'How much rust?';

  @override
  String get scaleClean => 'Clean';

  @override
  String get scaleLittle => 'A little';

  @override
  String get scaleMedium => 'Medium';

  @override
  String get scaleMuch => 'A lot';

  @override
  String get scaleSevere => 'Severe';

  @override
  String get fractionTiny => 'a tiny part';

  @override
  String get fractionTenth => 'about a tenth';

  @override
  String get fractionFifth => 'about a fifth';

  @override
  String get fractionThird => 'about a third';

  @override
  String get fractionHalf => 'about half';

  @override
  String get fractionMost => 'most';

  @override
  String rustShareSentence(String fraction) {
    return '$fraction of the leaf has rust';
  }

  @override
  String get chipDampNights => 'Cool, damp nights';

  @override
  String get chipHotDays => 'Hot days';

  @override
  String get chipDryWeather => 'No rust weather';

  @override
  String get chipNoSprayYet => 'No spray yet';

  @override
  String chipSprayedAgo(String when) {
    return 'Sprayed $when';
  }

  @override
  String get varietyLabel => 'Wheat variety';

  @override
  String get tellUs => 'Tell us';

  @override
  String get change => 'Change';

  @override
  String get otherVariety => 'Another';

  @override
  String get whichMedicine => 'Which medicine?';

  @override
  String get orSameIngredient => 'or any with the same ingredient';

  @override
  String get perTank => 'One tank (16 L)';

  @override
  String get perTankPending => '[expert to confirm]';

  @override
  String get perAcre => 'One acre';

  @override
  String amountGrams(String amount) {
    return '$amount g';
  }

  @override
  String amountMl(String amount) {
    return '$amount ml';
  }

  @override
  String get showDealer => 'Show to the dealer';

  @override
  String get otherMedicines => 'Other medicines';

  @override
  String get askAboutThis => 'Ask about this';

  @override
  String get expertDetails => 'Details for experts';

  @override
  String get listen => 'Listen';

  @override
  String get stageQuestion => 'Does your crop look like this?';

  @override
  String get stageShortTillering => 'Tillering';

  @override
  String get stageShortJointing => 'Stem growing';

  @override
  String get stageShortFlagLeaf => 'Flag leaf';

  @override
  String get stageShortHeading => 'Ears out';

  @override
  String get stageShortGrainFill => 'Grain filling';

  @override
  String get stageShortRipening => 'Ripening';

  @override
  String get iNeedThis => 'I need this medicine';

  @override
  String get yourArea => 'Your area';

  @override
  String get acres => 'acres';

  @override
  String get totalAmount => 'Total';

  @override
  String get dealerNote =>
      'Check the amount against the packet. This screen is large so it reads in sunlight.';

  @override
  String get increase => 'More';

  @override
  String get decrease => 'Less';

  @override
  String get close => 'Close';

  @override
  String get back => 'Back';

  @override
  String get askExpertTitle => 'Ask an expert';

  @override
  String get askExpertBody =>
      'The full advice for this problem isn\'t in the app yet. Talk to your agriculture officer before spraying.';

  @override
  String get askAdvisorRow => 'Ask the app\'s advisor';

  @override
  String get speakQuestion => 'Ask by speaking';

  @override
  String get wrongRetake => 'Looks wrong? Take another photo';

  @override
  String appIsSure(String percent) {
    return 'The app is $percent sure';
  }

  @override
  String get greeting => 'Assalam o Alaikum';

  @override
  String get todayTitle => 'Today';

  @override
  String get todayCheckField => 'Check your field again';

  @override
  String todayCheckFieldWhy(int days) {
    return 'It\'s been $days days since your last scan';
  }

  @override
  String todayCheckInDays(int days) {
    return 'Next field check in $days days';
  }

  @override
  String get todaySprayProtecting => 'Your spray is protecting the crop';

  @override
  String todaySprayDaysLeft(int days) {
    return '$days more days';
  }

  @override
  String get todaySprayWornOff => 'Your last spray has worn off';

  @override
  String get todayDidYouSpray => 'Did you spray?';

  @override
  String get yesSprayed => 'Yes';

  @override
  String get notYet => 'Not yet';

  @override
  String get worksOffline => 'Works without internet';

  @override
  String get fromGallery => 'From gallery';

  @override
  String get seeAll => 'All';

  @override
  String get firstScanHint =>
      'Take a close photo of one wheat leaf. The app tells you if it has rust and what to do.';

  @override
  String get verdictChipSpray => 'Spray';

  @override
  String get verdictChipWatch => 'Watch';

  @override
  String get verdictChipOk => 'OK';

  @override
  String get photoGuideTitle => 'Take a good photo like this';

  @override
  String get photoGuideGood => 'One leaf, close up, filling the picture';

  @override
  String get photoGuideFar => 'Too far';

  @override
  String get photoGuideBlurry => 'Blurry';

  @override
  String get photoGuideDark => 'Too dark';

  @override
  String get photoGuideDaylight => 'In daylight, not in shade';

  @override
  String get photoGuideSteady => 'Hold the phone still';

  @override
  String get openCamera => 'Open the camera';

  @override
  String get photoTips => 'Photo tips';

  @override
  String get processingTitle => 'Checking the photo';

  @override
  String get stepLeafFound => 'Wheat leaf found';

  @override
  String get stepChecking => 'Looking at the photo';

  @override
  String get stepMeasuring => 'Measuring the rust';

  @override
  String get stepAdvice => 'Preparing advice';

  @override
  String processingHint(int seconds) {
    return 'No internet needed · about $seconds seconds';
  }

  @override
  String get retakeCloserTitle => 'A bit closer';

  @override
  String get retakeNotLeafBody =>
      'This doesn\'t look like a crop leaf. Show one leaf, close up.';

  @override
  String get retakeUnsureBody =>
      'The app isn\'t sure about this photo. Take it closer, in daylight.';

  @override
  String get yourPhoto => 'Your photo';

  @override
  String get likeThis => 'Like this';

  @override
  String get takeAgain => 'Take the photo again';

  @override
  String get scanFailedFriendly => 'Something went wrong. Please try again.';

  @override
  String get modelsFailedFriendly =>
      'The app couldn\'t start its checker. Close the app and open it again.';

  @override
  String get chooseLanguage => 'Choose your language';

  @override
  String get comingSoon => 'Coming soon';

  @override
  String get punjabi => 'Punjabi';

  @override
  String get welcomeTitle => 'Spot wheat rust, spray at the right time';

  @override
  String get welcomeStep1 => 'Take a photo of one leaf';

  @override
  String get welcomeStep1Sub => 'Close up, in daylight';

  @override
  String get welcomeStep2 => 'The app measures the rust';

  @override
  String get welcomeStep2Sub => 'How much of the leaf is affected';

  @override
  String get welcomeStep3 => 'Spray or not';

  @override
  String get welcomeStep3Sub => 'Which medicine, how much';

  @override
  String get locationTitle => 'Your location, for the weather';

  @override
  String get locationBody =>
      'The local weather tells whether rust will spread. Only a rough location goes to a free weather service; nothing else about you does.';

  @override
  String get allowAndStart => 'Allow and start';

  @override
  String get startWithoutLocation => 'Start without location';

  @override
  String advisorDownloadTitle(String size) {
    return 'Download the advisor ($size)?';
  }

  @override
  String get advisorDownloadBody =>
      'This is a one-time download, about as much data as 3 hours of video. Use Wi-Fi if you can. After that the advisor works without internet.';

  @override
  String get advisorDownloadConfirm => 'Download';

  @override
  String get thisWeek => 'This week';

  @override
  String get earlier => 'Earlier';

  @override
  String protectionDaysLeft(int days) {
    return '$days more days of protection';
  }

  @override
  String sprayedOnDay(String when) {
    return 'Sprayed $when';
  }

  @override
  String checkAgainOn(String date) {
    return 'Check again $date';
  }

  @override
  String get entryDeleted => 'Entry deleted';

  @override
  String get advisorIntroTitle => 'Ask about your wheat';

  @override
  String get advisorIntroBody =>
      'Ask by speaking, in Urdu or English. The advisor answers from checked farming sources and runs on your phone.';

  @override
  String get advisorStart => 'Start the advisor';

  @override
  String get advisorDownloading => 'Downloading the advisor';

  @override
  String get advisorPreparing => 'Getting the advisor ready';

  @override
  String get advisorPreparingLines =>
      'Getting the advisor ready|Waking Bashir up...|Bashir is tying his turban...|Feeding the buffaloes first...|Filling the tea flask...|Starting the tractor...|Sharpening the sickle...|Nearly there...';

  @override
  String get advisorFailed =>
      'The advisor couldn\'t start. Check the internet and try again.';

  @override
  String get tryAgain => 'Try again';

  @override
  String get holdToSpeak => 'Hold and speak';

  @override
  String get tapToSpeak => 'Tap and speak';

  @override
  String get tapToStop => 'Listening. Tap when you are done';

  @override
  String get voiceCheck => 'Check your question, then send';

  @override
  String get voiceDiscard => 'Discard';

  @override
  String get voiceEdit => 'Edit';

  @override
  String get voiceNothingHeard =>
      'Didn\'t hear anything. Tap the microphone and try again.';

  @override
  String get listening => 'Listening...';

  @override
  String get typeQuestion => 'Type instead';

  @override
  String get askWithPhoto => 'Ask with a photo';

  @override
  String get typeHint => 'Type your question';

  @override
  String get send => 'Send';

  @override
  String get voiceUnavailable =>
      'Voice isn\'t available on this phone. Please type instead.';

  @override
  String get voiceNeedsInternet =>
      'Voice typing needs internet on this phone. Please type your question instead.';

  @override
  String get youCanAsk => 'You can ask';

  @override
  String get suggestMix => 'How do I mix the spray?';

  @override
  String get suggestVariety => 'Which variety resists rust?';

  @override
  String get suggestWater => 'When should I irrigate?';

  @override
  String get suggestWeather => 'Is the weather good for rust this week?';

  @override
  String get toolPhoto => 'Checking the photo';

  @override
  String get toolKnowledge => 'Looking in farming sources';

  @override
  String get toolWeather => 'Checking the weather';

  @override
  String get toolWeb => 'Searching the internet';

  @override
  String get thinking => 'Thinking...';

  @override
  String get thinkingLines =>
      'Thinking...|Bashir is thinking...|Ruminating...|Chewing on it like a buffalo...|Combobulating...|Percolating...|Mulling it over...|Ploughing through it...|Germinating...|Winnowing...|Threshing it out...|Marinating...|Letting the answer ripen...|Taking a walk round the field...|Harvesting an answer...';

  @override
  String get runsOnPhone => 'Runs on your phone';

  @override
  String get photoAttached => 'Photo attached';

  @override
  String get removePhoto => 'Remove photo';

  @override
  String get voiceReadUnavailable =>
      'This phone has no voice for this language. Ask someone to read it, or install a voice in the phone\'s settings.';

  @override
  String get stopListening => 'Stop';

  @override
  String get myFieldTitle => 'My field';

  @override
  String get whenSown => 'When did you sow?';

  @override
  String get sowStart => 'Start';

  @override
  String get sowMiddle => 'Middle';

  @override
  String get sowEnd => 'End';

  @override
  String get exactDate => 'Pick the exact date';

  @override
  String sownOnDate(String date) {
    return 'Sown $date';
  }

  @override
  String fieldDay(int days) {
    return 'Day $days after sowing';
  }

  @override
  String get cropNowAbout => 'Your crop now, about';

  @override
  String get stageEstimateNote =>
      'Worked out from the sowing date. If your crop looks different, change it on a result.';

  @override
  String get skipForNow => 'Skip for now';

  @override
  String get addSowingDate => 'Add your sowing date';

  @override
  String get addSowingDateWhy => 'Then the app knows your crop\'s stage';

  @override
  String get newSeasonSowing => 'New crop? Add the sowing date';

  @override
  String stageFromSowing(int days) {
    return 'Crop stage · day $days after sowing';
  }

  @override
  String get editField => 'Change';

  @override
  String get fieldSaved => 'Field saved';

  @override
  String get whyAndSafety => 'Why, and safety';

  @override
  String get notReviewedShort => 'Not yet checked by an agronomist';

  @override
  String get questionQueued =>
      'Your question will be asked as soon as the advisor is ready.';

  @override
  String get askAboutScanShown => 'What should I do about this scan?';

  @override
  String get toolSprayAdvice => 'Working out the spray advice';

  @override
  String get toolFarmRecord => 'Looking at your diary and scans';

  @override
  String get stepSprayAdvice => 'Spray advice';

  @override
  String get stepFarmRecord => 'Your diary';

  @override
  String get stepPhoto => 'Photo';

  @override
  String get stepGuide => 'Farming guide';

  @override
  String get stepWeather => 'Weather';

  @override
  String get stepWeb => 'Internet';

  @override
  String get advisorStopped => 'Stopped.';

  @override
  String get advisorTimedOut => 'That took too long. Try a shorter question.';

  @override
  String get advisorCouldNotAnswer =>
      'The advisor could not answer this. Try asking another way.';

  @override
  String get advisorNotLoaded =>
      'The app is still loading. Ask again in a moment.';

  @override
  String get doseNotFromApp =>
      'This amount is not from the app\'s spray advice. Check it on the packet or with the agriculture officer.';

  @override
  String get newConversation => 'New conversation';

  @override
  String get fromGuide => 'From the farming guide';

  @override
  String get readAnswer => 'Read the answer aloud';

  @override
  String get pastConversations => 'Past conversations';

  @override
  String get noPastConversations =>
      'No saved conversations yet. Your conversations are saved on this phone.';

  @override
  String get deleteConversationTitle => 'Delete this conversation?';

  @override
  String get deleteConversationBody =>
      'It will be removed from this phone. This cannot be undone.';
}
