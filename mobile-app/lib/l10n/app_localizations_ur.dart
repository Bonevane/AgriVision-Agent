// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Urdu (`ur`).
class AppLocalizationsUr extends AppLocalizations {
  AppLocalizationsUr([String locale = 'ur']) : super(locale);

  @override
  String get appTitle => 'ایگری وژن';

  @override
  String get navScan => 'سکین';

  @override
  String get navDiary => 'ڈائری';

  @override
  String get navAdvisor => 'مشیر';

  @override
  String get switchLanguage => 'English';

  @override
  String get switchLanguageTooltip => 'انگریزی میں دیکھیں';

  @override
  String get cancel => 'منسوخ';

  @override
  String get delete => 'مٹائیں';

  @override
  String get ok => 'ٹھیک ہے';

  @override
  String get undo => 'واپس لیں';

  @override
  String get today => 'آج';

  @override
  String get yesterday => 'کل';

  @override
  String get todayInline => 'آج';

  @override
  String get yesterdayInline => 'کل';

  @override
  String daysAgo(int days) {
    return '$days دن پہلے';
  }

  @override
  String get takePhoto => 'پتے کی تصویر لیں';

  @override
  String get chooseFromGallery => 'گیلری سے چنیں';

  @override
  String get gettingReady => 'تیار ہو رہا ہے...';

  @override
  String get pastScans => 'پچھلے سکین';

  @override
  String get noScansYet =>
      'ابھی کوئی سکین نہیں۔ آپ کے سکین اسی فون پر محفوظ ہوتے ہیں۔';

  @override
  String get stageChecking => 'تصویر دیکھی جا رہی ہے...';

  @override
  String get stageMeasuring => 'کنگی ناپی جا رہی ہے...';

  @override
  String get stageSaving => 'محفوظ ہو رہا ہے...';

  @override
  String get stageDone => 'مکمل';

  @override
  String scanFailed(String error) {
    return 'سکین نہیں ہو سکا: $error';
  }

  @override
  String modelsFailed(String error) {
    return 'ماڈل لوڈ نہیں ہو سکے: $error';
  }

  @override
  String get retakeNotLeafTitle => 'یہ فصل کا پتہ نہیں لگتا';

  @override
  String get retakeUnsureTitle => 'اس تصویر کے بارے میں یقین نہیں';

  @override
  String get retakeTips =>
      'براہِ مہربانی دوبارہ تصویر لیں:\n\n•  ایک پتہ، جو تصویر کا زیادہ حصہ بھرے\n•  دن کی روشنی میں، سائے میں نہیں\n•  فون ساکن رکھیں تاکہ تصویر صاف آئے';

  @override
  String historyRustPercent(String percent) {
    return '$percent% کنگی';
  }

  @override
  String get scanResultTitle => 'سکین کا نتیجہ';

  @override
  String get deleteScanTitle => 'یہ سکین مٹا دیں؟';

  @override
  String get deleteScanBody => 'تصویر اور نتیجہ اس فون سے ہٹا دیے جائیں گے۔';

  @override
  String get dummyModelBanner =>
      'آزمائشی ورژن: فصل پہچاننے والا ماڈل ابھی تیار نہیں، اس لیے صرف گندم کی پیلی کنگی چیک کی جاتی ہے۔';

  @override
  String get showRustInRed => 'کنگی سرخ رنگ میں دکھائیں';

  @override
  String get noStripeRustFound => 'پیلی کنگی نہیں ملی';

  @override
  String percentSure(int percent) {
    return '$percent% یقین';
  }

  @override
  String get leafAreaWithRust => 'پتے پر کنگی کا حصہ';

  @override
  String get severity => 'شدت';

  @override
  String get cobbScore => 'کوب سکور';

  @override
  String get severityHealthy => 'صحت مند';

  @override
  String get severityTrace => 'بہت معمولی';

  @override
  String get severityVeryLow => 'بہت کم';

  @override
  String get severityLow => 'کم';

  @override
  String get severityModerate => 'درمیانی';

  @override
  String get severityHigh => 'زیادہ';

  @override
  String get severityVeryHigh => 'بہت زیادہ';

  @override
  String get severitySevere => 'شدید';

  @override
  String get whatToDo => 'کیا کریں';

  @override
  String get noAdviceYet =>
      'اس مسئلے کے لیے ابھی مشورہ نہیں لکھا گیا۔ مشیر ٹیب سے پوچھیں یا اپنے علاقے کے زراعت آفیسر سے رابطہ کریں۔';

  @override
  String get aboutYourCrop => 'آپ کی فصل کے بارے میں';

  @override
  String get cropStage => 'فصل کا مرحلہ';

  @override
  String get varietyQuestion => 'کیا آپ کی قسم پیلی کنگی کے خلاف مزاحم ہے؟';

  @override
  String get dontKnow => 'معلوم نہیں';

  @override
  String get stageTillering => 'شاخیں نکل رہی ہیں (پودے پھیل رہے ہیں)';

  @override
  String get stageJointing => 'تنا بڑھ رہا ہے (گانٹھیں بن رہی ہیں)';

  @override
  String get stageFlagLeaf => 'جھنڈا پتہ (فلیگ لیف) نکل آیا / گوبھ';

  @override
  String get stageHeading => 'سٹے نکل آئے / پھول آ رہے ہیں';

  @override
  String get stageGrainFill => 'دانہ بن رہا ہے (دودھیا یا نرم)';

  @override
  String get stageRipening => 'فصل پک رہی ہے (پیلی ہو رہی ہے)';

  @override
  String get varietySusceptible => 'نہیں، اسے آسانی سے کنگی لگتی ہے';

  @override
  String get varietyModerate => 'کچھ حد تک مزاحم';

  @override
  String get varietyResistant => 'ہاں، مزاحم ہے';

  @override
  String get decisionNoSpray => 'سپرے کی ضرورت نہیں';

  @override
  String get decisionMonitor => 'نظر رکھیں';

  @override
  String get decisionSpray => 'سپرے کریں';

  @override
  String get weatherLoading => 'پچھلے 3 دن کا موسم دیکھا جا رہا ہے...';

  @override
  String weatherFavourable(int hours) {
    return 'موسم: پچھلے 3 دنوں میں ٹھنڈے اور نم گھنٹے تھے جن میں کنگی پھیلتی ہے (لگاتار $hours گھنٹے)۔';
  }

  @override
  String get weatherHot =>
      'موسم: حال ہی میں گرم دن رہے۔ گرمی میں کنگی سست ہو جاتی ہے۔';

  @override
  String get weatherNoRisk =>
      'موسم: پچھلے 3 دنوں میں کنگی پھیلنے والے حالات نہیں تھے۔';

  @override
  String get weatherOffline => 'موسم: دستیاب نہیں (انٹرنیٹ نہیں)۔';

  @override
  String get weatherNoLocation =>
      'موسم: دستیاب نہیں (اس سکین کا مقام معلوم نہیں)۔';

  @override
  String get weatherNoPhoneLocation =>
      'موسم شامل نہیں: ایپ فون کا مقام نہیں پڑھ سکی۔ نم موسم میں کنگی تیزی سے پھیلتی ہے، اس لیے بہتر مشورے کے لیے مقام کی اجازت دیں۔';

  @override
  String get allowLocation => 'مقام کی اجازت دیں';

  @override
  String get lastSprayNone =>
      'آخری سپرے: کوئی درج نہیں۔ سپرے ڈائری ٹیب میں درج کریں۔';

  @override
  String lastSpray(String when) {
    return 'آخری سپرے: $when۔';
  }

  @override
  String lastSprayWithProduct(String when, String product) {
    return 'آخری سپرے: $when ($product)۔';
  }

  @override
  String checkAgainInDays(int days) {
    return '$days دن بعد کھیت دوبارہ دیکھیں۔';
  }

  @override
  String get fungicidesTitle =>
      'پاکستان میں پیلی کنگی کے لیے استعمال ہونے والی پھپھوندی کش دوائیں';

  @override
  String get pickOneProduct =>
      'ان میں سے ایک چنیں۔ برانڈ کے بجائے لیبل پر لکھے اصل جزو (ایکٹو انگریڈینٹ) کے نام سے خریدیں۔';

  @override
  String fracGroup(String groups) {
    return 'FRAC گروپ $groups';
  }

  @override
  String phiDays(int days) {
    return 'سپرے کے بعد کٹائی سے پہلے $days دن انتظار کریں۔';
  }

  @override
  String get phiReadLabel => 'کٹائی سے پہلے انتظار کے دن: لیبل پر دیکھیں۔';

  @override
  String get notReviewedWarning =>
      'یہ مشورہ ابھی کسی زرعی ماہر نے چیک نہیں کیا۔ سپرے سے پہلے اپنے علاقے کے زراعت آفیسر سے تصدیق کریں۔';

  @override
  String whySources(int count) {
    return 'کیوں؟ ($count حوالے)';
  }

  @override
  String get iSprayedButton => 'میں نے سپرے کیا';

  @override
  String get activitySprayed => 'سپرے کیا';

  @override
  String get activityIrrigated => 'پانی لگایا';

  @override
  String get activityFertilised => 'کھاد ڈالی';

  @override
  String get logSpray => 'میں نے سپرے کیا';

  @override
  String get logIrrigate => 'میں نے پانی لگایا';

  @override
  String get logFertilise => 'میں نے کھاد ڈالی';

  @override
  String get whatDidYouDo => 'آج آپ نے کیا کیا؟';

  @override
  String get diaryTitle => 'ڈائری';

  @override
  String get diaryEmpty =>
      'ابھی کچھ درج نہیں۔ سپرے درج کرنے سے ایپ کو پتا چلتا ہے کہ آپ دوبارہ کب سپرے کر سکتے ہیں۔';

  @override
  String savedActivity(String activity) {
    return 'محفوظ ہو گیا: $activity';
  }

  @override
  String get deleteEntryTitle => 'یہ اندراج مٹا دیں؟';

  @override
  String activityWhen(String activity) {
    return '$activity: کب؟';
  }

  @override
  String get otherDay => 'کوئی اور دن';

  @override
  String get whichFungicide => 'کون سی دوا؟';

  @override
  String get otherFungicide => 'کوئی اور / معلوم نہیں';

  @override
  String get save => 'محفوظ کریں';

  @override
  String get rustLegend => 'سرخ = کنگی';

  @override
  String get holdForOriginal => 'دبائیں: اصل';

  @override
  String get howMuchRust => 'کنگی کتنی ہے؟';

  @override
  String get scaleClean => 'صاف';

  @override
  String get scaleLittle => 'تھوڑی';

  @override
  String get scaleMedium => 'درمیانی';

  @override
  String get scaleMuch => 'زیادہ';

  @override
  String get scaleSevere => 'شدید';

  @override
  String get fractionTiny => 'بہت تھوڑا حصہ';

  @override
  String get fractionTenth => 'تقریباً دسواں حصہ';

  @override
  String get fractionFifth => 'تقریباً پانچواں حصہ';

  @override
  String get fractionThird => 'تقریباً تیسرا حصہ';

  @override
  String get fractionHalf => 'تقریباً آدھا حصہ';

  @override
  String get fractionMost => 'زیادہ تر حصہ';

  @override
  String rustShareSentence(String fraction) {
    return 'پتے کا $fraction متاثر ہے';
  }

  @override
  String get chipDampNights => 'ٹھنڈی نم راتیں';

  @override
  String get chipHotDays => 'گرم دن';

  @override
  String get chipDryWeather => 'کنگی کا موسم نہیں';

  @override
  String get chipNoSprayYet => 'ابھی تک سپرے نہیں';

  @override
  String chipSprayedAgo(String when) {
    return 'سپرے: $when';
  }

  @override
  String get varietyLabel => 'گندم کی قسم';

  @override
  String get tellUs => 'بتائیں';

  @override
  String get change => 'بدلیں';

  @override
  String get otherVariety => 'کوئی اور';

  @override
  String get whichMedicine => 'کون سی دوا؟';

  @override
  String get orSameIngredient => 'یا اسی جزو والی کوئی دوا';

  @override
  String get perTank => 'ایک ٹینکی (16 لیٹر)';

  @override
  String get perTankPending => '[ ماہر کی تصدیق ]';

  @override
  String get perAcre => 'ایک ایکڑ';

  @override
  String amountGrams(String amount) {
    return '$amount گرام';
  }

  @override
  String amountMl(String amount) {
    return '$amount ملی لیٹر';
  }

  @override
  String get showDealer => 'دکاندار کو دکھائیں';

  @override
  String get otherMedicines => 'دوسری دوائیں';

  @override
  String get askAboutThis => 'اس بارے میں پوچھیں';

  @override
  String get expertDetails => 'ماہرین کے لیے تفصیل';

  @override
  String get listen => 'سنیں';

  @override
  String get stageQuestion => 'آپ کی فصل ایسی دکھتی ہے؟';

  @override
  String get stageShortTillering => 'شاخیں نکلیں';

  @override
  String get stageShortJointing => 'تنا بڑھ رہا ہے';

  @override
  String get stageShortFlagLeaf => 'جھنڈا پتہ';

  @override
  String get stageShortHeading => 'سٹے نکلے';

  @override
  String get stageShortGrainFill => 'دانہ بن رہا';

  @override
  String get stageShortRipening => 'پک رہی ہے';

  @override
  String get iNeedThis => 'مجھے یہ دوا چاہیے';

  @override
  String get yourArea => 'آپ کا رقبہ';

  @override
  String get acres => 'ایکڑ';

  @override
  String get totalAmount => 'کل مقدار';

  @override
  String get dealerNote =>
      'مقدار پیکٹ پر لکھی ہدایات سے ملا لیں۔ اسکرین دھوپ میں پڑھنے کے لیے بڑی رکھی گئی ہے۔';

  @override
  String get increase => 'زیادہ';

  @override
  String get decrease => 'کم';

  @override
  String get close => 'بند کریں';

  @override
  String get back => 'واپس';

  @override
  String get askExpertTitle => 'ماہر سے پوچھیں';

  @override
  String get askExpertBody =>
      'اس بیماری کا پورا مشورہ ابھی ایپ میں نہیں۔ سپرے سے پہلے زراعت آفیسر سے بات کریں۔';

  @override
  String get askAdvisorRow => 'ایپ کے مشیر سے پوچھیں';

  @override
  String get speakQuestion => 'بول کر سوال کریں';

  @override
  String get wrongRetake => 'غلط لگے تو دوبارہ تصویر لیں';

  @override
  String appIsSure(String percent) {
    return 'ایپ کو $percent یقین ہے';
  }

  @override
  String get greeting => 'السلام علیکم';

  @override
  String get todayTitle => 'آج';

  @override
  String get todayCheckField => 'کھیت دوبارہ دیکھیں';

  @override
  String todayCheckFieldWhy(int days) {
    return 'پچھلے سکین کو $days دن ہو گئے';
  }

  @override
  String todayCheckInDays(int days) {
    return '$days دن بعد کھیت دیکھیں';
  }

  @override
  String get todaySprayProtecting => 'سپرے فصل کو بچا رہا ہے';

  @override
  String todaySprayDaysLeft(int days) {
    return '$days دن مزید';
  }

  @override
  String get todaySprayWornOff => 'پچھلے سپرے کا اثر ختم ہو گیا';

  @override
  String get todayDidYouSpray => 'کیا آپ نے سپرے کیا؟';

  @override
  String get yesSprayed => 'ہاں';

  @override
  String get notYet => 'ابھی نہیں';

  @override
  String get worksOffline => 'انٹرنیٹ کے بغیر';

  @override
  String get fromGallery => 'گیلری سے';

  @override
  String get seeAll => 'سب';

  @override
  String get firstScanHint =>
      'گندم کے ایک پتے کی قریب سے تصویر لیں۔ ایپ بتائے گی کہ کنگی ہے یا نہیں اور کیا کرنا ہے۔';

  @override
  String get verdictChipSpray => 'سپرے';

  @override
  String get verdictChipWatch => 'نظر رکھیں';

  @override
  String get verdictChipOk => 'ٹھیک';

  @override
  String get photoGuideTitle => 'اچھی تصویر ایسے لیں';

  @override
  String get photoGuideGood => 'ایک پتہ، قریب سے، پوری تصویر بھرے';

  @override
  String get photoGuideFar => 'بہت دور';

  @override
  String get photoGuideBlurry => 'دھندلی';

  @override
  String get photoGuideDark => 'اندھیرا';

  @override
  String get photoGuideDaylight => 'دن کی روشنی میں، سائے میں نہیں';

  @override
  String get photoGuideSteady => 'فون ساکن رکھیں تاکہ تصویر صاف آئے';

  @override
  String get openCamera => 'کیمرہ کھولیں';

  @override
  String get photoTips => 'تصویر کے طریقے';

  @override
  String get processingTitle => 'تصویر کی جانچ ہو رہی ہے';

  @override
  String get stepLeafFound => 'گندم کا پتہ ملا';

  @override
  String get stepChecking => 'تصویر دیکھی جا رہی ہے';

  @override
  String get stepMeasuring => 'کنگی ناپی جا رہی ہے';

  @override
  String get stepAdvice => 'مشورہ تیار ہو رہا ہے';

  @override
  String processingHint(int seconds) {
    return 'انٹرنیٹ کی ضرورت نہیں · تقریباً $seconds سیکنڈ';
  }

  @override
  String get retakeCloserTitle => 'ذرا قریب سے';

  @override
  String get retakeNotLeafBody =>
      'یہ فصل کا پتہ نہیں لگتا۔ ایک پتہ قریب سے دکھائیں۔';

  @override
  String get retakeUnsureBody =>
      'ایپ کو اس تصویر کا یقین نہیں۔ قریب سے، دن کی روشنی میں لیں۔';

  @override
  String get yourPhoto => 'آپ کی تصویر';

  @override
  String get likeThis => 'ایسی تصویر';

  @override
  String get takeAgain => 'دوبارہ تصویر لیں';

  @override
  String get scanFailedFriendly => 'کچھ غلط ہو گیا۔ دوبارہ کوشش کریں۔';

  @override
  String get modelsFailedFriendly =>
      'ایپ جانچ شروع نہیں کر سکی۔ ایپ بند کر کے دوبارہ کھولیں۔';

  @override
  String get chooseLanguage => 'اپنی زبان چنیں';

  @override
  String get comingSoon => 'جلد';

  @override
  String get punjabi => 'پنجابی';

  @override
  String get welcomeTitle => 'گندم کی کنگی پہچانیں، صحیح وقت پر سپرے کریں';

  @override
  String get welcomeStep1 => 'ایک پتے کی تصویر لیں';

  @override
  String get welcomeStep1Sub => 'قریب سے، دن کی روشنی میں';

  @override
  String get welcomeStep2 => 'ایپ کنگی ناپے گی';

  @override
  String get welcomeStep2Sub => 'پتے کا کتنا حصہ متاثر ہے';

  @override
  String get welcomeStep3 => 'سپرے کریں یا نہیں';

  @override
  String get welcomeStep3Sub => 'کون سی دوا، کتنی مقدار';

  @override
  String get locationTitle => 'موسم کے لیے آپ کا مقام';

  @override
  String get locationBody =>
      'علاقے کا موسم بتاتا ہے کہ کنگی پھیلے گی یا نہیں۔ صرف اندازاً مقام ایک مفت موسمی سروس کو جاتا ہے، آپ کے بارے میں اور کچھ نہیں۔';

  @override
  String get allowAndStart => 'اجازت دیں اور شروع کریں';

  @override
  String get startWithoutLocation => 'مقام کے بغیر شروع کریں';

  @override
  String advisorDownloadTitle(String size) {
    return 'مشیر ڈاؤن لوڈ کریں؟ ($size)';
  }

  @override
  String get advisorDownloadBody =>
      'یہ ایک بار کا ڈاؤن لوڈ ہے، تقریباً 3 گھنٹے کی ویڈیو جتنا ڈیٹا۔ ہو سکے تو وائی فائی استعمال کریں۔ اس کے بعد مشیر انٹرنیٹ کے بغیر چلے گا۔';

  @override
  String get advisorDownloadConfirm => 'ڈاؤن لوڈ کریں';

  @override
  String get thisWeek => 'اس ہفتے';

  @override
  String get earlier => 'پہلے';

  @override
  String protectionDaysLeft(int days) {
    return '$days دن مزید بچاؤ';
  }

  @override
  String sprayedOnDay(String when) {
    return 'سپرے: $when';
  }

  @override
  String checkAgainOn(String date) {
    return 'دوبارہ دیکھیں: $date';
  }

  @override
  String get entryDeleted => 'اندراج مٹا دیا گیا';

  @override
  String get advisorIntroTitle => 'اپنی گندم کے بارے میں پوچھیں';

  @override
  String get advisorIntroBody =>
      'اردو یا انگریزی میں بول کر پوچھیں۔ مشیر جانچے ہوئے زرعی ذرائع سے جواب دیتا ہے اور آپ کے فون پر چلتا ہے۔';

  @override
  String get advisorStart => 'مشیر شروع کریں';

  @override
  String get advisorDownloading => 'مشیر ڈاؤن لوڈ ہو رہا ہے';

  @override
  String get advisorPreparing => 'مشیر تیار ہو رہا ہے';

  @override
  String get advisorPreparingLines =>
      'مشیر تیار ہو رہا ہے|بشیر کو جگا رہے ہیں...|بشیر پگڑی باندھ رہا ہے...|پہلے بھینسوں کو چارہ ڈال رہا ہے...|چائے کا تھرماس بھر رہا ہے...|ٹریکٹر اسٹارٹ کر رہا ہے...|درانتی تیز کر رہا ہے...|بس تھوڑی دیر اور...';

  @override
  String get advisorFailed =>
      'مشیر شروع نہیں ہو سکا۔ انٹرنیٹ چیک کر کے دوبارہ کوشش کریں۔';

  @override
  String get tryAgain => 'دوبارہ کوشش کریں';

  @override
  String get holdToSpeak => 'دبا کر رکھیں اور بولیں';

  @override
  String get tapToSpeak => 'دبائیں اور بولیں';

  @override
  String get tapToStop => 'سن رہا ہے۔ بات ختم ہو تو دبائیں';

  @override
  String get voiceCheck => 'اپنا سوال دیکھیں، پھر بھیجیں';

  @override
  String get voiceDiscard => 'مٹا دیں';

  @override
  String get voiceEdit => 'درست کریں';

  @override
  String get voiceNothingHeard =>
      'آواز سنائی نہیں دی۔ مائیک دبا کر دوبارہ بولیں۔';

  @override
  String get listening => 'سن رہا ہے...';

  @override
  String get typeQuestion => 'لکھ کر پوچھیں';

  @override
  String get askWithPhoto => 'تصویر کے ساتھ پوچھیں';

  @override
  String get typeHint => 'اپنا سوال لکھیں';

  @override
  String get send => 'بھیجیں';

  @override
  String get voiceUnavailable =>
      'اس فون پر آواز سے پوچھنا دستیاب نہیں۔ لکھ کر پوچھیں۔';

  @override
  String get voiceNeedsInternet =>
      'اس فون پر بول کر لکھنے کے لیے انٹرنیٹ چاہیے۔ براہ کرم سوال لکھ کر پوچھیں۔';

  @override
  String get youCanAsk => 'یہ پوچھ سکتے ہیں';

  @override
  String get suggestMix => 'سپرے میں دوا کیسے ملاؤں؟';

  @override
  String get suggestVariety => 'کون سی قسم کنگی سے بچی رہتی ہے؟';

  @override
  String get suggestWater => 'پانی کب لگاؤں؟';

  @override
  String get suggestWeather => 'کیا اس ہفتے کا موسم کنگی کے لیے موزوں ہے؟';

  @override
  String get toolPhoto => 'تصویر دیکھی جا رہی ہے';

  @override
  String get toolKnowledge => 'زرعی ذرائع میں دیکھا جا رہا ہے';

  @override
  String get toolWeather => 'موسم دیکھا جا رہا ہے';

  @override
  String get toolWeb => 'انٹرنیٹ پر تلاش ہو رہی ہے';

  @override
  String get thinking => 'سوچ رہا ہے...';

  @override
  String get thinkingLines =>
      'سوچ رہا ہے...|بشیر سوچ رہا ہے...|بھینس کی طرح جگالی کر رہا ہے...|دماغ کی چکی چل رہی ہے...|بھوسے سے دانے الگ کر رہا ہے...|دانہ دانہ جوڑ رہا ہے...|سوچ کی دیگ پک رہی ہے...|دماغ میں ہل چلا رہا ہے...|سر کھجا رہا ہے...|مٹی سونگھ رہا ہے...|جواب پک رہا ہے، ذرا صبر...|کھیت کا ایک چکر لگا رہا ہے...|جواب کی فصل کاٹ رہا ہے...';

  @override
  String get runsOnPhone => 'فون پر چلتا ہے';

  @override
  String get photoAttached => 'تصویر لگا دی گئی';

  @override
  String get removePhoto => 'تصویر ہٹائیں';

  @override
  String get voiceReadUnavailable =>
      'اس فون میں اس زبان کی آواز نہیں۔ کسی سے پڑھوا لیں، یا فون کی سیٹنگ میں آواز ڈال لیں۔';

  @override
  String get stopListening => 'روکیں';

  @override
  String get myFieldTitle => 'میرا کھیت';

  @override
  String get whenSown => 'آپ نے بوائی کب کی؟';

  @override
  String get sowStart => 'شروع';

  @override
  String get sowMiddle => 'درمیان';

  @override
  String get sowEnd => 'آخر';

  @override
  String get exactDate => 'پوری تاریخ چنیں';

  @override
  String sownOnDate(String date) {
    return 'بوائی: $date';
  }

  @override
  String fieldDay(int days) {
    return 'بوائی کو $days دن';
  }

  @override
  String get cropNowAbout => 'آپ کی فصل اب، اندازاً';

  @override
  String get stageEstimateNote =>
      'یہ بوائی کی تاریخ سے اندازہ ہے۔ فصل مختلف لگے تو نتیجے پر بدل دیں۔';

  @override
  String get skipForNow => 'ابھی نہیں';

  @override
  String get addSowingDate => 'بوائی کی تاریخ بتائیں';

  @override
  String get addSowingDateWhy => 'تاکہ ایپ کو فصل کا مرحلہ معلوم ہو';

  @override
  String get newSeasonSowing => 'نئی فصل؟ بوائی کی تاریخ بتائیں';

  @override
  String stageFromSowing(int days) {
    return 'فصل کا مرحلہ · بوائی کو $days دن';
  }

  @override
  String get editField => 'بدلیں';

  @override
  String get fieldSaved => 'کھیت محفوظ ہو گیا';

  @override
  String get whyAndSafety => 'وجہ اور احتیاط';

  @override
  String get notReviewedShort => 'ابھی کسی زرعی ماہر نے چیک نہیں کیا';

  @override
  String get questionQueued => 'مشیر تیار ہوتے ہی آپ کا سوال پوچھا جائے گا۔';

  @override
  String get askAboutScanShown => 'اس سکین کے بارے میں مجھے کیا کرنا چاہیے؟';

  @override
  String get toolSprayAdvice => 'سپرے کا مشورہ نکالا جا رہا ہے';

  @override
  String get toolFarmRecord => 'آپ کی ڈائری اور سکین دیکھے جا رہے ہیں';

  @override
  String get stepSprayAdvice => 'سپرے کا مشورہ';

  @override
  String get stepFarmRecord => 'آپ کی ڈائری';

  @override
  String get stepPhoto => 'تصویر';

  @override
  String get stepGuide => 'زرعی رہنما';

  @override
  String get stepWeather => 'موسم';

  @override
  String get stepWeb => 'انٹرنیٹ';

  @override
  String get advisorStopped => 'روک دیا گیا۔';

  @override
  String get advisorTimedOut => 'بہت دیر لگ گئی۔ چھوٹا سوال پوچھ کر دیکھیں۔';

  @override
  String get advisorCouldNotAnswer =>
      'مشیر اس کا جواب نہیں دے سکا۔ دوسرے طریقے سے پوچھ کر دیکھیں۔';

  @override
  String get advisorNotLoaded =>
      'ایپ ابھی لوڈ ہو رہی ہے۔ تھوڑی دیر میں پھر پوچھیں۔';

  @override
  String get doseNotFromApp =>
      'یہ مقدار ایپ کے سپرے مشورے سے نہیں۔ پیکٹ پر یا زراعت افسر سے پکی کر لیں۔';

  @override
  String get newConversation => 'نئی بات چیت';

  @override
  String get fromGuide => 'زرعی رہنما سے';

  @override
  String get readAnswer => 'جواب سنیں';

  @override
  String get pastConversations => 'پچھلی بات چیت';

  @override
  String get noPastConversations =>
      'ابھی کوئی بات چیت محفوظ نہیں۔ آپ کی بات چیت اسی فون پر محفوظ رہتی ہے۔';

  @override
  String get deleteConversationTitle => 'یہ بات چیت مٹا دیں؟';

  @override
  String get deleteConversationBody =>
      'یہ بات چیت اس فون سے ہٹا دی جائے گی۔ اسے واپس نہیں لایا جا سکتا۔';
}
