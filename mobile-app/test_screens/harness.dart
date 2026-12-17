// Screenshot harness for the farmer build: renders every scene with the real
// fonts and icons, on several phones and font sizes, checks each shot (layout
// errors, Android accessibility guidelines) and writes what it found next to
// the PNG for tool/screens_report.dart.
//
//   tool/screens.sh              render on one phone, then build the report
//   tool/screens.sh all          small, regular and large phone, at 1x and 1.3x text
//   tool/screens.sh approve      take the current shots as the baseline to diff against
//
// Or directly: flutter test test_screens --update-goldens
//   --dart-define=SCREENS_DEVICES=small,phone,large   (default: phone)
//   --dart-define=SCREENS_SCALES=1,1.3                (default: 1)
//   --dart-define=SCREENS_ONLY=result                 (scene ids containing this)
//   --dart-define=SCREENS_A11Y=false                  (skip the guideline checks)
//
// Not part of CI: Linux and macOS render text differently, so the PNGs are
// for review on one machine, not for pass/fail comparison across machines.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/l10n/app_localizations.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/scan/scan_service.dart';
import 'package:wheat_agent_mobile/scan/scan_store.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer_home_screen.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';
import 'package:wheat_agent_mobile/ui/fasal_theme.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';

import '../test/advisor/scripted_model.dart';

// ---------------------------------------------------------------- settings

const _devicesArg = String.fromEnvironment('SCREENS_DEVICES', defaultValue: 'phone');
const _scalesArg = String.fromEnvironment('SCREENS_SCALES', defaultValue: '1');
const _only = String.fromEnvironment('SCREENS_ONLY');
const _a11y = bool.fromEnvironment('SCREENS_A11Y', defaultValue: true);

/// Phones in dp: a small budget phone, a common mid-range one, a large one.
const deviceSizes = {
  'small': Size(360, 640),
  'phone': Size(390, 844),
  'large': Size(412, 915),
};

const locales = [Locale('ur'), Locale('en')];

/// Long pages are captured in full, up to this height in dp.
const _maxHeight = 5200.0;
const _outDir = 'test_screens/out';

// ---------------------------------------------------------------- fixtures

/// Every shot happens at this moment, so dates and "N days ago" never drift.
final fixedNow = DateTime(2026, 11, 28, 9, 30);
DateTime clock() => fixedNow;

class Fixtures {
  final RustRules rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());
  final TriageContract triage = TriageContract.parse(
    labelsJson: File('assets/triage/labels.json').readAsStringSync(),
    preprocessJson: File('assets/triage/triage_preprocess.json').readAsStringSync(),
  );
  final String photoPath = File('test_screens/sample_small.jpg').absolute.path;
  late final Uint8List photo = File(photoPath).readAsBytesSync();

  /// Sown 40 days before [fixedNow]: tillering, Akbar-2019, 5 acres.
  final MyField field = MyField(sownOn: DateTime(2026, 10, 19), variety: 'akbar_2019', acres: 5);

  ScanRecord rec(
    double pct, {
    DateTime? at,
    ScanKind kind = ScanKind.rust,
    bool advice = true,
    String stage = 'jointing',
  }) =>
      ScanRecord(
        id: '1',
        createdAt: at ?? fixedNow.subtract(const Duration(minutes: 2)),
        photoPath: photoPath,
        kind: kind,
        classId: kind == ScanKind.rust ? 'wheat__yellow_rust' : 'wheat__leaf_rust',
        crop: 'wheat',
        labelEn: kind == ScanKind.rust ? 'Wheat yellow (stripe) rust' : 'Wheat brown (leaf) rust',
        labelUr: kind == ScanKind.rust ? 'گندم کی پیلی کنگی' : 'گندم کی بھوری کنگی',
        confidence: 0.93,
        rustPercent: kind == ScanKind.rust ? pct : null,
        severityLevel: kind == ScanKind.rust ? (pct == 0 ? 'HEALTHY' : 'MODERATE') : null,
        cobbLabel: kind == ScanKind.rust ? (pct == 0 ? '0' : '20MS') : null,
        cropStage: stage,
        variety: 'akbar_2019',
        adviceEn: advice ? 'Brown rust is usually milder than yellow rust. Ask the agriculture officer before spraying.' : '',
        adviceUr: advice ? 'بھوری کنگی عام طور پر پیلی کنگی سے کم نقصان کرتی ہے۔ سپرے سے پہلے زرعی افسر سے پوچھیں۔' : '',
      );

  Future<ScanStore> emptyStore() async =>
      ScanStore.open(dir: await Directory.systemTemp.createTemp('screens'), factory: databaseFactoryFfi);

  /// A season so far: a spray-verdict rust scan 3 days ago, a clean one 12
  /// days ago, and a spray, an irrigation and a fertiliser in the diary.
  Future<ScanService> service({bool history = true}) async {
    final store = await emptyStore();
    if (history) {
      await store.save(rec(22, at: fixedNow.subtract(const Duration(days: 3))), photo);
      await store.save(rec(0, at: fixedNow.subtract(const Duration(days: 12))), photo);
      await store.logs.add(FarmLog(at: fixedNow.subtract(const Duration(days: 5)), activity: FarmActivity.spray, productId: 'nativo'));
      await store.logs.add(FarmLog(at: fixedNow.subtract(const Duration(days: 3)), activity: FarmActivity.irrigate));
      await store.logs.add(FarmLog(at: fixedNow.subtract(const Duration(days: 10)), activity: FarmActivity.fertilise));
    }
    return ScanService(
      // Rust found at once; the measurement never finishes, so processing stays on step 2.
      classify: (_) async => triage.decide([for (final l in triage.labels) l.id == 'wheat__yellow_rust' ? 10.0 : 0.0]),
      measureRust: (_) => Completer<RustPipelineResult>().future,
      store: store,
      rules: rules,
      now: clock,
    );
  }

  Widget advisor({bool ready = false, List<(bool, String)> messages = const [], String? tool, Key? key, Advisor? live}) =>
      FarmerAdvisorTab(
        key: key,
        gemma: GemmaService(),
        rag: WheatRagService(),
        context: ValueNotifier(null),
        advisor: live,
        startReady: ready,
        initialMessages: messages,
        initialTool: tool,
      );

  /// A real Advisor (real tools, rules, stores and cards) on this season's
  /// data, with the model's words scripted: what a conversation looks like
  /// without the 2.6 GB model.
  Advisor liveAdvisor(ScanService service, List<ModelReply> script) => Advisor(
        model: ScriptedModel.sequence(script),
        tools: advisorTools(),
        context: AdvisorContext(
          rules: rules,
          now: clock,
          field: () async => field,
          diary: service.store.logs,
          scans: service.store,
          location: () async => (lat: 31.52, lon: 74.36),
          // Three cool, dewy nights; light rain tomorrow.
          pastWeather: (_, _) async =>
              HourlyWeather(tempC: List.filled(12, 9.0), rh: List.filled(12, 96.0), rainMm: List.filled(12, 0.0)),
          forecast: (_, _) async => [
            for (final (i, rain, chance, lo, hi) in [(0, 0.0, 5, 7, 21), (1, 4.2, 70, 9, 17), (2, 0.6, 30, 8, 19), (3, 0.0, 10, 6, 22)])
              DayForecast(day: fixedNow.add(Duration(days: i)), rainMm: rain, rainChance: chance, minC: lo.toDouble(), maxC: hi.toDouble()),
          ],
        ),
      );
}

/// The farmer home's real bottom bar around a tab.
Widget frame(Widget body, int index) => Builder(
      builder: (context) => Scaffold(
        appBar: index == 2 ? AppBar(title: Text(AppLocalizations.of(context).navAdvisor)) : null,
        body: body,
        bottomNavigationBar: FarmerNavigationBar(index: index, onSelected: (_) {}),
      ),
    );

// ---------------------------------------------------------------- scenes

/// One screen state to photograph. [id] sorts the report; [section], [title]
/// and [note] are what a reviewer reads under the picture.
class Scene {
  final String id;
  final String section;
  final String title;
  final String note;

  /// Builds the screen. Runs inside the test, so it may await real I/O
  /// through [ShotContext.io].
  final Future<Widget> Function(ShotContext c) build;

  /// Taps and drags after the first frame (open a sheet, expand a section).
  final Future<void> Function(WidgetTester t, AppLocalizations l)? then;

  /// False for screens that never settle (spinners, the processing sweep).
  final bool settle;

  /// Capture the whole scroll length rather than one screen. Off for shots
  /// of a sheet or dialog, which are about the visible screen.
  final bool fullLength;

  /// Only one locale / device / scale (e.g. the icon sheet).
  final bool single;

  /// Guideline findings reviewed and accepted, by check id ('tap-target',
  /// 'labels', 'contrast'), with the reason. They stay in the report, marked
  /// as accepted, and are not counted as issues.
  final Map<String, String> accepted;

  const Scene(
    this.id, {
    required this.section,
    required this.title,
    this.note = '',
    required this.build,
    this.then,
    this.settle = true,
    bool? fullLength,
    this.single = false,
    this.accepted = const {},
  }) : fullLength = fullLength ?? then == null;
}

class ShotContext {
  final WidgetTester tester;
  final Fixtures f;
  final Locale locale;
  ShotContext(this.tester, this.f, this.locale);

  String get code => locale.languageCode;
  AppLocalizations get l => lookupAppLocalizations(locale);

  /// Runs real I/O (SQLite, files) outside the fake clock.
  Future<T> io<T>(Future<T> Function() fn) async => (await tester.runAsync(fn)) as T;
}

// ---------------------------------------------------------------- runner

Future<void> _loadFont(String family, String path) async {
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await loader.load();
}

Future<void> _setUp() async {
  sqfliteFfiInit();
  await _loadFont('NotoNaskhArabic', 'assets/fonts/NotoNaskhArabic-Regular.ttf');
  await _loadFont('GoogleSansFlex', 'assets/fonts/GoogleSansFlex.ttf');
  await _loadFont('GoogleSansFlexUrdu', 'assets/fonts/GoogleSansFlexUrdu.ttf');
  final cfg = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, dynamic>;
  final root = (cfg['packages'] as List).firstWhere((p) => p['name'] == 'material_symbols_icons')['rootUri'] as String;
  final pkg = Uri.parse(root).isAbsolute ? Uri.parse(root) : Uri.file('${Directory.current.path}/.dart_tool/').resolve(root);
  await _loadFont('packages/material_symbols_icons/MaterialSymbolsRounded',
      '${pkg.toFilePath()}/lib/fonts/MaterialSymbolsRounded.ttf');
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter';
  final icons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await _loadFont('MaterialIcons', icons.path);
  // The Advisor asks path_provider whether the model is downloaded.
  final docs = await Directory.systemTemp.createTemp('screens_docs');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => docs.path,
  );
  Directory('$_outDir/meta').createSync(recursive: true);
}

Widget _app(Widget home, Locale locale) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: fasalTheme(locale),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

/// Registers one test per scene × locale × device × text scale.
void runScenes(List<Scene> scenes) {
  TestWidgetsFlutterBinding.ensureInitialized();
  final f = Fixtures();
  final devices = _devicesArg.split(',').map((s) => s.trim()).where(deviceSizes.containsKey).toList();
  final scales = _scalesArg.split(',').map((s) => double.parse(s.trim())).toList();
  setUpAll(_setUp);

  for (final scene in scenes) {
    if (_only.isNotEmpty && !scene.id.contains(_only)) continue;
    for (final locale in scene.single ? [const Locale('en')] : locales) {
      for (final device in scene.single ? ['phone'] : devices) {
        for (final scale in scene.single ? [1.0] : scales) {
          final name = '${scene.id}__${locale.languageCode}__${device}__${scale}x';
          testWidgets(name, (t) => _shoot(t, f, scene, name, locale, device, scale));
        }
      }
    }
  }
}

Future<void> _shoot(WidgetTester tester, Fixtures f, Scene scene, String name, Locale locale, String device,
    double scale) async {
  final viewport = deviceSizes[device]!;
  const dpr = 2.0;
  _decoded.clear();
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = viewport * dpr;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final semantics = tester.ensureSemantics();

  final errors = <String>[];
  void collect() {
    for (var e = tester.takeException(); e != null; e = tester.takeException()) {
      final msg = '$e'.split('\n').first;
      if (!errors.contains(msg)) errors.add(msg);
    }
  }

  Future<void> rest() async {
    if (scene.settle) {
      try {
        await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 10));
      } on FlutterError catch (e) {
        errors.add('Never settled: ${'$e'.split('\n').first}');
      }
    } else {
      await tester.pump(const Duration(milliseconds: 700));
    }
    collect();
  }

  final c = ShotContext(tester, f, locale);
  final screen = await scene.build(c);
  await tester.pumpWidget(_app(screen, locale));
  collect();
  await _settleIo(tester);
  await _loadImages(tester);
  await rest();

  if (scene.then != null) {
    try {
      await scene.then!(tester, c.l);
    } catch (e) {
      errors.add('Interaction failed: ${'$e'.split('\n').first}');
    }
    await _settleIo(tester);
    await _loadImages(tester);
    await rest();
  }

  // Grow the window to the content so long pages are captured whole; the
  // report marks where the phone's screen ends.
  var height = viewport.height;
  if (scene.fullLength) {
    for (var i = 0; i < 4; i++) {
      final extra = _scrollExtra(tester);
      if (extra <= 0.5 || height >= _maxHeight) break;
      height = (height + extra).clamp(viewport.height, _maxHeight).ceilToDouble();
      tester.view.physicalSize = Size(viewport.width, height) * dpr;
      await tester.pump();
      await _loadImages(tester);
      await rest();
    }
  }

  final checks = <Map<String, Object?>>[];
  if (_a11y) {
    for (final (id, g) in [
      ('tap-target', androidTapTargetGuideline),
      ('labels', labeledTapTargetGuideline),
      ('contrast', textContrastGuideline),
    ]) {
      try {
        final r = await g.evaluate(tester);
        checks.add({
          'id': id,
          'passed': r.passed,
          'reason': r.passed ? '' : r.reason,
          if (!r.passed && scene.accepted.containsKey(id)) 'accepted': scene.accepted[id],
        });
      } catch (e) {
        checks.add({'id': id, 'passed': null, 'reason': 'Could not run: ${'$e'.split('\n').first}'});
      }
    }
  }
  semantics.dispose();

  await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/shots/$name.png'));
  collect();

  File('$_outDir/meta/$name.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
    'name': name,
    'id': scene.id,
    'section': scene.section,
    'title': scene.title,
    'note': scene.note,
    'locale': locale.languageCode,
    'device': device,
    'scale': scale,
    'viewport': [viewport.width, viewport.height],
    'height': height,
    'errors': errors,
    'checks': checks,
  }));

  // Layout errors fail the run, but only after the picture and the report
  // entry exist, so the broken screen can be seen.
  if (errors.isNotEmpty) fail('${errors.length} error(s) on $name:\n${errors.join('\n')}');
}

/// Lets real I/O started by the screen (SQLite reads of history and the
/// diary) finish: fake time alone never completes it. Waits until the tree
/// stops changing, up to about two seconds.
Future<void> _settleIo(WidgetTester tester) async {
  var last = -1, stable = 0;
  for (var i = 0; i < 20 && stable < 2; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 16));
    final n = find.byWidgetPredicate((_) => true).evaluate().length;
    stable = n == last ? stable + 1 : 0;
    last = n;
  }
}

/// The tallest vertical scroll view's hidden length, in dp.
double _scrollExtra(WidgetTester tester) {
  var extra = 0.0;
  for (final e in find.byType(Scrollable).evaluate()) {
    final s = (e as StatefulElement).state as ScrollableState;
    if (s.position.axis != Axis.vertical || !s.position.hasContentDimensions) continue;
    final ext = s.position.maxScrollExtent - s.position.minScrollExtent;
    if (ext > extra) extra = ext;
  }
  return extra;
}

final _decoded = <Object>{};

/// File and memory images start decoding in the fake-async zone, where the
/// read never finishes. Decode each for real, then nudge the pixel ratio so
/// every Image re-resolves and picks the decoded copy from the cache.
/// The screen keeps its state (no rebuild from scratch).
Future<void> _loadImages(WidgetTester tester) async {
  final images = find.byType(Image).evaluate().where((e) => !_decoded.contains((e.widget as Image).image)).toList();
  if (images.isEmpty) return;
  for (final e in images) {
    final provider = (e.widget as Image).image;
    final key = await tester.runAsync(() => provider.obtainKey(createLocalImageConfiguration(e)));
    if (key != null) imageCache.evict(key, includeLive: true);
  }
  await tester.runAsync(() async {
    for (final e in images) {
      final done = Completer<void>();
      final provider = (e.widget as Image).image;
      final stream = provider.resolve(createLocalImageConfiguration(e));
      late final ImageStreamListener listener;
      listener = ImageStreamListener((_, _) {
        if (!done.isCompleted) done.complete();
        stream.removeListener(listener);
      }, onError: (_, _) {
        if (!done.isCompleted) done.complete();
      });
      stream.addListener(listener);
      await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
      _decoded.add(provider);
    }
  });
  // Images listen to the pixel ratio (not the size): wiggle it.
  final size = tester.view.physicalSize, dpr = tester.view.devicePixelRatio;
  tester.view.devicePixelRatio = dpr + 0.001;
  await tester.pump();
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}
