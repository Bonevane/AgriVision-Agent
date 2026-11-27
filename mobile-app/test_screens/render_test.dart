// Renders every farmer screen, sheet and dialog to PNGs with the real fonts
// and icons, for design review without a phone. Not part of CI:
//   flutter test test_screens --update-goldens
// Output: test_screens/out/*.png (git-ignored).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/agent/wheat_agent_service.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/l10n/app_localizations.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_service.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/screens/diary_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer/crop_stage_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/dealer_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/my_field_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/onboarding.dart';
import 'package:wheat_agent_mobile/screens/farmer/photo_guide_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/processing_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer_home_screen.dart';
import 'package:wheat_agent_mobile/screens/log_activity_sheet.dart';
import 'package:wheat_agent_mobile/screens/scan_result_screen.dart';
import 'package:wheat_agent_mobile/screens/scan_tab.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';
import 'package:wheat_agent_mobile/ui/fasal_theme.dart';
import 'package:wheat_agent_mobile/vision/rust_classifier.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';
import 'package:wheat_agent_mobile/vision/simple_mask_segmenter.dart';

import 'icons.g.dart';

Future<void> _load(String family, String path) async {
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await loader.load();
}

Future<void> loadFonts() async {
  await _load('Gulzar', 'assets/fonts/Gulzar-Regular.ttf');
  await _load('GoogleSansFlex', 'assets/fonts/GoogleSansFlex.ttf');
  await _load('GoogleSansFlexUrdu', 'assets/fonts/GoogleSansFlexUrdu.ttf');
  final cfg = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, dynamic>;
  final root = (cfg['packages'] as List).firstWhere((p) => p['name'] == 'material_symbols_icons')['rootUri'] as String;
  await _load('packages/material_symbols_icons/MaterialSymbolsRounded',
      '${Uri.parse(root).toFilePath()}/lib/fonts/MaterialSymbolsRounded.ttf');
  await _load('MaterialIcons',
      '${Platform.environment['FLUTTER_ROOT'] ?? '/Users/bonevane/development/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
}

Widget app(Widget home, Locale locale) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: fasalTheme(locale),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

/// The farmer home's real bottom bar around a tab.
Widget frame(Widget body, int index) => Builder(
      builder: (context) => Scaffold(
        appBar: index == 2 ? AppBar(title: Text(AppLocalizations.of(context).navAdvisor)) : null,
        body: body,
        bottomNavigationBar: FarmerNavigationBar(index: index, onSelected: (_) {}),
      ),
    );

void main() {
  sqfliteFfiInit();
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final triage = TriageContract.parse(
    labelsJson: File('assets/triage/labels.json').readAsStringSync(),
    preprocessJson: File('assets/triage/triage_preprocess.json').readAsStringSync(),
  );
  final photo = File('test_screens/sample_small.jpg').absolute.path;
  final photoBytes = Uint8List.fromList(File(photo).readAsBytesSync());
  final now = DateTime.now();
  final field = MyField(sownOn: now.subtract(const Duration(days: 40)), variety: 'akbar_2019', acres: 5);

  ScanRecord rec(double pct, {DateTime? at, ScanKind kind = ScanKind.rust, bool advice = true, String stage = 'jointing'}) =>
      ScanRecord(
        id: '1',
        createdAt: at ?? now.subtract(const Duration(minutes: 2)),
        photoPath: photo,
        kind: kind,
        classId: kind == ScanKind.rust ? 'wheat__yellow_rust' : 'wheat__leaf_rust',
        crop: 'wheat',
        labelEn: kind == ScanKind.rust ? 'Wheat yellow (stripe) rust' : 'Wheat brown (leaf) rust',
        labelUr: kind == ScanKind.rust ? 'گندم کی پیلی کنگی' : 'گندم کی بھوری کنگی',
        confidence: 0.93,
        rustPercent: kind == ScanKind.rust ? pct : null,
        severityLevel: kind == ScanKind.rust ? (pct == 0 ? 'HEALTHY' : 'MODERATE') : null,
        cobbLabel: kind == ScanKind.rust ? (pct == 0 ? '0' : '20MS') : null,
        cropStage: stage,
        variety: 'akbar_2019',
        adviceEn: advice ? 'Brown rust is usually milder than yellow rust. Ask the agriculture officer before spraying.' : '',
        adviceUr: advice ? 'بھوری کنگی عام طور پر پیلی کنگی سے کم نقصان کرتی ہے۔ سپرے سے پہلے زرعی افسر سے پوچھیں۔' : '',
      );

  setUpAll(() async {
    await loadFonts();
    // The Advisor asks path_provider whether the model is downloaded.
    final docs = await Directory.systemTemp.createTemp('render_docs');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => docs.path,
    );
  });

  Future<ScanStore> emptyStore() async =>
      ScanStore.open(dir: await Directory.systemTemp.createTemp('render'), factory: databaseFactoryFfi);

  // A history: a spray-verdict rust scan 3 days ago, a clean one, and diary entries.
  Future<ScanService> seeded({bool history = true}) async {
    final store = await emptyStore();
    if (history) {
      final bytes = File(photo).readAsBytesSync();
      await store.save(rec(22, at: now.subtract(const Duration(days: 3))), bytes);
      await store.save(rec(0, at: now.subtract(const Duration(days: 12))), bytes);
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 5)), activity: FarmActivity.spray, productId: 'nativo'));
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 3)), activity: FarmActivity.irrigate));
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 10)), activity: FarmActivity.fertilise));
    }
    return ScanService(
      // Rust found at once; the measurement never finishes, so processing stays on step 2.
      classify: (_) async => triage.decide([for (final l in triage.labels) l.id == 'wheat__yellow_rust' ? 10.0 : 0.0]),
      measureRust: (_) => Completer<RustPipelineResult>().future,
      store: store,
      rules: rules,
    );
  }

  Widget advisor({required bool ready, List<(bool, String)> messages = const [], String? tool, Key? key}) {
    final rag = WheatRagService();
    return FarmerAdvisorTab(
      key: key,
      gemma: GemmaService(),
      rag: rag,
      agent: WheatAgentService(classifier: RustClassifier(), segmenter: SimpleMaskSegmenter(assetPath: 'unused'), rag: rag),
      startReady: ready,
      initialMessages: messages,
      initialTool: tool,
    );
  }

  // Example conversation (written for the screenshot, not model output).
  List<(bool, String)> chat(String code) => code == 'ur'
      ? const [
          (true, 'اس سکین کے بارے میں مجھے کیا کرنا چاہیے؟'),
          (false,
              'آپ کے پتے پر تقریباً 22٪ پیلی کنگی ہے۔ اکبر 2019 مزاحم قسم ہے، پھر بھی اتنی کنگی پر سپرے کریں۔ آپ نے 5 دن پہلے نیٹیو کیا تھا، اس لیے اس بار دوسرے گروپ کی دوا لیں، جیسے ٹلٹ۔ صرف متاثرہ حصے پر سپرے کریں۔'),
          (true, 'کیا اس ہفتے بارش ہو گی؟'),
        ]
      : const [
          (true, 'What should I do about this scan?'),
          (false,
              'About 22% of your leaf has yellow rust. Akbar-2019 is resistant, but at this level you should spray. You sprayed Nativo 5 days ago, so this time use a different group, such as Tilt. Spray only the affected part of the field.'),
          (true, 'Will it rain this week?'),
        ];

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget screen,
    Locale locale, {
    double height = 844,
    bool settle = true,
    double textScale = 1,
    Future<void> Function(WidgetTester t, AppLocalizations l)? then,
  }) async {
    tester.view.physicalSize = Size(390 * 2.0, height * 2.0);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(app(screen, locale));
    // File images started loading in the fake-async zone, where the read never
    // finishes: drop them, load them again for real, then rebuild from the cache.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    final images = find.byType(Image).evaluate().toList();
    imageCache.clear();
    imageCache.clearLiveImages();
    await tester.runAsync(() async {
      for (final e in images) {
        final provider = (e.widget as Image).image;
        final done = Completer<void>();
        final stream = provider.resolve(createLocalImageConfiguration(e));
        late final ImageStreamListener listener;
        listener = ImageStreamListener((_, _) {
          if (!done.isCompleted) done.complete();
          stream.removeListener(listener);
        }, onError: (_, _) {
          if (!done.isCompleted) done.complete();
        });
        stream.addListener(listener);
        await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
      }
    });
    if (images.isNotEmpty) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(screen, locale));
    }
    // Image.file decodes on real I/O: give it wall-clock time, then repaint.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    Future<void> rest() async {
      if (settle) {
        await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
      } else {
        await tester.pump(const Duration(milliseconds: 700));
      }
    }

    await rest();
    if (then != null) {
      await then(tester, lookupAppLocalizations(locale));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 400));
      await rest();
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  for (final (code, locale) in [('ur', const Locale('ur')), ('en', const Locale('en'))]) {
    // First launch.
    testWidgets('language $code', (t) => shoot(t, '01_language_$code', LanguageScreen(onPicked: (_) {}), locale));
    testWidgets('welcome $code',
        (t) => shoot(t, '02_welcome_$code', WelcomeScreen(onFinish: ({required askLocation}) async {}), locale));
    testWidgets('field onboarding $code', (t) => shoot(t, '03_field_onboarding_$code',
        MyFieldScreen(rules: rules, onboarding: true, onDone: (_) {}), locale));
    testWidgets('field set $code',
        (t) => shoot(t, '04_field_set_$code', MyFieldScreen(rules: rules, initial: field), locale, height: 1240));
    testWidgets('field date picker $code', (t) => shoot(t, '05_field_datepicker_$code',
        MyFieldScreen(rules: rules, initial: field), locale, then: (t, l) => t.tap(find.text(l.exactDate))));

    // Home.
    testWidgets('home $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, '06_home_$code',
          frame(ScanTab(service: ValueNotifier(service), loadError: ValueNotifier(null), field: MyFieldController(field), onAsk: () {}), 0),
          locale, height: 1240, settle: false);
    });
    testWidgets('home first day $code', (t) async {
      final service = await t.runAsync(() => seeded(history: false));
      await shoot(t, '07_home_empty_$code',
          frame(ScanTab(service: ValueNotifier(service), loadError: ValueNotifier(null), field: MyFieldController(), onAsk: () {}), 0),
          locale, settle: false);
    });

    // Taking a photo.
    testWidgets('guide $code', (t) => shoot(t, '08_guide_$code', const PhotoGuideScreen(), locale));
    testWidgets('processing $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, '09_processing_$code', ProcessingScreen(photo: photoBytes, service: service!), locale, settle: false);
    });
    testWidgets('retake $code',
        (t) => shoot(t, '10_retake_$code', RetakeScreen(photo: photoBytes, notALeaf: false), locale));
    testWidgets('retake not a leaf $code',
        (t) => shoot(t, '11_retake_notleaf_$code', RetakeScreen(photo: photoBytes, notALeaf: true), locale));

    // Results.
    testWidgets('result spray $code', (t) async {
      final store = await t.runAsync(emptyStore);
      await shoot(t, '12_result_spray_$code',
          ScanResultScreen(record: rec(22), rules: rules, logs: store!.logs, field: field, onAsk: () {}, onRetake: () {}),
          locale, height: 2100);
    });
    testWidgets('result why $code', (t) => shoot(t, '12b_result_why_$code',
        ScanResultScreen(record: rec(22), rules: rules, field: field), locale, height: 1700, then: (t, l) async {
      await t.scrollUntilVisible(find.text(l.whyAndSafety), 300);
      await t.ensureVisible(find.text(l.whyAndSafety));
      await t.pumpAndSettle();
      await t.tap(find.text(l.whyAndSafety));
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView).first, const Offset(0, -1200));
    }));
    testWidgets('result healthy $code', (t) => shoot(t, '13_result_healthy_$code',
        ScanResultScreen(record: rec(0), rules: rules, field: field, onAsk: () {}, onRetake: () {}), locale, height: 1500));
    testWidgets('result other $code', (t) => shoot(t, '14_result_other_$code',
        ScanResultScreen(record: rec(0, kind: ScanKind.other), rules: rules, onAsk: () {}, onRetake: () {}), locale,
        height: 1100));
    testWidgets('result unknown $code', (t) => shoot(t, '15_result_ask_expert_$code',
        ScanResultScreen(record: rec(0, kind: ScanKind.other, advice: false), rules: rules, onAsk: () {}, onRetake: () {}),
        locale, height: 1100));
    testWidgets('other medicines $code', (t) => shoot(t, '16_sheet_medicines_$code',
        ScanResultScreen(record: rec(22), rules: rules, field: field), locale, then: (t, l) async {
      await t.ensureVisible(find.byTooltip(l.otherMedicines));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip(l.otherMedicines));
    }));
    testWidgets('delete dialog $code', (t) => shoot(t, '17_dialog_delete_$code',
        ScanResultScreen(record: rec(22), rules: rules, onDelete: () async {}), locale,
        then: (t, l) => t.tap(find.byTooltip(l.delete))));
    testWidgets('stage $code', (t) => shoot(t, '18_stage_$code',
        CropStageScreen(initialStage: 'jointing', initialVariety: 'akbar_2019', rules: rules), locale, height: 960));
    testWidgets('dealer $code',
        (t) => shoot(t, '19_dealer_$code', DealerScreen(product: rules.products.first, initialAcres: 5), locale));

    // Diary.
    testWidgets('diary $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, '20_diary_$code', frame(SafeArea(child: DiaryTab(service: ValueNotifier(service))), 1), locale,
          settle: false);
    });
    testWidgets('diary empty $code', (t) async {
      final service = await t.runAsync(() => seeded(history: false));
      await shoot(t, '21_diary_empty_$code', frame(SafeArea(child: DiaryTab(service: ValueNotifier(service))), 1), locale,
          settle: false);
    });
    testWidgets('log spray sheet $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, '22_sheet_logspray_$code', frame(SafeArea(child: DiaryTab(service: ValueNotifier(service))), 1),
          locale, settle: false, then: (t, l) async {
        await t.tap(find.ancestor(of: find.byIcon(activityIcon(FarmActivity.spray)), matching: find.byType(InkWell)).first);
        await t.pump(const Duration(milliseconds: 600));
      });
    });

    // Advisor.
    testWidgets('advisor $code', (t) => shoot(t, '23_advisor_$code', frame(advisor(ready: false), 2), locale));
    testWidgets('advisor download $code', (t) => shoot(t, '24_dialog_download_$code', frame(advisor(ready: false), 2),
        locale, then: (t, l) => t.tap(find.text(l.advisorStart))));
    testWidgets('advisor chat $code', (t) => shoot(t, '25_advisor_ready_$code', frame(advisor(ready: true), 2), locale));
    testWidgets('advisor conversation $code', (t) => shoot(t, '25a_advisor_chat_$code',
        frame(advisor(ready: true, messages: chat(code), tool: lookupAppLocalizations(locale).toolWeather), 2), locale,
        settle: false));
    testWidgets('advisor queued $code', (t) {
      final key = GlobalKey<FarmerAdvisorTabState>();
      return shoot(t, '25b_advisor_queued_$code', frame(advisor(ready: false, key: key), 2), locale,
          then: (t, l) => key.currentState!.askAbout(l.askAboutScanShown, ''));
    });

    // The phone's font size at 1.3x.
    testWidgets('home large $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, '26_large_home_$code',
          frame(ScanTab(service: ValueNotifier(service), loadError: ValueNotifier(null), field: MyFieldController(field), onAsk: () {}), 0),
          locale, height: 1700, settle: false, textScale: 1.3);
    });
    testWidgets('result large $code', (t) async {
      final store = await t.runAsync(emptyStore);
      await shoot(t, '27_large_result_$code',
          ScanResultScreen(record: rec(22), rules: rules, logs: store!.logs, field: field, onAsk: () {}), locale,
          height: 2600, textScale: 1.3);
    });
    testWidgets('field large $code', (t) => shoot(t, '28_large_field_$code',
        MyFieldScreen(rules: rules, initial: field), locale, height: 1500, textScale: 1.3));
  }

  testWidgets('icon sheet', (t) => shoot(
      t,
      '90_icons',
      Scaffold(
        body: SafeArea(
          child: GridView.count(
            crossAxisCount: 4,
            padding: const EdgeInsets.all(12),
            childAspectRatio: 0.95,
            children: [
              for (final (name, icon) in farmerIcons)
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, size: 32, color: Fasal.primary),
                  const SizedBox(height: 6),
                  Text(name.replaceAll('_', ' '),
                      textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 11, height: 1.2)),
                ]),
            ],
          ),
        ),
      ),
      const Locale('en'),
      height: 1880));
}
