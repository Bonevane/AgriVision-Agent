import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../advisor/tools.dart';
import '../agent/farm_context.dart';
import '../app/flavor.dart';
import '../app/locale_controller.dart';
import '../field/my_field.dart';
import '../l10n/app_localizations.dart';
import '../llm/gemma_service.dart';
import '../agent/weather_service.dart';
import '../rag/wheat_rag_service.dart';
import '../rules/rust_rules.dart';
import '../rules/weather_cache.dart';
import '../scan/scan_service.dart';
import '../scan/scan_store.dart';
import '../triage/triage_classifier.dart';
import '../vision/rust_classifier.dart';
import '../vision/rust_mask_segmenter.dart';
import '../vision/rust_pipeline.dart';
import '../vision/classifier_models.dart';
import '../vision/segmentation_models.dart';
import 'farmer/advisor_tab.dart';
import 'diary_tab.dart';
import 'scan_tab.dart';

/// Farmer-flavour home: Scan (photo -> triage -> rust or advice -> history),
/// Diary (sprays, irrigation, fertiliser; read by the spray rules)
/// and Advisor (the agent), on the fixed model pair from FlavorConfig.
///
/// Triage + the rust pair are ~14 MB of ONNX sessions, so unlike HomeScreen
/// they are loaded once and kept resident instead of being swapped per tab.
class FarmerHomeScreen extends StatefulWidget {
  final FlavorConfig config;

  /// App language; null in tests that pump the screen on its own.
  final LocaleController? locale;
  const FarmerHomeScreen({super.key, this.config = FlavorConfig.farmer, this.locale});

  @override
  State<FarmerHomeScreen> createState() => _FarmerHomeScreenState();
}

class _FarmerHomeScreenState extends State<FarmerHomeScreen> with WidgetsBindingObserver {
  late final RustClassifier _classifier = createClassifier(widget.config.classifier);
  late final RustMaskSegmenter _segmenter = createSegmenter(widget.config.segmenter);
  final _gemma = GemmaService();
  final _rag = WheatRagService();
  final _triage = TriageClassifier();
  final _scan = ValueNotifier<ScanService?>(null);
  final _loadError = ValueNotifier<String?>(null);
  final _advisorContext = ValueNotifier<AdvisorContext?>(null);
  final _field = MyFieldController();
  final _diaryKey = GlobalKey<DiaryTabState>();
  final _scanKey = GlobalKey<ScanTabState>();
  final _advisorKey = GlobalKey<FarmerAdvisorTabState>();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadModels();
    _refreshWeather();
  }

  /// Keeps the saved weather current while the app is in use, so rust risk
  /// and the forecast still work when the farmer goes offline in the field.
  void _refreshWeather() => WeatherCache.shared.refreshSaved();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshWeather();
  }

  Future<void> _loadModels() async {
    _field.value = await MyFieldController.read();
    try {
      await _triage.load();
      await _classifier.load();
      await _segmenter.load();
      final store = await ScanStore.open();
      final pipeline = RustPipeline(classifier: _classifier, segmenter: _segmenter);
      final weather = WeatherService();
      final rules = RustRules.parse(await rootBundle.loadString('assets/rules/rust_rules.json'));
      if (!mounted) return;
      _scan.value = ScanService(
        classify: _triage.classifyPhoto,
        // 2000 px is the production operating point (Status.md): ~88 patches
        // instead of ~430 on a 12 MP photo.
        measureRust: (photo) => pipeline.runPhoto(photo, maxDim: 2000),
        store: store,
        // Never prompt mid-scan (UX audit 1.1): onboarding asks once, with a reason.
        locate: () => weather.getDeviceLocation(requestPermission: false),
        rules: rules,
        field: () async => _field.value,
      );
      // The Advisor reads the same stores and rules as the rest of the app.
      _advisorContext.value = AdvisorContext(
        rules: rules,
        field: () async => _field.value,
        diary: store.logs,
        scans: store,
        // A weather question is the farmer asking: show the system prompt if allowed.
        location: () => weather.getDeviceLocation(),
        locationProblem: () => switch (weather.lastFailure) {
          LocationFailure.servicesOff =>
            'the phone\'s location switch is off and the farmer did not turn it on when asked (they can turn it on from the quick settings at the top of the screen)',
          LocationFailure.denied => 'the farmer did not allow location when the phone asked',
          LocationFailure.deniedForever =>
            'the app is not allowed to use location and the phone will no longer ask (phone settings > Apps > AgriVision > Permissions > Location)',
          LocationFailure.timedOut || LocationFailure.unknown =>
            'location is on and allowed, but the phone could not find where it is right now (try again outdoors or with Wi-Fi or mobile data on)',
          null => null,
        },
        // Advisor photos go through the same triage as a scan first.
        classifyPhoto: _triage.classify,
        measureRust: (photo) => pipeline.run(photo, maxDim: 2000),
        searchGuide: (q) async => [
          for (final p in await _rag.searchPassages(q))
            GuideHit(id: p.id, topic: p.topic, source: p.source, text: p.text),
        ],
      );
    } catch (e, st) {
      debugPrint('Model load failed: $e\n$st');
      if (mounted) _loadError.value = '$e';
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _triage.dispose();
    _classifier.dispose();
    _segmenter.dispose();
    _scan.value?.store.close();
    _scan.dispose();
    _loadError.dispose();
    _advisorContext.dispose();
    _field.dispose();
    super.dispose();
  }

  void _select(int i) {
    setState(() => _index = i);
    // Scans and sprays can be added from other tabs, so reload when shown.
    if (i == 0) _scanKey.currentState?.refresh();
    if (i == 1) _diaryKey.currentState?.refresh();
    if (i == 2) _advisorKey.currentState?.startIfReady();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      // Scan and Diary draw their own headers; the Advisor keeps a plain bar.
      appBar: _index == 2 ? AppBar(title: Text(l.navAdvisor)) : null,
      body: IndexedStack(
        index: _index,
        children: [
          ScanTab(
            key: _scanKey,
            service: _scan,
            loadError: _loadError,
            locale: widget.locale,
            field: _field,
            onAsk: () => _select(2),
            onAskAbout: (record, advice) {
              _select(2);
              _advisorKey.currentState
                  ?.askAbout(AppLocalizations.of(context).askAboutScanShown, describeScan(record, advice));
            },
          ),
          SafeArea(bottom: false, child: DiaryTab(key: _diaryKey, service: _scan)),
          FarmerAdvisorTab(key: _advisorKey, gemma: _gemma, rag: _rag, context: _advisorContext),
        ],
      ),
      bottomNavigationBar: FarmerNavigationBar(index: _index, onSelected: _select),
    );
  }
}

/// Scan, Diary, Advisor. Public so the screenshot harness shows the real bar.
class FarmerNavigationBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelected;
  const FarmerNavigationBar({super.key, required this.index, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return NavigationBar(
      selectedIndex: index,
      onDestinationSelected: onSelected,
      destinations: [
        NavigationDestination(icon: const Icon(Symbols.photo_camera_rounded), label: l.navScan),
        NavigationDestination(icon: const Icon(Symbols.event_note_rounded), label: l.navDiary),
        NavigationDestination(icon: const Icon(Symbols.forum_rounded), label: l.navAdvisor),
      ],
    );
  }
}
