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
}
