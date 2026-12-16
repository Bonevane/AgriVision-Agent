import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/screens/rust_advice_card.dart';

void main() {
  sqfliteFfiInit();
  final now = DateTime(2026, 11, 27, 15);
  late Directory tmp;
  late ScanStore store;
  FarmLogStore logs() => store.logs;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('logs_test');
    store = await ScanStore.open(dir: tmp, factory: databaseFactoryFfi);
  });
  tearDown(() async {
    await store.close();
    await tmp.delete(recursive: true);
  });

  group('store', () {
    test('add, list newest first, delete', () async {
      final a = await logs().add(FarmLog(at: DateTime(2026, 11, 20), activity: FarmActivity.irrigate));
      final b = await logs().add(FarmLog(at: DateTime(2026, 11, 25), activity: FarmActivity.spray, productId: 'nativo'));
      expect((await logs().list()).map((l) => l.id), [b.id, a.id]);
      await logs().delete(b.id!);
      expect((await logs().list()).single.activity, FarmActivity.irrigate);
    });

    test('an entry can be edited: new day and medicine, same id', () async {
      final a = await logs().add(FarmLog(at: DateTime(2026, 11, 20), activity: FarmActivity.spray));
      await logs().update(FarmLog(id: a.id, at: DateTime(2026, 11, 24, 12), activity: FarmActivity.spray, productId: 'nativo'));
      final e = (await logs().list()).single;
      expect(e.id, a.id);
      expect(e.productId, 'nativo');
      expect((await logs().lastSpray(now: now))!.at, DateTime(2026, 11, 24, 12));
    });

    test('last spray ignores other activities and future-dated entries', () async {
      await logs().add(FarmLog(at: DateTime(2026, 11, 10), activity: FarmActivity.spray, productId: 'propiconazole'));
      await logs().add(FarmLog(at: DateTime(2026, 11, 26), activity: FarmActivity.irrigate));
      await logs().add(FarmLog(at: DateTime(2026, 12, 5), activity: FarmActivity.spray));
      final last = await logs().lastSpray(now: now);
      expect(last!.productId, 'propiconazole');
      expect(last.daysBefore(now), 17);
    });

    test('a spray later today still counts as today', () async {
      await logs().add(FarmLog(at: DateTime(2026, 11, 27, 18), activity: FarmActivity.spray));
      expect((await logs().lastSpray(now: now))!.daysBefore(now), 0);
    });

    test('days are calendar days: last night is yesterday', () {
      final l = FarmLog(at: DateTime(2026, 11, 26, 23, 30), activity: FarmActivity.spray);
      expect(l.daysBefore(DateTime(2026, 11, 27, 0, 30)), 1);
    });

    test('a version 2 database gains the diary and keeps its scans', () async {
      final dir = await Directory.systemTemp.createTemp('scan_v2');
      final v2 = await databaseFactoryFfi.openDatabase('${dir.path}/scans.db',
          options: OpenDatabaseOptions(version: 2, onCreate: (db, _) => db.execute(
              'CREATE TABLE scans (id TEXT PRIMARY KEY, created_at INTEGER NOT NULL, photo_path TEXT NOT NULL, '
              'overlay_path TEXT, kind TEXT NOT NULL, class_id TEXT NOT NULL, crop TEXT NOT NULL, label_en TEXT NOT NULL, '
              'label_ur TEXT NOT NULL, confidence REAL NOT NULL, rust_percent REAL, severity_level TEXT, cobb_label TEXT, '
              "advice_en TEXT NOT NULL DEFAULT '', advice_ur TEXT NOT NULL DEFAULT '', lat REAL, lon REAL, "
              "dummy_model INTEGER NOT NULL DEFAULT 0, crop_stage TEXT NOT NULL DEFAULT 'unknown', "
              "variety TEXT NOT NULL DEFAULT 'unknown')")));
      await v2.insert('scans', {'id': 'old', 'created_at': 1, 'photo_path': 'x', 'kind': 'rust', 'class_id': 'a',
          'crop': 'wheat', 'label_en': 'a', 'label_ur': 'a', 'confidence': 1.0});
      await v2.close();

      final s = await ScanStore.open(dir: dir, factory: databaseFactoryFfi);
      expect((await s.list()).single.id, 'old');
      await s.logs.add(FarmLog(at: now, activity: FarmActivity.fertilise));
      expect(await s.logs.list(), hasLength(1));
      await s.close();
      await dir.delete(recursive: true);
    });
  });

  group('spray rules read the diary', () {
    final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
    final record = ScanRecord(
      id: 's1',
      createdAt: now,
      photoPath: '/x.jpg',
      kind: ScanKind.rust,
      classId: 'wheat__yellow_rust',
      crop: 'wheat',
      labelEn: 'Wheat yellow (stripe) rust',
      labelUr: 'گندم کی پیلی کنگی',
      confidence: 0.9,
      rustPercent: 20,
      cropStage: 'jointing',
    );

    Future<void> pumpCard(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(localizedApp(
        Scaffold(
          body: SingleChildScrollView(
            child: RustAdviceCard(record: record, rules: rules, logs: logs(), now: () => now),
          ),
        ),
      ));
      // The diary read is real I/O: let it finish outside the fake clock.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    testWidgets('"I sprayed" logs the spray and the advice switches to watching', (tester) async {
      await pumpCard(tester);
      expect(find.text('Time to spray'), findsOneWidget);
      expect(find.text('No spray yet'), findsOneWidget);

      await tester.ensureVisible(find.text('I sprayed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I sprayed'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Nativo').last);
      await tester.tap(find.textContaining('Nativo').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save  ·  Today'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save  ·  Today'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();

      expect(find.text('Keep watching'), findsOneWidget);
      expect(find.text('Sprayed today'), findsOneWidget);
      final saved = await tester.runAsync(() => logs().list());
      expect(saved!.single.productId, 'nativo');
      expect(saved.single.scanId, 's1');
    });

    testWidgets('a triazole spray 20 days ago: spray again, other groups first', (tester) async {
      await tester.runAsync(() => logs().add(
          FarmLog(at: now.subtract(const Duration(days: 20)), activity: FarmActivity.spray, productId: 'propiconazole')));
      await pumpCard(tester);
      expect(find.text('Time to spray'), findsOneWidget);
      expect(find.text('Sprayed 20 days ago'), findsOneWidget);
      // The rotation note sits under "Why, and safety".
      await tester.scrollUntilVisible(find.text('Why, and safety'), 300);
      await tester.tap(find.text('Why, and safety'));
      await tester.pumpAndSettle();
      expect(find.textContaining('add a kind of fungicide (FRAC group)'), findsOneWidget);
    });
  });
}
