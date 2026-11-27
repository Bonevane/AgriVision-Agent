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

  Future<void> choose(WidgetTester tester, String current, String option) async {
    await tester.ensureVisible(find.text(current).first);
    await tester.tap(find.text(current).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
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

    expect(find.text('Spray recommended'), findsOneWidget);
    expect(find.textContaining('Nativo'), findsOneWidget);
    expect(find.textContaining('not yet been checked by an agronomist'), findsOneWidget);

    await choose(tester, "Don't know", 'Grain filling (milky or doughy)');
    expect(find.text('No spray needed'), findsOneWidget);
    expect(find.textContaining('Nativo'), findsNothing);
    expect(saved.last, ('grain_fill', 'unknown'));

    await choose(tester, 'Grain filling (milky or doughy)', 'Tillering (plants spreading)');
    await choose(tester, "Don't know", 'Yes, resistant');
    expect(find.text('Keep watching'), findsOneWidget);
    expect(saved.last, ('tillering', 'resistant'));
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
