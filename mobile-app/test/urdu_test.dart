import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/l10n/app_localizations.dart';
import 'package:wheat_agent_mobile/l10n/labels.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/screens/diary_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer/crop_stage_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/dealer_screen.dart';
import 'package:wheat_agent_mobile/screens/scan_result_screen.dart';

import 'l10n_helper.dart';

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  const urdu = Locale('ur');

  test('every English string has an Urdu one, with the same placeholders', () {
    Map<String, dynamic> arb(String f) => jsonDecode(File('lib/l10n/$f').readAsStringSync()) as Map<String, dynamic>;
    final en = arb('app_en.arb'), ur = arb('app_ur.arb');
    final keys = en.keys.where((k) => !k.startsWith('@'));
    for (final k in keys) {
      expect(ur[k], isA<String>(), reason: '$k missing in app_ur.arb');
      expect((ur[k] as String).trim(), isNotEmpty, reason: '$k empty in Urdu');
      final ph = RegExp(r'\{(\w+)\}');
      expect(ph.allMatches(ur[k]).map((m) => m[1]).toSet(), ph.allMatches(en[k]).map((m) => m[1]).toSet(),
          reason: '$k placeholders differ');
    }
    expect(ur.keys.where((k) => !k.startsWith('@')).toSet(), keys.toSet());
  });

  test('every spray rule, note and dose has Urdu text', () {
    for (final r in rules.rules) {
      expect(r.ur, isNotEmpty, reason: 'rule ${r.id}');
      expect(r.shortUr, isNotEmpty, reason: 'rule ${r.id} short');
      expect(r.shortEn, isNot(r.en), reason: 'rule ${r.id} has no short reason');
    }
    for (final n in rules.notes.values) {
      expect(n.ur, isNotEmpty, reason: 'note ${n.id}');
    }
    for (final p in rules.products) {
      expect(p.doseUr, isNotEmpty, reason: 'product ${p.id}');
      if (p.doseNote != null) expect(p.doseNoteUr, isNotEmpty, reason: 'product ${p.id} note');
    }
  });

  test('every class in labels.json has an Urdu name', () {
    final labels = jsonDecode(File('assets/triage/labels.json').readAsStringSync()) as List;
    for (final l in labels) {
      expect((l as Map)['ur'], isNotEmpty, reason: '${l['id']}');
    }
  });

  testWidgets('enum labels exist in both languages', (tester) async {
    for (final locale in [const Locale('en'), urdu]) {
      final l = await AppLocalizations.delegate.load(locale);
      for (final s in CropStage.values) {
        expect(l.stage(s), isNotEmpty);
      }
      for (final v in VarietyResistance.values) {
        expect(l.variety(v), isNotEmpty);
      }
      for (final a in FarmActivity.values) {
        expect(l.activity(a), isNotEmpty);
        expect(l.logButton(a), isNotEmpty);
      }
      for (final lvl in ['HEALTHY', 'TRACE', 'VERY LOW', 'LOW', 'MODERATE', 'HIGH', 'VERY HIGH', 'SEVERE']) {
        expect(l.severityLevel(lvl), isNot('-'));
      }
    }
  });

  ScanRecord rec(double pct) => ScanRecord(
        id: '1',
        createdAt: DateTime(2026, 11, 27, 14, 5),
        photoPath: '/nonexistent.jpg',
        kind: ScanKind.rust,
        classId: 'wheat__yellow_rust',
        crop: 'wheat',
        labelEn: 'Wheat yellow (stripe) rust',
        labelUr: 'گندم کی پیلی کنگی',
        confidence: 0.95,
        rustPercent: pct,
        severityLevel: 'MODERATE',
        cobbLabel: '20MS',
      );

  testWidgets('result screen in Urdu: right-to-left, Urdu advice, fits a small phone', (tester) async {
    tester.view.physicalSize = const Size(720, 1280); // 360 x 640 dp
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(localizedApp(ScanResultScreen(record: rec(20), rules: rules), locale: urdu));
    await tester.pumpAndSettle();

    expect(Directionality.of(tester.element(find.byType(ScanResultScreen))), TextDirection.rtl);
    expect(find.text('گندم کی پیلی کنگی'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('سپرے کریں'), 300);
    expect(find.textContaining('سپرے کی حد سے زیادہ'), findsOneWidget); // short reason
    expect(find.text('درمیانی', skipOffstage: false), findsOneWidget); // severity scale step
    expect(find.text('200 ملی لیٹر', skipOffstage: false), findsOneWidget); // per acre
    expect(find.text('معلوم نہیں', skipOffstage: false), findsWidgets); // stage / variety not set
    expect(find.textContaining('Spray', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Urdu dates use Urdu month names', (tester) async {
    await tester.pumpWidget(localizedApp(ScanResultScreen(record: rec(0), rules: rules), locale: urdu));
    await tester.pumpAndSettle();
    expect(find.textContaining('27 نومبر، 2026، 14:05', skipOffstage: false), findsOneWidget);
  });

  testWidgets('diary in Urdu', (tester) async {
    await tester.pumpWidget(localizedApp(Scaffold(body: DiaryTab(service: ValueNotifier(null))), locale: urdu));
    await tester.pumpAndSettle();
    expect(find.text('آج آپ نے کیا کیا؟'), findsOneWidget);
    expect(find.text('سپرے کیا'), findsOneWidget);
    expect(find.text('پانی لگایا'), findsOneWidget);
    expect(find.text('کھاد ڈالی'), findsOneWidget);
  });

  for (final (name, screen) in [
    ('crop stage', CropStageScreen(initialStage: 'jointing', initialVariety: 'akbar_2019', rules: rules)),
    ('dealer', DealerScreen(product: rules.products.first, initialAcres: 120)),
  ]) {
    testWidgets('$name screen in Urdu fits a 360 dp phone', (tester) async {
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(localizedApp(screen, locale: urdu));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
