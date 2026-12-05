import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/guards.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/advisor/prompt.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';

import 'scripted_model.dart';

void main() {
  sqfliteFfiInit();
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final now = DateTime(2026, 11, 28, 9, 30);
  final field = MyField(sownOn: DateTime(2026, 10, 19), variety: 'akbar_2019', acres: 5);
  late ScanStore store;
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('advisor');
    store = await ScanStore.open(dir: dir, factory: databaseFactoryFfi);
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  Future<void> addRustScan(double pct, {int daysAgo = 2}) => store.save(
        ScanRecord(
          id: '',
          createdAt: now.subtract(Duration(days: daysAgo)),
          photoPath: '',
          kind: ScanKind.rust,
          classId: 'wheat__yellow_rust',
          crop: 'wheat',
          labelEn: 'Wheat yellow (stripe) rust',
          labelUr: '',
          confidence: 0.9,
          rustPercent: pct,
        ),
        Uint8List.fromList([1, 2, 3]),
      );

  AdvisorContext ctx({
    MyField? f,
    bool located = true,
    HourlyWeather? past,
    List<DayForecast>? days,
    List<GuideHit> guide = const [],
  }) =>
      AdvisorContext(
        rules: rules,
        now: () => now,
        field: () async => f ?? field,
        diary: store.logs,
        scans: store,
        location: () async => located ? (lat: 31.5, lon: 74.3) : null,
        pastWeather: (_, _) async => past,
        forecast: (_, _) async => days,
        searchGuide: (q) async => guide,
        measureRust: (_) async =>
            RustPipelineResult(
                totalPatches: 100, rustPatchCount: 12, groupCount: 1, overlayPng: Uint8List(0), rustPixels: 12, leafPixels: 100),
      );

  Advisor advisor(AdvisorModel m, {AdvisorContext? c, AdvisorConfig config = const AdvisorConfig()}) =>
      Advisor(model: m, tools: advisorTools(), context: c ?? ctx(), config: config);

  Future<List<AdvisorEvent>> ask(Advisor a, String q, {bool urdu = false, Uint8List? photo, String? extra}) =>
      a.ask(q, urdu: urdu, photo: photo, extra: extra).toList();

  AdvisorAnswer answerOf(List<AdvisorEvent> events) => (events.last as AnswerReady).answer;

  group('spray questions use the app\'s rules', () {
    test('the spray tool applies the rules to the last scan and this farm', () async {
      await addRustScan(22);
      final m = ScriptedModel.sequence([
        const ToolCallsReply([ToolCall('get_spray_advice')]),
        const TextReply('Spray Nativo, 65 g per acre, on the affected part of the field.'),
      ]);
      // Variety not known: the stricter "susceptible" threshold applies.
      final c = ctx(f: MyField(sownOn: DateTime(2026, 10, 19), acres: 5));
      final events = await ask(advisor(m, c: c), 'Should I spray?');

      expect(events.whereType<StepStarted>().single.tool, 'get_spray_advice');
      final result = events.whereType<StepDone>().single.result;
      expect(result.failed, isFalse);
      expect(result.forModel['decision'], 'spray');
      expect((result.forModel['medicine'] as Map)['dose_per_acre'], '65 g');
      final basedOn = result.forModel['based_on'] as Map;
      expect(basedOn['rust_percent_of_leaf'], 22.0);
      expect(basedOn['crop_stage'], 'tillering');
      expect(basedOn['variety'], 'not known');
      expect(result.forModel['scan_was_days_ago'], 2);

      final a = answerOf(events);
      expect(a.cards.single, isA<SprayCard>());
      expect(a.unverifiedAmounts, isEmpty);
      expect(m.last.toolResults.single.$1, 'get_spray_advice');
    });

    test('a resistant variety early in the season: keep watching, as the result screen says', () async {
      await addRustScan(22);
      final r = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(r.forModel['decision'], 'do not spray yet; keep watching');
      expect((r.forModel['based_on'] as Map)['variety'], contains('Akbar-2019 (resistant'));
    });

    test('without any scan the spray tool asks for a photo instead of guessing', () async {
      final r = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(r.failed, isTrue);
      expect(r.payload['error'], contains('take a photo of a leaf'));
    });

    test('a recent spray from the diary changes the decision', () async {
      await addRustScan(22);
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 4)), activity: FarmActivity.spray, productId: 'nativo'));
      final r = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(r.forModel['decision'], isNot('spray'));
      expect((r.forModel['based_on'] as Map)['last_spray'], contains('4 days ago'));
    });

    test('an amount no tool gave is flagged', () async {
      final m = ScriptedModel.sequence([const TextReply('Mix 300 ml of Tilt in a tank.')]);
      final a = answerOf(await ask(advisor(m), 'How much Tilt?'));
      expect(a.unverifiedAmounts, ['300 ml']);
    });
  });

  group('answer checks', () {
    test('markdown is removed', () async {
      final m = ScriptedModel.sequence([const TextReply('**Spray** now.\n* Only the patches\n# Done')]);
      expect(answerOf(await ask(advisor(m), 'q')).text, 'Spray now.\n• Only the patches\nDone');
    });

    test('an English answer to an Urdu question is asked again in Urdu', () async {
      final m = ScriptedModel.sequence([
        const TextReply('No spray is needed now.'),
        const TextReply('ابھی سپرے کی ضرورت نہیں۔'),
      ]);
      final a = answerOf(await ask(advisor(m), 'کیا سپرے کروں؟', urdu: true));
      expect(a.text, 'ابھی سپرے کی ضرورت نہیں۔');
      expect(m.last.users.last, contains('Urdu script only'));
    });

    test('an empty answer is asked for again', () async {
      final m = ScriptedModel.sequence([const TextReply(''), const TextReply('Check again in 4 days.')]);
      expect(answerOf(await ask(advisor(m), 'q')).text, 'Check again in 4 days.');
    });

    test('still empty: the question fails rather than showing a blank bubble', () async {
      final m = ScriptedModel.sequence([const TextReply(''), const TextReply('')]);
      final events = await ask(advisor(m), 'q');
      expect((events.last as AdvisorFailed).reason, AdvisorFailure.model);
    });

    test('guards: language and amounts', () {
      expect(isMostlyUrdu('Nativo کا سپرے کریں'), isTrue);
      expect(isMostlyUrdu('Spray Nativo now'), isFalse);
      expect(unverifiedAmounts('۶۵ گرام فی ایکڑ', ['{"dose":"65 g"}']), isEmpty);
      expect(unverifiedAmounts('200 ملی لیٹر', ['{"dose":"65 g"}']), ['200 ملی لیٹر']);
      expect(unverifiedAmounts('2 litres of water', []), ['2 litres']);
      expect(unverifiedAmounts('in 3 days', []), isEmpty);
    });
  });

  group('the loop', () {
    test('a tool the model invents gets an error, and the answer still comes', () async {
      final m = ScriptedModel.sequence([
        const ToolCallsReply([ToolCall('call_the_officer')]),
        const TextReply('Ask your agriculture officer.'),
      ]);
      final events = await ask(advisor(m), 'q');
      expect(events.whereType<StepDone>().single.result.payload['error'], contains('no tool called'));
      expect(answerOf(events).text, 'Ask your agriculture officer.');
    });

    test('"I need to check the weather" with no call: asked once to make the call', () async {
      final m = ScriptedModel.sequence([
        const TextReply('I need to check the weather first, then I can tell you.'),
        const ToolCallsReply([ToolCall('get_spray_advice')]),
        const TextReply('Spray Nativo, 65 g per acre, on the affected part of the field.'),
      ]);
      final events = await ask(advisor(m), 'Should I spray?');
      expect(m.last.users, contains(contains('call the tool now')));
      expect(events.whereType<StepDone>().single.tool, 'get_spray_advice');
      expect(answerOf(events).text, startsWith('Spray Nativo'));
    });

    test('announcing twice: the second reply is the answer, no loop', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Let me check your farm record.'),
        const TextReply('I will check the weather.'),
      ]);
      expect(answerOf(await ask(advisor(m), 'q')).text, 'I will check the weather.');
    });

    test('announcing a check, in English and Urdu', () {
      expect(announcesToolUse('I need to check the weather first.'), isTrue);
      expect(announcesToolUse("Let me look at your farm record."), isTrue);
      expect(announcesToolUse('میں موسم چیک کرتا ہوں۔'), isTrue);
      expect(announcesToolUse('No spray is needed now. Check the field again in 7 days.'), isFalse);
      expect(announcesToolUse('Spray Nativo, then check the field after 2 weeks.'), isFalse);
      expect(announcesToolUse('کھیت 7 دن بعد دوبارہ دیکھیں۔'), isFalse);
    });

    test('a model that only calls tools is cut off', () async {
      final m = ScriptedModel((_) => const ToolCallsReply([ToolCall('get_farm_record')]));
      final events = await ask(advisor(m), 'q');
      expect((events.last as AdvisorFailed).reason, AdvisorFailure.tooManySteps);
      // The repeat call is refused rather than run again.
      expect(events.whereType<StepDone>().skip(1).first.result.payload['error'], contains('Already done'));
      expect(m.last.users, contains('Answer the farmer now, using the results above.'));
    });

    test('a second question while answering is refused', () async {
      final gate = Completer<ModelReply>();
      final a = advisor(ScriptedModel((_) => gate.future));
      final first = ask(a, 'one');
      await Future<void>.delayed(Duration.zero);
      expect((await ask(a, 'two')).single, isA<AdvisorFailed>());
      gate.complete(const TextReply('done'));
      expect(answerOf(await first).text, 'done');
    });

    test('stop ends the question and the next one starts a clean session', () async {
      final gate = Completer<ModelReply>();
      final m = ScriptedModel((s) => s.users.length == 1 && m0(s) ? gate.future : const TextReply('ok'));
      final a = advisor(m);
      final first = ask(a, 'one');
      await Future<void>.delayed(Duration.zero);
      await a.stop();
      gate.complete(const TextReply('late'));
      expect((await first).last, isA<AdvisorFailed>().having((e) => e.reason, 'reason', AdvisorFailure.stopped));
      expect(m.sessions.single.stops, 1);
      await ask(a, 'two');
      expect(m.sessions, hasLength(2));
    });

    test('a step that never returns times out', () async {
      final a = advisor(ScriptedModel((_) => Completer<ModelReply>().future),
          config: const AdvisorConfig(stepTimeout: Duration(milliseconds: 50)));
      expect(((await ask(a, 'q')).last as AdvisorFailed).reason, AdvisorFailure.timeout);
    });

    test('the farm, the date and the language are in the system prompt, the question carries the context', () async {
      final m = ScriptedModel.sequence([const TextReply('ٹھیک ہے')]);
      await ask(advisor(m), 'سوال', urdu: true, extra: 'The farmer is looking at a scan.');
      final s = m.last;
      expect(s.system, contains('28 November 2026'));
      expect(s.system, contains('sown 40 days ago, probably at the tillering stage'));
      expect(s.system, contains('variety Akbar-2019 (resistant'));
      expect(s.system, contains('Urdu script'));
      expect(s.users.single, startsWith('The farmer is looking at a scan.'));
      expect(s.users.single, endsWith('(Answer in Urdu script.)'));
    });

    test('switching language opens a new conversation that keeps the earlier exchange', () async {
      final m = ScriptedModel.sequence([const TextReply('First answer.'), const TextReply('دوسرا جواب')]);
      final a = advisor(m);
      await ask(a, 'first?');
      await ask(a, 'دوسرا؟', urdu: true);
      expect(m.sessions, hasLength(2));
      expect(m.sessions.last.log.take(2), [('user', 'first?'), ('assistant', 'First answer.')]);
    });

    test('a long conversation is compacted: newest exchanges replayed, oldest dropped', () async {
      var n = 0;
      final m = ScriptedModel((_) => TextReply('Answer number ${n++} ${'x' * 800}'));
      final a = advisor(m, config: const AdvisorConfig(contextTokens: 2400, reserveTokens: 500, replayShare: 0.25));
      for (var i = 0; i < 8; i++) {
        await ask(a, 'Question $i');
      }
      expect(m.sessions.length, greaterThan(1));
      final replayed = [for (final (k, t) in m.sessions.last.log) if (k == 'user') t];
      // Replayed as plain question/answer pairs; the latest question asked live.
      expect(replayed, contains('Question 5'));
      expect(replayed.last, startsWith('Question 7'));
      expect(replayed, isNot(contains('Question 0')));
      expect(m.sessions.last.log.where((e) => e.$1 == 'assistant'), isNotEmpty);
      expect(a.tokensUsed, lessThanOrEqualTo(2400));
    });

    test('a new conversation forgets everything', () async {
      final m = ScriptedModel.sequence([const TextReply('a'), const TextReply('b')]);
      final a = advisor(m);
      await ask(a, 'one');
      await a.reset();
      await ask(a, 'two');
      expect(m.sessions.last.log.first.$2, contains('two'));
      expect(a.history.single.question, 'two');
    });
  });

  group('tools', () {
    test('the guide refuses Urdu queries and caps passages', () async {
      final c = ctx(guide: [
        for (var i = 0; i < 5; i++) GuideHit(id: 'rv4_$i', topic: 't$i', source: 's', text: 'y' * 900),
      ]);
      final urduQuery = await GuideTool().run(const {'query': 'کنگی'}, c, const TurnInput());
      expect(urduQuery.payload['error'], contains('not in English'));
      final r = await GuideTool().run(const {'query': 'brown rust'}, c, const TurnInput());
      final passages = r.forModel['passages'] as List;
      expect(passages, hasLength(3));
      expect(((passages.first as Map)['text'] as String).length, lessThanOrEqualTo(601));
      expect(r.sources, hasLength(3));
    });

    test('weather: offline says so, online gives risk and named days', () async {
      expect((await WeatherTool().run(const {}, ctx(), const TurnInput())).payload['error'], contains('No internet'));
      expect((await WeatherTool().run(const {}, ctx(located: false), const TurnInput())).payload['error'],
          contains('location'));
      final r = await WeatherTool().run(
          const {},
          ctx(
            past: HourlyWeather(tempC: List.filled(10, 10.0), rh: List.filled(10, 97.0), rainMm: List.filled(10, 0.0)),
            days: [
              DayForecast(day: DateTime(2026, 11, 28), rainMm: 0, rainChance: 5, minC: 6, maxC: 21),
              DayForecast(day: DateTime(2026, 11, 29), rainMm: 4.2, rainChance: 70, minC: 8, maxC: 17),
              DayForecast(day: DateTime(2026, 11, 30), rainMm: 0),
            ],
          ),
          const TurnInput());
      expect(r.forModel['rust_weather_last_3_days'], startsWith('favours rust'));
      final next = r.forModel['next_days'] as List;
      expect([for (final d in next) (d as Map)['day']], ['today', 'tomorrow', 'Mon']);
      expect((next[1] as Map)['rain_chance_percent'], 70);
      expect(r.card, isA<WeatherCard>());
    });

    test('farm record: field, diary and scans in plain words', () async {
      await addRustScan(22, daysAgo: 3);
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 5)), activity: FarmActivity.spray, productId: 'nativo'));
      final r = await FarmRecordTool().run(const {}, ctx(), const TurnInput());
      expect(r.forModel['field'], {'sown_days_ago': 40, 'crop_stage_estimate': 'tillering', 'variety': 'Akbar-2019', 'acres': 5});
      expect(r.forModel['diary'], [
        {'what': 'spray', 'medicine': 'Nativo', 'days_ago': 5},
      ]);
      expect((r.forModel['scans'] as List).single, {'days_ago': 3, 'finding': 'stripe rust', 'rust_percent_of_leaf': 22.0});
    });

    test('photo: measured with the scan pipeline and judged by the rules', () async {
      final none = await PhotoTool().run(const {}, ctx(), const TurnInput());
      expect(none.failed, isTrue);
      final r = await PhotoTool().run(const {}, ctx(), TurnInput(photo: Uint8List(4)));
      expect(r.forModel['rust_percent_of_leaf'], 12.0);
      expect(r.forModel['decision'], isNotNull);
      expect(r.card, isA<PhotoCard>());
    });

    test('the farmer build has no web search', () {
      expect(advisorTools().map((t) => t.name), isNot(contains('web_search')));
      expect(advisorTools(web: true).map((t) => t.name), contains('web_search'));
    });

    test('farm summary when nothing is set up', () {
      expect(farmSummary(now: now), 'nothing set up yet.');
    });
  });
}

/// True while the first question's first step is being generated.
bool m0(ScriptedSession s) => !s.log.any((e) => e.$1 == 'model');
