// Renders farmer screens to PNGs with the real fonts and icons, for design
// review without a phone. Not part of CI:
//   flutter test test_screens --update-goldens
// Output: test_screens/out/*.png (git-ignored).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/l10n/app_localizations.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/screens/farmer/crop_stage_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/dealer_screen.dart';
import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/scan/scan_service.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/screens/farmer/onboarding.dart';
import 'package:wheat_agent_mobile/screens/farmer/photo_guide_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/processing_screen.dart';
import 'package:wheat_agent_mobile/screens/scan_result_screen.dart';
import 'package:wheat_agent_mobile/agent/wheat_agent_service.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';
import 'package:wheat_agent_mobile/screens/diary_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';
import 'package:wheat_agent_mobile/vision/rust_classifier.dart';
import 'package:wheat_agent_mobile/vision/simple_mask_segmenter.dart';
import 'package:wheat_agent_mobile/screens/scan_tab.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';
import 'package:wheat_agent_mobile/ui/fasal_theme.dart';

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
  await _load('MaterialIcons', '${Platform.environment['FLUTTER_ROOT'] ?? '/Users/bonevane/development/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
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

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final photo = File('test_screens/sample_small.jpg').absolute.path;
  ScanRecord rec(double pct, {DateTime? at}) => ScanRecord(
        id: '1',
        createdAt: at ?? DateTime(2026, 11, 27, 16, 5),
        photoPath: photo,
        kind: ScanKind.rust,
        classId: 'wheat__yellow_rust',
        crop: 'wheat',
        labelEn: 'Wheat yellow (stripe) rust',
        labelUr: 'گندم کی پیلی کنگی',
        confidence: 0.95,
        rustPercent: pct,
        severityLevel: 'MODERATE',
        cobbLabel: '20MS',
        cropStage: 'jointing',
      );

  setUpAll(loadFonts);

  Future<void> shoot(WidgetTester tester, String name, Widget screen, Locale locale,
      {double height = 844, bool settle = true}) async {
    tester.view.physicalSize = Size(390 * 2.0, height * 2.0);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(screen, locale));
    // Image.file decodes on real I/O: give it wall-clock time, then repaint.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1500)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    if (settle) {
      await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
    } else {
      await tester.pump(const Duration(milliseconds: 700));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  for (final (code, locale) in [('ur', const Locale('ur')), ('en', const Locale('en'))]) {
    testWidgets('result $code', (t) => shoot(t, 'result_$code', ScanResultScreen(record: rec(22), rules: rules), locale, height: 1900));
    testWidgets('stage $code', (t) => shoot(t, 'stage_$code',
        CropStageScreen(initialStage: 'jointing', initialVariety: 'unknown', rules: rules), locale));
    testWidgets('dealer $code', (t) => shoot(t, 'dealer_$code', DealerScreen(product: rules.products.first, initialAcres: 3), locale));
  }

  // Home with a history: a spray-verdict rust scan 3 days ago, a clean one, and a spray 5 days ago.
  Future<ScanService> seeded() async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('render_home');
    final store = await ScanStore.open(dir: dir, factory: databaseFactoryFfi);
    final bytes = File(photo).readAsBytesSync();
    final now = DateTime.now();
    await store.save(rec(22, at: now.subtract(const Duration(days: 3))), bytes);
    await store.save(rec(0, at: now.subtract(const Duration(days: 12))), bytes);
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 5)), activity: FarmActivity.spray, productId: 'nativo'));
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 3)), activity: FarmActivity.irrigate));
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 10)), activity: FarmActivity.fertilise));
    return ScanService(
      classify: (_) => Completer<TriageResult>().future,
      measureRust: (_) => Completer<Never>().future,
      store: store,
      rules: rules,
    );
  }

  for (final (code, locale) in [('ur', const Locale('ur')), ('en', const Locale('en'))]) {
    testWidgets('home $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, 'home_$code',
          Scaffold(body: ScanTab(service: ValueNotifier(service), loadError: ValueNotifier(null))), locale,
          height: 1100, settle: false);
    });
    testWidgets('language $code', (t) => shoot(t, 'language_$code', LanguageScreen(onPicked: (_) {}), locale));
    testWidgets('welcome $code', (t) => shoot(t, 'welcome_$code', WelcomeScreen(onFinish: ({required askLocation}) async {}), locale));
    testWidgets('diary $code', (t) async {
      final service = await t.runAsync(seeded);
      await shoot(t, 'diary_$code', Scaffold(body: SafeArea(child: DiaryTab(service: ValueNotifier(service)))), locale,
          settle: false);
    });
    for (final ready in [false, true]) {
      testWidgets('advisor${ready ? '_chat' : ''} $code', (t) {
        final rag = WheatRagService();
        final agent = WheatAgentService(classifier: RustClassifier(), segmenter: SimpleMaskSegmenter(assetPath: 'unused'), rag: rag);
        return shoot(t, 'advisor${ready ? '_chat' : ''}_$code',
            Scaffold(body: SafeArea(child: FarmerAdvisorTab(gemma: GemmaService(), rag: rag, agent: agent, startReady: ready))),
            locale);
      });
    }
    testWidgets('guide $code', (t) => shoot(t, 'guide_$code', const PhotoGuideScreen(), locale));
    testWidgets('retake $code', (t) => shoot(t, 'retake_$code',
        RetakeScreen(photo: Uint8List.fromList(File('test_screens/sample_small.jpg').readAsBytesSync()), notALeaf: false), locale));
  }
}
