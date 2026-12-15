import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/agent/farm_context.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';

import '../l10n_helper.dart';
import 'scripted_model.dart';

void main() {
  sqfliteFfiInit();
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final now = DateTime(2026, 11, 28, 9, 30);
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

  test('asking about a scan passes the app\'s verdict and medicine', () {
    final advice = rules.advise(const RustContext(severity: 22));
    final s = describeScan(scan, advice);
    expect(s, contains('22% of the leaf'));
    expect(s, contains('spray advice (fixed rules, do not contradict it): spray.'));
    expect(s, contains('Nativo'));
  });

  Future<(ScanStore, Directory)> seededStore() async {
    final dir = await Directory.systemTemp.createTemp('advisor_tab');
    final store = await ScanStore.open(dir: dir, factory: databaseFactoryFfi);
    await store.save(scan, Uint8List.fromList([1]));
    return (store, dir);
  }

  Widget tab(Advisor? advisor, {GlobalKey<FarmerAdvisorTabState>? key, bool ready = true, AdvisorContext? context}) {
    final rag = WheatRagService();
    return localizedApp(Scaffold(
      body: FarmerAdvisorTab(
        key: key,
        gemma: GemmaService(),
        rag: rag,
        context: ValueNotifier(context),
        advisor: advisor,
        startReady: ready,
      ),
    ));
  }

  Advisor advisorOn(AdvisorModel m, ScanStore store) => Advisor(
        model: m,
        tools: advisorTools(),
        context: AdvisorContext(
          rules: rules,
          now: () => now,
          field: () async => MyField(sownOn: DateTime(2026, 10, 19), acres: 5),
          diary: store.logs,
          scans: store,
          searchGuide: (_) async => const [
            GuideHit(id: 'rv4_0048', topic: 'FRAC Group 3 — triazole fungicides', source: 'FRAC', text: 'Triazoles...'),
          ],
        ),
      );

  testWidgets('while answering: each tool shows as a step, then "thinking"; the big button stops', (tester) async {
    final gate = Completer<ModelReply>();
    var step = 0;
    final m = ScriptedModel((_) => step++ == 0
        ? const ToolCallsReply([ToolCall('get_farm_record'), ToolCall('search_guide', {'query': 'triazole'})])
        : gate.future);
    final advisor = Advisor(
      model: m,
      tools: advisorTools(),
      context: AdvisorContext(
        rules: rules,
        now: () => now,
        field: () async => null,
        searchGuide: (_) async => const [],
      ),
    );
    await tester.pumpWidget(tab(advisor));
    final state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    unawaited(state.ask('What did I do?'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Your diary'), findsOneWidget);
    expect(find.text('Farming guide'), findsOneWidget);
    expect(find.text('Thinking...'), findsOneWidget);
    expect(find.bySemanticsLabel('Stop'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Stop'));
    gate.complete(const TextReply('late'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Stopped.'), findsOneWidget);
    expect(find.text('late'), findsNothing);
  });

  testWidgets('the answer shows the real verdict card, the guide sources and a listen button', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    final m = ScriptedModel.sequence([
      const ToolCallsReply([ToolCall('get_spray_advice'), ToolCall('search_guide', {'query': 'triazole'})]),
      const TextReply('Spray Nativo, 65 g per acre, only where you see rust.'),
      // The claim-locked wording of the rules' points.
      const TextReply('Spray Nativo, 65 g per acre, only where you see rust. Check the field again in 14 days.'),
    ]);
    await tester.pumpWidget(tab(advisorOn(m, store)));
    final state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(() => state.ask('Should I spray?'));
    await tester.pump();
    expect(find.text('Spray Nativo, 65 g per acre, only where you see rust. Check the field again in 14 days.'), findsOneWidget);
    expect(find.text('Spray advice'), findsOneWidget); // the step, ticked
    expect(find.text('Spray'), findsOneWidget); // verdict chip from the real rules
    expect(find.text('From the farming guide'), findsOneWidget);
    expect(find.text('FRAC Group 3 — triazole fungicides'), findsOneWidget);
    expect(find.byTooltip('Listen'), findsWidgets);
    expect(find.textContaining('not from the app\'s spray advice'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('weather without the phone\'s location offers "Allow location"', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    final m = ScriptedModel.sequence([
      const ToolCallsReply([ToolCall('get_weather')]),
      const TextReply('Location is off, so I cannot see the weather. Turn it on and ask again.'),
    ]);
    await tester.pumpWidget(tab(advisorOn(m, store)));
    final state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(() => state.ask('Will it rain this week?'));
    await tester.pump();
    expect(find.text('Allow location'), findsOneWidget);
  });

  testWidgets('voice: the microphone says "tap", not "hold"', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    await tester.pumpWidget(tab(advisorOn(ScriptedModel.sequence(const []), store)));
    expect(find.text('Tap and speak'), findsOneWidget);
    expect(find.text('Hold and speak'), findsNothing);
  });

  testWidgets('a made-up amount is shown with a warning', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    final m = ScriptedModel.sequence([const TextReply('Mix 300 ml in each tank.')]);
    await tester.pumpWidget(tab(advisorOn(m, store)));
    final state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(() => state.ask('How much?'));
    await tester.pump();
    expect(find.textContaining('not from the app\'s spray advice'), findsOneWidget);
  });

  testWidgets('a failed answer offers to try again, and trying again asks once more', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    final m = ScriptedModel.sequence(
        [const TextReply(''), const TextReply(''), const TextReply('Check again in 4 days.')]);
    await tester.pumpWidget(tab(advisorOn(m, store)));
    final state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(() => state.ask('When do I check?'));
    await tester.pump();
    expect(find.textContaining('could not answer this'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('Check again in 4 days.'), findsOneWidget);
    expect(find.text('When do I check?'), findsOneWidget); // asked once on screen, not twice
  });

  testWidgets('new conversation clears the screen and the Advisor\'s memory', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    final advisor = advisorOn(ScriptedModel.sequence([const TextReply('Hello.')]), store);
    await tester.pumpWidget(tab(advisor));
    final state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(() => state.ask('Hi'));
    await tester.pump();
    await tester.tap(find.text('New conversation'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(find.text('Hello.'), findsNothing);
    expect(advisor.history, isEmpty);
  });

  testWidgets('conversations are saved, reopen after a restart, and the Advisor remembers them', (tester) async {
    final (store, dir) = (await tester.runAsync(seededStore))!;
    addTearDown(() => tester.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        }));
    final first = advisorOn(ScriptedModel.sequence([const TextReply('Check again in 4 days.')]), store);
    await tester.pumpWidget(tab(first, context: first.context));
    var state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(() => state.ask('When do I check?'));
    await tester.pump();
    final saved = (await tester.runAsync(store.chats.list))!;
    expect(saved.map((c) => c.title), ['When do I check?']);
    expect(find.text('Past conversations'), findsOneWidget);

    // The app restarts: a new screen and a new Advisor.
    final model2 = ScriptedModel.sequence([const TextReply('Yes, 4 days.')]);
    final second = advisorOn(model2, store);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(tab(second, context: second.context));
    state = tester.state<FarmerAdvisorTabState>(find.byType(FarmerAdvisorTab));
    await tester.runAsync(state.openLatest);
    await tester.pump();
    expect(find.text('When do I check?'), findsOneWidget);
    expect(find.text('Check again in 4 days.'), findsOneWidget);

    await tester.runAsync(() => state.ask('Are you sure?'));
    await tester.pump();
    expect(second.history.map((e) => e.question), ['When do I check?', 'Are you sure?']);
    expect(model2.last.log.take(2), [('user', 'When do I check?'), ('assistant', 'Check again in 4 days.')]);
    final again = (await tester.runAsync(store.chats.list))!;
    expect(again.single.id, saved.single.id); // the same conversation, continued

    // New conversation keeps the old one in the list; deleting removes it.
    await tester.ensureVisible(find.text('New conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New conversation'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    await tester.tap(find.text('Past conversations'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('When do I check?'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this conversation?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect((await tester.runAsync(store.chats.list))!, isEmpty);
  });

  testWidgets('a question asked before the advisor is ready waits, and is shown', (tester) async {
    final key = GlobalKey<FarmerAdvisorTabState>();
    await tester.pumpWidget(tab(null, key: key, ready: false));
    await key.currentState!.askAbout('What should I do about this scan?', 'hidden context');
    await tester.pumpAndSettle();
    expect(find.text('What should I do about this scan?'), findsOneWidget);
    expect(find.text('hidden context'), findsNothing);
    expect(find.textContaining('as soon as the advisor is ready'), findsOneWidget);
  });
}
