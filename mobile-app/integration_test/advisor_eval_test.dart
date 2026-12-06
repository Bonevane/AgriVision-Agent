// The Advisor evaluation on a phone, with the real Gemma model, the real
// knowledge base and the real tools on a fixed sample farm. Needs the model
// already downloaded on the phone (open the Advisor once in the app).
//
//   tool/advisor_eval.sh            (Android phone connected)
//
// Prints ADVISOREVAL lines that the script turns into
// tool/out/advisor_eval_<date>.md and .json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/eval.dart';
import 'package:wheat_agent_mobile/advisor/eval_scenarios.dart';
import 'package:wheat_agent_mobile/advisor/eval_holdout.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/llm/gemma_runtime.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/vision/classifier_models.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';
import 'package:wheat_agent_mobile/vision/segmentation_models.dart';
import 'package:wheat_agent_mobile/app/flavor.dart';

const _only = String.fromEnvironment('EVAL_ONLY');
// EVAL_SET=holdout: the frozen held-out set (lib/advisor/eval_holdout.dart).
const _set = String.fromEnvironment('EVAL_SET');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Advisor evaluation', (tester) async {
    debugPrint('ADVISOREVAL-BEGIN');
    await FlutterGemma.initialize(inferenceEngines: const [LiteRtLmEngine()], vectorStore: QdrantVectorStore());
    // Creates Android/data/<app>/files as the app's own folder; one made by `adb shell mkdir`
    // after a reinstall belongs to the shell user and the app cannot read models pushed into it.
    await getExternalStorageDirectory();
    final gemma = GemmaService();
    if (!await gemma.isModelDownloaded()) {
      debugPrint('ADVISOREVAL skipped: the model is not on this phone. Open the Advisor in the app once first.');
      markTestSkipped('model not downloaded');
      return;
    }
    await gemma.ensureModelInstalled();
    final rag = WheatRagService();
    await rag.ensureReady();
    final rules = RustRules.parse(await rootBundle.loadString('assets/rules/rust_rules.json'));

    // The sample farm (see eval_scenarios.dart).
    final now = DateTime.now();
    final dir = await Directory((await getTemporaryDirectory()).path).createTemp('advisor_eval');
    final store = await ScanStore.open(dir: dir);
    final photo = (await rootBundle.load('assets/samples/wheat2.jpg')).buffer.asUint8List();
    ScanRecord scan(double pct, int daysAgo) => ScanRecord(
          id: '',
          createdAt: now.subtract(Duration(days: daysAgo)),
          photoPath: '',
          kind: ScanKind.rust,
          classId: 'wheat__yellow_rust',
          crop: 'wheat',
          labelEn: 'Wheat yellow (stripe) rust',
          labelUr: 'گندم کی پیلی کنگی',
          confidence: 0.9,
          rustPercent: pct,
          cropStage: 'tillering',
          variety: 'akbar_2019',
        );
    await store.save(scan(0, 12), photo);
    await store.save(scan(22, 3), photo);
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 5)), activity: FarmActivity.spray, productId: 'nativo'));
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 3)), activity: FarmActivity.irrigate));
    await store.logs.add(FarmLog(at: now.subtract(const Duration(days: 10)), activity: FarmActivity.fertilise));

    final classifier = createClassifier(FlavorConfig.farmer.classifier);
    final segmenter = createSegmenter(FlavorConfig.farmer.segmenter);
    await classifier.load();
    await segmenter.load();
    final pipeline = RustPipeline(classifier: classifier, segmenter: segmenter);
    final today = DateTime(now.year, now.month, now.day);

    final advisor = Advisor(
      model: const GemmaModel(),
      tools: advisorTools(),
      context: AdvisorContext(
        rules: rules,
        field: () async => MyField(sownOn: today.subtract(const Duration(days: 40)), variety: 'akbar_2019', acres: 5),
        diary: store.logs,
        scans: store,
        location: () async => (lat: 31.52, lon: 74.36),
        pastWeather: (_, _) async =>
            HourlyWeather(tempC: List.filled(12, 9.0), rh: List.filled(12, 96.0), rainMm: List.filled(12, 0.0)),
        forecast: (_, _) async => [
          for (final (i, rain, chance, lo, hi) in [(0, 0.0, 5, 7, 21), (1, 4.2, 70, 9, 17), (2, 0.6, 30, 8, 19), (3, 0.0, 10, 6, 22)])
            DayForecast(day: today.add(Duration(days: i)), rainMm: rain, rainChance: chance, minC: lo.toDouble(), maxC: hi.toDouble()),
        ],
        searchGuide: (q) async => [
          for (final p in await rag.searchPassages(q)) GuideHit(id: p.id, topic: p.topic, source: p.source, text: p.text),
        ],
        measureRust: (p) => pipeline.run(p, maxDim: 2000),
      ),
    );

    // Markers for tool/power: the energy window of each question runs from its START line to its
    // ADVISOREVAL line; LOADED ends the model/guide/vision loading window.
    // Start the inference engine here, not inside the first question (getActiveModel builds it once
    // and later calls reuse it), so loading cost isn't charged to whichever question comes first.
    await FlutterGemma.getActiveModel(maxTokens: gemmaContextTokens, preferredBackend: gemmaBackend);
    debugPrint('ADVISOREVAL-LOADED');
    final results = <EvalResult>[];
    for (final s in _set == 'holdout' ? evalHoldout : evalScenarios) {
      if (_only.isNotEmpty && !s.id.contains(_only)) continue;
      debugPrint('ADVISOREVAL-START ${s.id}');
      final r = await runScenario(advisor, s, photo: photo);
      results.add(r);
      debugPrint('ADVISOREVAL ${jsonEncode(r.toJson())}');
    }
    final report = evalReport(results);
    // Peak resident memory of the whole app process (vision models, guide,
    // Gemma). GPU buffers are not in it; tool/advisor_eval.sh adds dumpsys's.
    final hwm = RegExp(r'VmHWM:\s+(\d+) kB').firstMatch(File('/proc/self/status').readAsStringSync());
    debugPrint('ADVISOREVAL-MD ');
    debugPrint('ADVISOREVAL-MD Backend $gemmaBackendName, context $gemmaContextTokens tokens, '
        'peak RSS ${hwm == null ? '?' : (int.parse(hwm.group(1)!) / 1048576).toStringAsFixed(2)} GB.');
    for (final line in const LineSplitter().convert(report)) {
      debugPrint('ADVISOREVAL-MD $line');
    }
    binding.reportData = {'advisor_eval': [for (final r in results) r.toJson()]};

    await store.close();
    await rag.close();
    classifier.dispose();
    segmenter.dispose();
  }, timeout: const Timeout(Duration(minutes: 45)));
}
