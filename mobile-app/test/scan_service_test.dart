import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_service.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';

TriageContract _contract({bool dummy = false, Map<String, TriageAdvice> advice = const {}}) {
  final c = TriageContract.parse(
    labelsJson: File('assets/triage/labels.json').readAsStringSync(),
    preprocessJson: File('assets/triage/triage_preprocess.json').readAsStringSync(),
  );
  return TriageContract(
    labels: c.labels,
    advice: advice,
    preprocess: TriagePreprocess(
      inputName: 'pixel_values',
      outputName: 'logits',
      width: 224,
      height: 224,
      mean: const [0.5, 0.5, 0.5],
      std: const [0.5, 0.5, 0.5],
      retakeThreshold: 0.5,
      dummy: dummy,
    ),
  );
}

List<double> _confident(TriageContract c, String id) =>
    [for (final l in c.labels) l.id == id ? 10.0 : 0.0];

/// [rustPatches] of [total] patches, with the mask covering the same share of the leaf.
RustPipelineResult _rust(int rustPatches, {int total = 100}) => RustPipelineResult(
      totalPatches: total,
      rustPatchCount: rustPatches,
      groupCount: 1,
      overlayPng: Uint8List.fromList([137, 80, 78, 71]),
      rustPixels: rustPatches * 1000,
      leafPixels: total * 1000,
    );

void main() {
  sqfliteFfiInit();
  late Directory tmp;
  late ScanStore store;
  final photo = Uint8List.fromList(List.filled(64, 7));
  var rustCalls = 0;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('scan_test');
    store = await ScanStore.open(dir: tmp, factory: databaseFactoryFfi);
    rustCalls = 0;
  });

  tearDown(() async {
    await store.close();
    await tmp.delete(recursive: true);
  });

  ScanService service(TriageContract c, List<double> logits, {int rustPatches = 30}) => ScanService(
        classify: (_) async => c.decide(logits),
        measureRust: (_) async {
          rustCalls++;
          return _rust(rustPatches);
        },
        store: store,
        locate: () async => (lat: 31.5, lon: 74.3),
        now: () => DateTime(2026, 11, 27, 10, 30),
      );

  test('stripe rust: measures, scores Cobb, saves photo + overlay', () async {
    final c = _contract();
    final stages = <ScanStage>[];
    final r = await service(c, _confident(c, 'wheat__yellow_rust')).scan(photo, onStage: stages.add);

    expect(r.kind, ScanKind.rust);
    expect(rustCalls, 1);
    expect(r.rustPercent, 30);
    expect(r.severityLevel, 'MODERATE');
    expect(r.cobbLabel, '20MS');
    expect(r.lat, 31.5);
    expect(File(r.photoPath).readAsBytesSync(), photo);
    expect(File(r.overlayPath!).existsSync(), isTrue);
    expect(stages, [ScanStage.checking, ScanStage.measuringRust, ScanStage.saving, ScanStage.done]);

    final listed = await store.list();
    expect(listed.single.id, r.id);
    expect(listed.single.severityLevel, 'MODERATE');
  });

  test('other problem: advice card, no rust run, advice saved', () async {
    final c = _contract(advice: {
      'cotton__leaf_curl': const TriageAdvice(en: 'Control whitefly.', ur: 'سفید مکھی', checkedBy: 'Dr X'),
    });
    final r = await service(c, _confident(c, 'cotton__leaf_curl')).scan(photo);

    expect(r.kind, ScanKind.other);
    expect(rustCalls, 0);
    expect(r.overlayPath, isNull);
    expect(r.adviceEn, 'Control whitefly.');
    expect((await store.get(r.id))!.adviceUr, 'سفید مکھی');
  });

  test('advice nobody has checked yet says so', () async {
    final c = _contract(advice: {'cotton__leaf_curl': const TriageAdvice(en: 'Control whitefly.', ur: 'سفید مکھی')});
    final r = await service(c, _confident(c, 'cotton__leaf_curl')).scan(photo);

    expect(r.adviceEn, startsWith('Control whitefly.'));
    expect(r.adviceEn, contains('not yet checked by an agronomist'));
    expect(r.adviceUr, contains('زرعی ماہر'));
  });

  test('not a leaf: retake, nothing saved', () async {
    final c = _contract();
    final r = await service(c, _confident(c, 'other__not_a_leaf')).scan(photo);
    expect(r.kind, ScanKind.retake);
    expect(rustCalls, 0);
    expect(await store.list(), isEmpty);
  });

  test('unsure: retake, nothing saved', () async {
    final c = _contract();
    final r = await service(c, List.filled(c.numClasses, 0)).scan(photo);
    expect(r.kind, ScanKind.retake);
    expect(await store.list(), isEmpty);
  });

  test('dummy triage model: every photo is checked for stripe rust', () async {
    final c = _contract(dummy: true);
    final r = await service(c, List.filled(c.numClasses, 0), rustPatches: 0).scan(photo);
    expect(r.kind, ScanKind.rust);
    expect(r.classId, 'wheat__yellow_rust');
    expect(r.dummyModel, isTrue);
    expect(r.severityLevel, 'HEALTHY');
    expect(rustCalls, 1);
  });

  test('location failure never blocks a scan', () async {
    final c = _contract();
    final s = ScanService(
      classify: (_) async => c.decide(_confident(c, 'wheat__yellow_rust')),
      measureRust: (_) async => _rust(5),
      store: store,
      locate: () async => throw StateError('no GPS'),
    );
    final r = await s.scan(photo);
    expect(r.hasLocation, isFalse);
    expect(await store.list(), hasLength(1));
  });

  test('a new scan starts from the last scan\'s stage and variety', () async {
    final c = _contract();
    final s = service(c, _confident(c, 'wheat__yellow_rust'));
    final first = await s.scan(photo);
    expect(first.cropStage, 'unknown');
    await store.updateContext(first.id, cropStage: 'flag_leaf', variety: 'susceptible');
    final second = await s.scan(photo);
    expect((second.cropStage, second.variety), ('flag_leaf', 'susceptible'));
  });

  test('a version 1 history database upgrades without losing scans', () async {
    final dir = await Directory.systemTemp.createTemp('scan_v1');
    final path = '${dir.path}/scans.db';
    final v1 = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: (db, _) =>
        db.execute('CREATE TABLE scans (id TEXT PRIMARY KEY, created_at INTEGER NOT NULL, photo_path TEXT NOT NULL, '
            'overlay_path TEXT, kind TEXT NOT NULL, class_id TEXT NOT NULL, crop TEXT NOT NULL, label_en TEXT NOT NULL, '
            "label_ur TEXT NOT NULL, confidence REAL NOT NULL, rust_percent REAL, severity_level TEXT, cobb_label TEXT, "
            "advice_en TEXT NOT NULL DEFAULT '', advice_ur TEXT NOT NULL DEFAULT '', lat REAL, lon REAL, "
            'dummy_model INTEGER NOT NULL DEFAULT 0)')));
    await v1.insert('scans', {'id': 'old', 'created_at': 1, 'photo_path': 'x', 'kind': 'rust', 'class_id': 'a',
        'crop': 'wheat', 'label_en': 'a', 'label_ur': 'a', 'confidence': 1.0});
    await v1.close();

    final upgraded = await ScanStore.open(dir: dir, factory: databaseFactoryFfi);
    final old = (await upgraded.list()).single;
    expect((old.id, old.cropStage, old.variety), ('old', 'unknown', 'unknown'));
    expect(await upgraded.chats.list(), isEmpty); // the chat tables were added
    await upgraded.close();
    await dir.delete(recursive: true);
  });

  test('history is newest first and delete removes files', () async {
    final c = _contract();
    var t = DateTime(2026, 1, 1);
    final s = ScanService(
      classify: (_) async => c.decide(_confident(c, 'wheat__yellow_rust')),
      measureRust: (_) async => _rust(10),
      store: store,
      now: () => t = t.add(const Duration(hours: 1)),
    );
    final a = await s.scan(photo);
    final b = await s.scan(photo);
    expect((await store.list()).map((e) => e.id), [b.id, a.id]);

    await store.delete(a.id);
    expect(File(a.photoPath).existsSync(), isFalse);
    expect(File(a.overlayPath!).existsSync(), isFalse);
    expect((await store.list()).single.id, b.id);
  });

  test('"my field": stage from the sowing date and variety from the field', () async {
    final c = _contract();
    final s = ScanService(
      classify: (_) async => c.decide(_confident(c, 'wheat__yellow_rust')),
      measureRust: (_) async => _rust(5),
      store: store,
      field: () async => MyField(sownOn: DateTime(2026, 9, 15), variety: 'akbar_2019'),
      now: () => DateTime(2026, 11, 27, 10, 30),
    );
    final r = await s.scan(photo);
    expect(r.cropStage, 'jointing'); // 73 days after sowing
    expect(r.variety, 'akbar_2019');
  });

  test('without "my field" stage and variety carry over from the last scan', () async {
    final c = _contract();
    final first = await service(c, _confident(c, 'wheat__yellow_rust')).scan(photo);
    await store.updateContext(first.id, cropStage: 'heading', variety: 'dilkash_20');
    final second = await service(c, _confident(c, 'wheat__yellow_rust')).scan(photo);
    expect(second.cropStage, 'heading');
    expect(second.variety, 'dilkash_20');
  });
}
