import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/chat_store.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';

void main() {
  sqfliteFfiInit();
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  late Directory tmp;
  late ScanStore store;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('chat_store');
    store = await ScanStore.open(dir: tmp, factory: databaseFactoryFfi);
  });
  tearDown(() async {
    await store.close();
    await tmp.delete(recursive: true);
  });

  List<File> files() => Directory('${tmp.path}/chats').existsSync()
      ? Directory('${tmp.path}/chats').listSync().whereType<File>().toList()
      : const [];

  test('a conversation comes back with its photo, cards, sources, steps and failures', () async {
    final advice = rules.advise(const RustContext(severity: 40));
    final photo = Uint8List.fromList([1, 2, 3]);
    final overlay = Uint8List.fromList([137, 80, 78, 71]);
    final day = DateTime(2026, 12, 12);
    final reply = ChatMessage.advisor(
      answer: AdvisorAnswer(
        text: 'Spray Nativo.',
        sources: const [GuideHit(id: 'g1', topic: 'Triazoles', source: 'FRAC', text: 'Triazoles...')],
        cards: [
          SprayCard(advice),
          WeatherCard(WeatherRisk.favourable, [DayForecast(day: day, minC: 9, maxC: 20, rainMm: 0, rainChance: 10)]),
          PhotoCard(overlayPng: overlay, rustPercent: 40, advice: advice),
        ],
        unverifiedAmounts: const ['300 ml'],
        steps: const ['get_spray_advice'],
      ),
    )..steps.add(ChatStep('get_weather', done: true, failed: true));
    final failed = ChatMessage.advisor(asked: ('And tomorrow?', null, 'hidden scan context'))
      ..failure = AdvisorFailure.timeout;
    final messages = [
      ChatMessage.farmer('Should I spray?', image: photo),
      reply,
      ChatMessage.farmer('And tomorrow?'),
      failed,
      ChatMessage.advisor(), // still answering: not saved
    ];

    final id = await store.chats.save(null, messages, now: DateTime(2026, 12, 12, 10));
    expect(files(), hasLength(2)); // the photo and the overlay
    // Saving again writes no new files.
    await store.chats.save(id, messages, now: DateTime(2026, 12, 12, 11));
    expect(files(), hasLength(2));

    final list = await store.chats.list();
    expect(list.single.title, 'Should I spray?');
    expect(list.single.updatedAt, DateTime(2026, 12, 12, 11));

    final back = await store.chats.load(id, rules);
    expect(back, hasLength(4));
    expect(back[0].image, photo);
    final a = back[1].answer!;
    expect(a.text, 'Spray Nativo.');
    expect(a.sources.single.topic, 'Triazoles');
    expect(a.unverifiedAmounts, ['300 ml']);
    expect(back[1].steps.single.failed, isTrue);
    final spray = a.cards[0] as SprayCard;
    expect(spray.advice.decision, advice.decision);
    expect(spray.advice.products.map((p) => p.id), advice.products.map((p) => p.id));
    final weather = a.cards[1] as WeatherCard;
    expect((weather.risk, weather.days.single.day, weather.days.single.maxC), (WeatherRisk.favourable, day, 20));
    final photoCard = a.cards[2] as PhotoCard;
    expect(photoCard.overlayPng, overlay);
    expect(photoCard.rustPercent, 40);
    expect(back[3].failure, AdvisorFailure.timeout);
    expect(back[3].asked, ('And tomorrow?', null, 'hidden scan context'));

    expect(ChatStore.exchanges(back).map((e) => (e.question, e.answer)), [('Should I spray?', 'Spray Nativo.')]);
  });

  test('deleting a conversation removes its rows and files, and leaves others', () async {
    final a = await store.chats.save(null, [ChatMessage.farmer('One', image: Uint8List.fromList([1]))],
        now: DateTime(2026, 12, 1));
    final b = await store.chats.save(null, [ChatMessage.farmer('Two', image: Uint8List.fromList([2]))],
        now: DateTime(2026, 12, 2));
    expect((await store.chats.list()).map((c) => c.id), [b, a]);
    await store.chats.delete(a);
    expect((await store.chats.list()).map((c) => c.id), [b]);
    expect(await store.chats.load(a, rules), isEmpty);
    expect(files().map((f) => f.uri.pathSegments.last), everyElement(startsWith('${b}_')));
    expect(files(), hasLength(1));
  });

  test('retrying drops the old reply\'s files', () async {
    final card = PhotoCard(overlayPng: Uint8List.fromList([9]), rustPercent: 5);
    final q = ChatMessage.farmer('Look');
    final msgs = [q, ChatMessage.advisor(answer: AdvisorAnswer(text: 'Ok', cards: [card]))];
    final id = await store.chats.save(null, msgs);
    expect(files(), hasLength(1));
    await store.chats.save(id, [q]);
    expect(files(), isEmpty);
  });
}
