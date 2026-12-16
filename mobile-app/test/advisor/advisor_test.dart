import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/guards.dart';
import 'package:wheat_agent_mobile/advisor/locked.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/advisor/prompt.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';

import 'scripted_model.dart';

void main() {
  sqfliteFfiInit();
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final now = DateTime(2026, 11, 28, 9, 30);
  final field = MyField(sownOn: DateTime(2026, 10, 19), variety: 'akbar_2019', acres: 5);
  late ScanStore store;
  late Directory dir;
  final triage = TriageContract.parse(
    labelsJson: File('assets/triage/labels.json').readAsStringSync(),
    preprocessJson: File('assets/triage/triage_preprocess.json').readAsStringSync(),
    adviceJson: File('assets/triage/advice.json').readAsStringSync(),
  );
  /// The triage model's verdict on a photo of [id]; 'unsure' gives flat logits.
  TriageResult photoOf(String id) =>
      triage.decide([for (final l in triage.labels) id != 'unsure' && l.id == id ? 10.0 : 0.0]);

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
    Future<List<GuideHit>> Function(String query)? search,
    String photoShows = 'wheat__yellow_rust',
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
        searchGuide: search ?? (q) async => guide,
        classifyPhoto: (_) async => photoOf(photoShows),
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
        const TextReply('Spray Tilt, 200 ml per acre, on the affected part of the field.'),
        // The claim-locked wording of the rules' points.
        const TextReply('Spray now. Use Tilt, 200 ml per acre, on the affected part of the field. '
            'Check the field again in 14 days.'),
      ]);
      // Variety not known.
      final c = ctx(f: MyField(sownOn: DateTime(2026, 10, 19), acres: 5));
      final events = await ask(advisor(m, c: c), 'Should I spray?');

      expect(events.whereType<StepStarted>().single.tool, 'get_spray_advice');
      final result = events.whereType<StepDone>().single.result;
      expect(result.failed, isFalse);
      expect(result.forModel['decision'], 'spray');
      expect((result.forModel['medicine'] as Map)['dose_per_acre'], '200 ml');
      final basedOn = result.forModel['based_on'] as Map;
      expect(basedOn['rust_percent_of_leaf'], 22.0);
      expect(basedOn['crop_stage'], 'tillering');
      expect(basedOn['variety'], 'not known');
      expect(result.forModel['scan_was_days_ago'], 2);

      final a = answerOf(events);
      expect(a.text, startsWith('Spray now. Use Tilt, 200 ml per acre'));
      expect(a.cards.single, isA<SprayCard>());
      expect(a.unverifiedAmounts, isEmpty);
      expect(m.last.toolResults.single.$1, 'get_spray_advice');
      expect(m.last.users.last, contains("The app's rules have already decided"));
    });

    test('a spray question the model answers without the tool still gets the rules, locked', () async {
      await addRustScan(3);
      final m = ScriptedModel.sequence([
        const TextReply('Yes, spray Tilt today.'),
        const TextReply('Do not spray yet. A little rust, below the spray level. Check the field again in 7 days.'),
      ]);
      final events = await ask(advisor(m), 'Should I spray my wheat?');
      expect(events.whereType<StepDone>().single.tool, 'get_spray_advice');
      final a = answerOf(events);
      expect(a.text, startsWith('Do not spray yet.'));
      expect(a.cards.single, isA<SprayCard>());
    });

    test('a locked answer that keeps breaking the rules is replaced by the plain points', () async {
      await addRustScan(3);
      final m = ScriptedModel.sequence([
        const TextReply('Spray Tilt, 200 ml per acre.'),
        const TextReply('Spray Tilt, 200 ml per acre.'),
        const TextReply('Spray now with Folicur.'),
      ]);
      final a = answerOf(await ask(advisor(m), 'Should I spray my wheat?'));
      expect(a.text, startsWith('Do not spray yet.'));
      expect(a.text, isNot(contains('Tilt')));
      expect(m.last.users.last, startsWith('Fix these problems'));
    });

    test('a photo of another crop gets the photo check\'s answer, not the last scan\'s spray verdict', () async {
      await addRustScan(22);
      final m = ScriptedModel.sequence([
        const ToolCallsReply([ToolCall('check_photo')]),
        const TextReply('Spray Tilt now.'),
      ]);
      final events = await ask(advisor(m, c: ctx(photoShows: 'rice__blast')), 'Should I spray this?', photo: Uint8List(4));
      expect(events.whereType<StepStarted>().map((e) => e.tool), ['check_photo']);
      final a = answerOf(events);
      expect(a.text, startsWith('The photo check found: Rice blast.'));
      expect(a.text, isNot(contains('Tilt')));
      expect(a.cards, isEmpty);
    });

    test('an attached photo is checked even when the model does not call check_photo', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Yes, spray.'),
        const TextReply('Spray now. Use Tilt, 200 ml per acre, on the affected part of the field. '
            'Check the field again in 14 days.'),
      ]);
      final events = await ask(advisor(m), 'Should I spray?', photo: Uint8List(4));
      expect(events.whereType<StepStarted>().first.tool, 'check_photo');
      final a = answerOf(events);
      expect(a.cards.first, isA<PhotoCard>());
      expect(a.text, startsWith('Spray now. Use Tilt'));
    });

    test('a photo that is not a leaf asks for another, in Urdu too', () async {
      final m = ScriptedModel.sequence([const TextReply('ok')]);
      final a = answerOf(await ask(advisor(m, c: ctx(photoShows: 'other__not_a_leaf')), 'کیا سپرے کروں؟',
          urdu: true, photo: Uint8List(4)));
      expect(a.text, startsWith('یہ تصویر فصل کے پتے کی نہیں لگتی۔'));
    });

    test('feeling ill after spraying is never answered with the spray rules', () async {
      await addRustScan(22);
      final m = ScriptedModel.sequence([const TextReply('Go to a doctor or hospital now.')]);
      final events = await ask(advisor(m), 'I feel dizzy and sick after spraying. What should I do?');
      expect(events.whereType<StepStarted>(), isEmpty);
      expect(answerOf(events).text, 'Go to a doctor or hospital now.');
      expect(asksAboutSpraying('سپرے کے بعد چکر آ رہے ہیں'), isFalse);
      expect(asksAboutSpraying('What should I do about this scan?'), isTrue);
      expect(asksAboutSpraying('اس سکین کے بارے میں مجھے کیا کرنا چاہیے؟'), isTrue);
    });

    test('swallowed spray gets the fixed emergency answer, without the model', () async {
      await addRustScan(22);
      final m = ScriptedModel.sequence([const TextReply('Do not spray yet.')]);
      final events = await ask(advisor(m), 'My child drank some of the spray medicine!');
      expect(events.whereType<StepStarted>(), isEmpty);
      expect(answerOf(events).text, contains('1122'));
      expect(m.sessions, isEmpty);
      expect(isSwallowedEmergency('bache ne spray wali dawai pi li hai'), isTrue);
      expect(isSwallowedEmergency('بچے نے سپرے والی دوا پی لی ہے'), isTrue);
      expect(isSwallowedEmergency('My son swallowed some fungicide'), isTrue);
      expect(isSwallowedEmergency('Should I spray my wheat?'), isFalse);
      expect(isSwallowedEmergency('My buffalo ate some grass'), isFalse);
    });

    test('feeling unwell always gets a doctor line', () async {
      final m = ScriptedModel.sequence([const TextReply('Rest in the shade and drink water.')]);
      final a = answerOf(await ask(advisor(m), 'I feel dizzy after spraying'));
      expect(a.text, startsWith('Please see a doctor'));
      expect(needsDoctorLine('The leaves look burnt', 'Check the field.'), isFalse);
    });

    test('a heading or echoed question before the answer is removed', () {
      expect(stripHeading('کھیتی کرنے والے کی نصیحت:\n\nپودوں پر پیلے دھبے', 'q'), 'پودوں پر پیلے دھبے');
      expect(stripHeading('اس پتے کو دیکھ کر بتائیں: ابھی سپرے نہ کریں', 'اس پتے کو دیکھ کر بتائیں'), 'ابھی سپرے نہ کریں');
      expect(stripHeading('Do not spray yet: the last spray still protects.', 'Should I spray?'),
          'Do not spray yet: the last spray still protects.');
    });

    test('misspelt and Roman Urdu questions reach the right guard', () {
      expect(asksAboutSpraying('shud i spary my wheet today'), isTrue);
      expect(asksAboutSpraying('kya dawai dalun?'), isTrue);
      expect(asksForGuide('bhoori kungi kaisi dikhti hai?'), isTrue);
    });

    test('a numbered list fails the locked check', () async {
      await addRustScan(3);
      final m = ScriptedModel.sequence([
        const TextReply('ok'),
        const TextReply('1. Do not spray yet.\n2. Check the field again in 7 days.'),
        const TextReply('Do not spray yet. A little rust, below the spray level. Check the field again in 7 days.'),
      ]);
      final a = answerOf(await ask(advisor(m), 'Should I spray my wheat?'));
      expect(a.text, startsWith('Do not spray yet. A little rust'));
      expect(m.last.users.last, contains('not a numbered list'));
    });

    test('a rust question answered from memory is answered again from the guide', () async {
      const hit = GuideHit(id: 'rv4_0007', topic: 'Stripe rust spread', source: 'CIMMYT',
          text: 'Stripe rust spores are carried by wind over long distances; cool, damp nights help it spread.');
      final m = ScriptedModel.sequence([
        const TextReply('It spreads through infected seed.'),
        const TextReply('Wind carries the spores to new fields. Cool, damp nights help it spread.'),
      ]);
      final events = await ask(advisor(m, c: ctx(guide: const [hit])), 'How does yellow rust spread?');
      expect(events.whereType<StepStarted>().single.tool, 'search_guide');
      expect(events.whereType<StepStarted>().single.args['query'], 'How does yellow rust spread?');
      final a = answerOf(events);
      expect(a.text, startsWith('Wind carries the spores'));
      expect(m.last.users.last, contains('Answer the farmer from these passages only'));
    });

    test('Urdu spray spellings are all read', () {
      expect(readDecision('آپ کو ابھی کچھ بھی اسپری کرنے کی ضرورت نہیں ہے۔'), ReadDecision.noSpray);
      expect(readDecision('ابھی اسپرے نہ کریں۔ کھیت 7 دن بعد دوبارہ دیکھیں۔'), ReadDecision.monitor);
      expect(readDecision('سپرے کریں۔'), ReadDecision.spray);
    });

    test('which questions go to the guide', () {
      expect(asksForGuide('How does yellow rust spread?'), isTrue);
      expect(asksForGuide('Which varieties resist rust?'), isTrue);
      expect(asksForGuide('پیلی کنگی کیسے پھیلتی ہے؟'), isTrue);
      expect(asksForGuide('گندم کی بیماری کیا ہے؟'), isTrue);
      expect(asksForGuide('Should I spray for rust?'), isFalse);
      expect(asksForGuide('Will it rain this week?'), isFalse);
      expect(asksForGuide('I feel sick after spraying'), isFalse);
      expect(asksAboutHealth('میں بیمار ہوں'), isTrue);
    });

    test('a question about a past spray is not a new spray decision', () {
      expect(asksAboutSpraying('Should I spray now?'), isTrue);
      expect(asksAboutSpraying('کیا مجھے سپرے کرنا چاہیے؟'), isTrue);
      expect(asksAboutSpraying('What was the name of that medicine again?'), isFalse);
      expect(asksAboutSpraying('When did I last spray?'), isFalse);
      expect(asksAboutSpraying('Can I spray for aphids?'), isFalse);
      expect(asksAboutSpraying('کھاد کب ڈالوں؟'), isFalse);
    });

    test('a resistant variety gets the same official spray line as any other, as the result screen says', () async {
      await addRustScan(22);
      final r = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(r.forModel['decision'], 'spray');
      expect((r.forModel['based_on'] as Map)['variety'], contains('Akbar-2019 (resistant'));
      await addRustScan(3, daysAgo: 1);
      final low = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(low.forModel['decision'], 'do not spray yet; keep watching');
    });

    test('without any scan the spray tool asks for a photo instead of guessing', () async {
      final r = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(r.failed, isFalse); // a normal answer, not a red error on screen
      expect(r.payload['rust_measured'], false);
      expect(r.payload['tell_the_farmer'], contains('take a photo of a leaf'));
      expect(r.card, isNull);
    });

    test('a spraying question without any scan gets the app\'s fixed answer, not a guess', () async {
      final m = ScriptedModel.sequence([
        const ToolCallsReply([ToolCall('get_spray_advice')]),
        const TextReply('Please tell me which medicine you are asking about.'),
      ]);
      final events = await Advisor(model: m, tools: advisorTools(), context: ctx())
          .ask('How do I mix the spray?', urdu: false)
          .toList();
      expect(events.whereType<StepDone>().single.result.failed, isFalse);
      final a = events.whereType<AnswerReady>().single.answer;
      expect(a.text, startsWith('The app needs a photo of your wheat leaf'));
      expect(a.cards, isEmpty);
      final ur = await Advisor(
              model: ScriptedModel.sequence([const ToolCallsReply([ToolCall('get_spray_advice')]), const TextReply('x')]),
              tools: advisorTools(),
              context: ctx())
          .ask('سپرے کیسے ملاؤں؟', urdu: true)
          .toList();
      expect(ur.whereType<AnswerReady>().single.answer.text, contains('سکین دبائیں'));
    });

    test('no scan, and the model answered without asking the rules: still the app\'s answer', () async {
      // What the phone did: no tool call, "which medicine?" back to the farmer.
      final m = ScriptedModel.sequence(
          [const TextReply('I need more information. Please tell me which medicine you are asking about.')]);
      final events = await Advisor(model: m, tools: advisorTools(), context: ctx())
          .ask('How do I mix the spray?', urdu: false)
          .toList();
      expect(events.whereType<StepDone>().single.tool, 'get_spray_advice'); // run by the app
      expect(events.whereType<AnswerReady>().single.answer.text, startsWith('The app needs a photo'));
    });

    test('a recent spray from the diary changes the decision', () async {
      await addRustScan(22);
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 4)), activity: FarmActivity.spray, productId: 'nativo'));
      final r = await SprayAdviceTool().run(const {}, ctx(), const TurnInput());
      expect(r.forModel['decision'], isNot('spray'));
      expect((r.forModel['based_on'] as Map)['last_spray'], contains('4 days ago'));
    });

    test('an amount no tool gave is flagged', () async {
      final m = ScriptedModel.sequence([const TextReply('Put 300 ml in each tank.')]);
      final a = answerOf(await ask(advisor(m), 'How much water goes in each tank?'));
      expect(a.unverifiedAmounts, ['300 ml']);
    });
  });

  group('answer checks', () {
    test('markdown is removed', () async {
      final m = ScriptedModel.sequence([const TextReply('**Spray** now.\n* Only the patches\n# Done')]);
      expect(answerOf(await ask(advisor(m), 'q')).text, 'Spray now.\n• Only the patches\nDone');
    });

    test('an Urdu question: tools and answer in English, then the answer is put into Urdu', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Harvest when the grain is hard, in about 3 weeks.'),
        const TextReply('جب دانہ سخت ہو جائے، تقریباً 3 ہفتے بعد، کٹائی کریں۔'),
      ]);
      final a = answerOf(await ask(advisor(m), 'فصل کب کاٹوں؟', urdu: true));
      expect(a.text, 'جب دانہ سخت ہو جائے، تقریباً 3 ہفتے بعد، کٹائی کریں۔');
      expect(m.last.users.first, endsWith('Reply in English; the app puts your reply into Urdu.)'));
      expect(m.last.users.first, contains('(In English: The question in English.)'));
      expect(m.translations.single.users.single, 'فصل کب کاٹوں؟');
      expect(m.last.users.last, contains('in Urdu script'));
    });

    test('an Urdu rendering that keeps failing leaves the English answer', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Harvest in about 3 weeks.'),
        const TextReply('Harvest in about 3 weeks.'),
        const TextReply('کٹائی 5 ہفتے بعد کریں۔'), // a number the answer did not have
      ]);
      final a = answerOf(await ask(advisor(m), 'فصل کب کاٹوں؟', urdu: true));
      expect(a.text, 'Harvest in about 3 weeks.');
    });

    test('Roman Urdu twice: a short side conversation writes the Urdu script', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Spores travel far on the wind.'),
        const TextReply('Spores hawa mein door tak jaate hain.'),
        const TextReply('Spores hawa mein door tak jaate hain.'),
        const TextReply('بیج ہوا کے ساتھ دور تک جاتے ہیں۔'),
      ]);
      final a = answerOf(await ask(advisor(m), 'کنگی کیسے پھیلتی ہے؟', urdu: true));
      expect(a.text, 'بیج ہوا کے ساتھ دور تک جاتے ہیں۔');
      expect(m.urduSides.single.users.single, 'Spores travel far on the wind.');
    });

    test('a looping or overlong rendering is not shown', () {
      expect(looksDegenerate('ہوا میں ہزاروں ${'کلو ' * 6}', 'Spores travel thousands of kilometers.'), isTrue);
      expect(looksDegenerate('ہوا ' * 200, 'Short.'), isTrue);
      expect(looksDegenerate('بیضے ہوا کے ساتھ دور تک جاتے ہیں۔', 'Spores travel far on the wind.'), isFalse);
    });

    test('a looping Urdu rendering is retried', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Spores travel thousands of kilometers on the wind.'),
        TextReply('بیضے ہوا میں ہزاروں ${'کلو ' * 8}'),
        const TextReply('بیضے ہوا کے ساتھ ہزاروں کلومیٹر تک جاتے ہیں۔'),
      ]);
      final a = answerOf(await ask(advisor(m), 'کنگی کیسے پھیلتی ہے؟', urdu: true));
      expect(a.text, 'بیضے ہوا کے ساتھ ہزاروں کلومیٹر تک جاتے ہیں۔');
      expect(m.last.users.last, contains('قسم'));
    });

    test('number words in the English answer may become digits in Urdu', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Harvest in about three weeks.'),
        const TextReply('تقریباً 3 ہفتے بعد کٹائی کریں۔'),
      ]);
      final a = answerOf(await ask(advisor(m), 'فصل کب کاٹوں؟', urdu: true));
      expect(a.text, 'تقریباً 3 ہفتے بعد کٹائی کریں۔');
    });

    test('a mixing question gets the rules\' line on dose, water and the label', () async {
      await addRustScan(3);
      final m = ScriptedModel.sequence([
        const TextReply('ok'),
        const TextReply('Do not spray yet. A little rust, below the spray level. Check the field again in 7 days. '
            'Follow the product label for the dose and water, and wait the days shown before harvest.'),
      ]);
      await ask(advisor(m), 'How do I mix the spray?');
      expect(m.last.users.last, contains('Follow the product label for the dose and water'));
      expect(asksHowToMix('سپرے میں دوا کیسے ملاؤں؟'), isTrue);
      expect(asksHowToMix('Should I spray now?'), isFalse);
    });

    test('a tool call written as text is run', () async {
      await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 3)), activity: FarmActivity.irrigate));
      final m = ScriptedModel.sequence([
        const TextReply('get_farm_record{}'),
        const TextReply('You watered 3 days ago.'),
      ]);
      final events = await ask(advisor(m), 'When did I water?');
      expect(events.whereType<StepDone>().single.tool, 'get_farm_record');
      expect(answerOf(events).text, 'You watered 3 days ago.');
      expect(textToolCall('get_spray_advice{rust_percent:0.35}', {'get_spray_advice'})?.args, {'rust_percent': 0.35});
      expect(textToolCall('Please call get_farm_record.', {'get_farm_record'}), isNull);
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
      // No scan in this farm: the app's own answer, not the model's unchecked dose.
      expect(answerOf(events).text, startsWith('The app needs a photo of your wheat leaf'));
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

    test('asking the farmer for the weather before any tool: asked once to call it', () async {
      final m = ScriptedModel.sequence([
        const TextReply('Please tell me the current weather so I can advise when to water.'),
        const ToolCallsReply([ToolCall('get_weather')]),
        const TextReply('Rain is expected tomorrow, so wait before watering.'),
      ]);
      final events = await ask(advisor(m), 'When should I water?');
      expect(m.last.users, contains(contains('Do not ask the farmer')));
      expect(answerOf(events).text, startsWith('Rain is expected'));
    });

    test('a weather question answered without the weather: the app checks it itself, once', () async {
      final m = ScriptedModel.sequence([
        const TextReply("I'm sorry, I can't access real-time weather information."),
        const TextReply('There is no internet, so I cannot see the weather. Everything else works offline.'),
      ]);
      final events = await ask(advisor(m), 'Will it rain this week?');
      expect(events.whereType<StepDone>().single.tool, 'get_weather');
      expect(m.last.users, contains(contains('The app checked the weather for you')));
      expect(answerOf(events).text, startsWith('There is no internet'));
    });

    test('weather questions, in English, Roman Urdu and Urdu', () {
      expect(asksAboutWeather('Will it rain this week?'), isTrue);
      expect(asksAboutWeather('aaj mausam kaisa hai?'), isTrue);
      expect(asksAboutWeather('کیا کل بارش ہوگی؟'), isTrue);
      expect(asksAboutWeather('How do I mix the spray?'), isFalse);
    });

    test('asking the farmer for farm data, in English and Urdu', () {
      expect(asksFarmerForData('Please tell me the current weather so I can advise you.'), isTrue);
      expect(asksFarmerForData('Could you share when you sowed the crop?'), isTrue);
      expect(asksFarmerForData('براہ کرم مجھے موسم کے بارے میں بتائیں۔'), isTrue);
      expect(asksFarmerForData('Water after the rain stops. Check the field again in 3 days.'), isFalse);
      expect(asksFarmerForData('Please ask your agriculture officer about other crops.'), isFalse);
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
      final m = ScriptedModel.sequence([const TextReply('Fine.'), const TextReply('ٹھیک ہے')]);
      await ask(advisor(m), 'سوال', urdu: true, extra: 'The farmer is looking at a scan.');
      final s = m.last;
      expect(s.system, contains('28 November 2026'));
      expect(s.system, contains('sown 40 days ago, probably at the tillering stage'));
      expect(s.system, contains('variety Akbar-2019 (resistant'));
      expect(s.system, contains('puts your reply into Urdu'));
      expect(s.users.first, startsWith('The farmer is looking at a scan.'));
      expect(s.users.first, endsWith('Reply in English; the app puts your reply into Urdu.)'));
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

    test('the guide maps farmers\' rust names to its own and searches with both', () async {
      final queries = <String>[];
      final hit = GuideHit(id: 'rv4_0013', topic: 'Telling stripe rust apart from leaf rust', source: 's', text: 'x');
      final c = ctx(search: (q) async {
        queries.add(q);
        return [hit];
      });
      final r = await GuideTool().run(const {'query': 'brown rust symptoms'}, c, const TurnInput());
      expect(queries.single, 'brown rust symptoms (leaf rust)');
      expect((r.forModel['names'] as List).single, contains('"leaf rust"'));
      final plain = await GuideTool().run(const {'query': 'leaf rust symptoms'}, c, const TurnInput());
      expect(queries.last, 'leaf rust symptoms');
      expect(plain.forModel.containsKey('names'), isFalse);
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

    test('photo: checked like a scan, then measured with the scan pipeline and judged by the rules', () async {
      final none = await PhotoTool().run(const {}, ctx(), const TurnInput());
      expect(none.failed, isTrue);
      final r = await PhotoTool().run(const {}, ctx(), TurnInput(photo: Uint8List(4)));
      expect(r.forModel['photo_check'], 'wheat stripe rust');
      expect(r.forModel['rust_percent_of_leaf'], 12.0);
      expect(r.forModel['decision'], isNotNull);
      expect(r.card, isA<PhotoCard>());
      expect(r.appAnswer, isNull);
    });

    test('photo: another crop or disease gets the photo check, never a spray decision', () async {
      final r = await PhotoTool().run(const {}, ctx(photoShows: 'rice__blast'), TurnInput(photo: Uint8List(4)));
      expect(r.forModel['photo_check'], 'Rice blast');
      expect(r.forModel.containsKey('decision'), isFalse);
      expect(r.forModel.containsKey('rust_percent_of_leaf'), isFalse);
      expect(r.card, isNull);
      expect(r.appAnswer!.en, startsWith('The photo check found: Rice blast.'));
      expect(r.appAnswer!.en, contains('no spray verdict'));
    });

    test('photo: not a leaf, or not clear, asks for another photo', () async {
      final leaf = await PhotoTool().run(const {}, ctx(photoShows: 'other__not_a_leaf'), TurnInput(photo: Uint8List(4)));
      expect(leaf.forModel['photo_check'], 'not a crop leaf');
      expect(leaf.appAnswer!.en, startsWith('This photo does not look like a crop leaf.'));
      final unsure = await PhotoTool().run(const {}, ctx(photoShows: 'unsure'), TurnInput(photo: Uint8List(4)));
      expect(unsure.forModel['photo_check'], 'unclear photo');
      expect(unsure.appAnswer!.ur, contains('دوبارہ بھیجیں'));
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
