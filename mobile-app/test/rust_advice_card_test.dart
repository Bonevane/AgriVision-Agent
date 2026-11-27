import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_helper.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/screens/scan_result_screen.dart';

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  ScanRecord rec(double pct) => ScanRecord(
        id: '1',
        createdAt: DateTime(2026, 11, 27),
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

  // Opens the crop screen from the result, picks a stage picture and a variety, saves.
  Future<void> choose(WidgetTester tester, {String? stage, String? variety}) async {
    await tester.ensureVisible(find.text('Crop stage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crop stage'));
    await tester.pumpAndSettle();
    if (stage != null) {
      await tester.tap(find.text(stage));
      await tester.pumpAndSettle();
    }
    if (variety != null) {
      await tester.ensureVisible(find.text(variety));
      await tester.pumpAndSettle();
      await tester.tap(find.text(variety));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('decision follows the farmer\'s stage and is saved', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final saved = <(String, String)>[];
    await tester.pumpWidget(localizedApp(
      ScanResultScreen(record: rec(20), rules: rules, onContextChanged: (s, v) => saved.add((s, v))),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Time to spray'), findsOneWidget);
    expect(find.text('Nativo'), findsOneWidget);
    expect(find.text('65 g'), findsOneWidget); // per acre
    expect(find.text('Not yet checked by an agronomist', skipOffstage: false), findsOneWidget);

    await choose(tester, stage: 'Grain filling');
    expect(find.text('No spray needed'), findsOneWidget);
    expect(find.text('Nativo'), findsNothing);
    expect(saved.last, ('grain_fill', 'unknown'));

    // Akbar-2019 is resistant in the variety table: early spots on it are watched, not sprayed.
    await choose(tester, stage: 'Tillering', variety: 'Akbar-2019');
    expect(find.text('Keep watching'), findsOneWidget);
    expect(find.text('Akbar-2019'), findsOneWidget);
    expect(saved.last, ('tillering', 'akbar_2019'));
  });

  testWidgets('show to the dealer multiplies the dose by the acres', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(localizedApp(ScanResultScreen(record: rec(20), rules: rules)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show to the dealer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show to the dealer'));
    await tester.pumpAndSettle();
    expect(find.text('Nativo'), findsOneWidget);
    expect(find.text('65 g'), findsWidgets);
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(find.text('195 g'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no rust: no spray, on a phone-sized screen without overflow', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(localizedApp(ScanResultScreen(record: rec(0), rules: rules)));
    await tester.pumpAndSettle();
    expect(find.text('No stripe rust found'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('No spray needed'), 200);
    expect(find.text('No spray needed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
