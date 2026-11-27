import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/agent/farm_context.dart';
import 'package:wheat_agent_mobile/agent/wheat_agent_service.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';
import 'package:wheat_agent_mobile/vision/rust_classifier.dart';
import 'package:wheat_agent_mobile/vision/simple_mask_segmenter.dart';

import 'l10n_helper.dart';

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final now = DateTime(2026, 11, 28, 10);
  final scan = ScanRecord(
    id: '1',
    createdAt: DateTime(2026, 11, 26, 9),
    photoPath: '',
    kind: ScanKind.rust,
    classId: 'wheat__yellow_rust',
    crop: 'wheat',
    labelEn: 'Wheat yellow (stripe) rust',
    labelUr: '',
    confidence: 0.9,
    rustPercent: 22,
    cobbLabel: '20MS',
  );

  test('the Advisor is told the field, the last spray and the last scan', () {
    final s = describeFarm(
      field: MyField(sownOn: DateTime(2026, 10, 19), variety: 'akbar_2019', acres: 5),
      lastSpray: FarmLog(at: DateTime(2026, 11, 23), activity: FarmActivity.spray, productId: 'nativo'),
      lastScan: scan,
      rules: rules,
      now: now,
    );
    expect(s, contains('sown 40 days ago'));
    expect(s, contains('tillering stage'));
    expect(s, contains('Variety Akbar-2019 (resistant'));
    expect(s, contains('Area 5 acres'));
    expect(s, contains('Last fungicide spray 5 days ago with Nativo'));
    expect(s, contains('Last leaf scan 2 days ago: stripe (yellow) rust on about 22% of the leaf (Cobb 20MS)'));
  });

  test('with nothing set up it says no spray was logged', () {
    expect(describeFarm(rules: rules, now: now), 'No fungicide spray logged this season.');
  });

  test('asking about a scan passes the app\'s verdict and product', () {
    final advice = rules.advise(const RustContext(severity: 22));
    final s = describeScan(scan, advice);
    expect(s, contains('22% of the leaf'));
    expect(s, contains('spray advice (fixed rules, do not contradict it): spray.'));
    expect(s, contains('Nativo'));
  });

  testWidgets('a question asked before the advisor is ready waits, and is shown', (tester) async {
    final key = GlobalKey<FarmerAdvisorTabState>();
    final rag = WheatRagService();
    await tester.pumpWidget(localizedApp(Scaffold(
      body: FarmerAdvisorTab(
        key: key,
        gemma: GemmaService(),
        rag: rag,
        agent: WheatAgentService(classifier: RustClassifier(), segmenter: SimpleMaskSegmenter(assetPath: 'x'), rag: rag),
      ),
    )));
    await key.currentState!.askAbout('What should I do about this scan?', 'hidden context');
    await tester.pumpAndSettle();
    expect(find.text('What should I do about this scan?'), findsOneWidget);
    expect(find.text('hidden context'), findsNothing);
    expect(find.textContaining('as soon as the advisor is ready'), findsOneWidget);
  });
}
