// Every farmer screen at 1.3x the phone's font size on a 360 x 740 dp phone,
// in Urdu and English (UX audit 11.2). An overflow anywhere fails the test.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/agent/wheat_agent_service.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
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
import 'package:wheat_agent_mobile/screens/scan_result_screen.dart';
import 'package:wheat_agent_mobile/screens/scan_tab.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';
import 'package:wheat_agent_mobile/ui/fasal_theme.dart';
import 'package:wheat_agent_mobile/vision/rust_classifier.dart';
import 'package:wheat_agent_mobile/vision/simple_mask_segmenter.dart';

import 'l10n_helper.dart';

void main() {
  sqfliteFfiInit();
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final now = DateTime.now();
  final field = MyField(sownOn: now.subtract(const Duration(days: 40)), variety: 'akbar_2019', acres: 12);
  final photo = Uint8List.fromList(File('test_screens/sample_small.jpg').readAsBytesSync());

  ScanRecord rec(double pct, {ScanKind kind = ScanKind.rust, DateTime? at}) => ScanRecord(
    id: '1',
    createdAt: at ?? now,
    photoPath: '/nonexistent.jpg',
    kind: kind,
    classId: kind == ScanKind.rust ? 'wheat__yellow_rust' : 'wheat__leaf_rust',
    crop: 'wheat',
    labelEn: kind == ScanKind.rust ? 'Wheat yellow (stripe) rust' : 'Wheat brown (leaf) rust',
    labelUr: kind == ScanKind.rust ? 'گندم کی پیلی کنگی' : 'گندم کی بھوری کنگی',
    confidence: 0.95,
    rustPercent: kind == ScanKind.rust ? pct : null,
    severityLevel: kind == ScanKind.rust ? 'MODERATE' : null,
    cobbLabel: kind == ScanKind.rust ? '20MS' : null,
    cropStage: 'jointing',
    adviceEn: 'Ask an agriculture officer which fungicide to use.',
    adviceUr: 'زرعی افسر سے پوچھیں کہ کون سی دوا لگائیں۔',
  );

  Future<ScanService> seeded() async {
    final dir = await Directory.systemTemp.createTemp('large_text');
    final store = await ScanStore.open(dir: dir, factory: databaseFactoryFfi);
    await store.save(rec(22, at: now.subtract(const Duration(days: 3))), photo);
    await store.save(rec(0, at: now.subtract(const Duration(days: 12))), photo);
    await store.logs.add(
      FarmLog(at: now.subtract(const Duration(days: 5)), activity: FarmActivity.spray, productId: 'nativo'),
    );
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 3)), activity: FarmActivity.irrigate));
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 20)), activity: FarmActivity.fertilise));
    return ScanService(
      classify: (_) => Completer<TriageResult>().future,
      measureRust: (_) => Completer<Never>().future,
      store: store,
      rules: rules,
    );
  }

  Widget advisor({required bool ready}) {
    final rag = WheatRagService();
    return Scaffold(
      body: SafeArea(
        child: FarmerAdvisorTab(
          gemma: GemmaService(),
          rag: rag,
          agent: WheatAgentService(
            classifier: RustClassifier(),
            segmenter: SimpleMaskSegmenter(assetPath: 'unused'),
            rag: rag,
          ),
          startReady: ready,
        ),
      ),
    );
  }

  final screens = <(String, Future<Widget> Function(), bool)>[
    ('language', () async => LanguageScreen(onPicked: (_) {}), true),
    ('welcome', () async => WelcomeScreen(onFinish: ({required askLocation}) async {}), true),
    ('my field (onboarding)', () async => MyFieldScreen(rules: rules, onboarding: true, onDone: (_) {}), true),
    ('my field (set)', () async => MyFieldScreen(rules: rules, initial: field), true),
    ('photo guide', () async => const PhotoGuideScreen(), true),
    ('retake', () async => RetakeScreen(photo: photo, notALeaf: true), true),
    (
      'crop stage',
      () async => CropStageScreen(initialStage: 'jointing', initialVariety: 'akbar_2019', rules: rules),
      true,
    ),
    ('dealer', () async => DealerScreen(product: rules.products.first, initialAcres: 120), true),
    (
      'rust result',
      () async => ScanResultScreen(record: rec(22), rules: rules, field: field, onAsk: () {}, onRetake: () {}),
      true,
    ),
    (
      'other result',
      () async => ScanResultScreen(
        record: rec(0, kind: ScanKind.other),
        rules: rules,
        onAsk: () {},
        onRetake: () {},
      ),
      true,
    ),
    ('advisor intro', () async => advisor(ready: false), true),
    ('advisor chat', () async => advisor(ready: true), true),
  ];

  Future<void> fits(WidgetTester tester, Widget screen, Locale locale, {bool settle = true}) async {
    tester.view.physicalSize = const Size(720, 1480); // 360 x 740 dp
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(localizedApp(screen, locale: locale, theme: fasalTheme(locale)));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(tester.takeException(), isNull);
    // Scroll to the end so lazily built rows are laid out too.
    final scrollables = find.byType(Scrollable);
    for (final e in scrollables.evaluate().toList()) {
      final s = (e as StatefulElement).state as ScrollableState;
      if (s.position.axis == Axis.vertical && s.position.maxScrollExtent > 0) {
        s.position.jumpTo(s.position.maxScrollExtent);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    }
  }

  for (final locale in [const Locale('ur'), const Locale('en')]) {
    for (final (name, build, settle) in screens) {
      testWidgets('$name fits at 1.3x text (${locale.languageCode})', (tester) async {
        await fits(tester, await build(), locale, settle: settle);
      });
    }
    testWidgets('processing fits at 1.3x text (${locale.languageCode})', (tester) async {
      final service = await tester.runAsync(seeded);
      await fits(tester, ProcessingScreen(photo: photo, service: service!), locale, settle: false);
    });
    testWidgets('home fits at 1.3x text (${locale.languageCode})', (tester) async {
      final service = await tester.runAsync(seeded);
      await fits(
        tester,
        Scaffold(
          body: ScanTab(
            service: ValueNotifier(service),
            loadError: ValueNotifier(null),
            field: MyFieldController(field),
            onAsk: () {},
          ),
        ),
        locale,
        settle: false,
      );
    });
    testWidgets('home without a field fits at 1.3x text (${locale.languageCode})', (tester) async {
      await fits(
        tester,
        Scaffold(
          body: ScanTab(service: ValueNotifier(null), loadError: ValueNotifier(null), field: MyFieldController()),
        ),
        locale,
        settle: false,
      );
    });
    testWidgets('diary fits at 1.3x text (${locale.languageCode})', (tester) async {
      final service = await tester.runAsync(seeded);
      await fits(
        tester,
        Scaffold(
          body: SafeArea(child: DiaryTab(service: ValueNotifier(service))),
        ),
        locale,
        settle: false,
      );
    });
  }
}
