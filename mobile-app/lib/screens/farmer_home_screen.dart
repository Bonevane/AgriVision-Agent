import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../agent/wheat_agent_service.dart';
import '../app/flavor.dart';
import '../app/locale_controller.dart';
import '../l10n/app_localizations.dart';
import '../llm/gemma_service.dart';
import '../agent/weather_service.dart';
import '../rag/wheat_rag_service.dart';
import '../rules/rust_rules.dart';
import '../scan/scan_service.dart';
import '../scan/scan_store.dart';
import '../triage/triage_classifier.dart';
import '../vision/rust_classifier.dart';
import '../vision/rust_mask_segmenter.dart';
import '../vision/rust_pipeline.dart';
import '../vision/classifier_models.dart';
import '../vision/segmentation_models.dart';
import 'agent_tab.dart';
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

class _FarmerHomeScreenState extends State<FarmerHomeScreen> {
  late final RustClassifier _classifier = createClassifier(widget.config.classifier);
  late final RustMaskSegmenter _segmenter = createSegmenter(widget.config.segmenter);
  final _gemma = GemmaService();
  final _rag = WheatRagService();
  late final _agent = WheatAgentService(
    classifier: _classifier,
    segmenter: _segmenter,
    rag: _rag,
  );
  final _triage = TriageClassifier();
  final _scan = ValueNotifier<ScanService?>(null);
  final _loadError = ValueNotifier<String?>(null);
  final _diaryKey = GlobalKey<DiaryTabState>();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  Future<void> _loadModels() async {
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
        classify: _triage.classify,
        // 2000 px is the production operating point (Status.md): ~88 patches
        // instead of ~430 on a 12 MP photo.
        measureRust: (photo) => pipeline.run(photo, maxDim: 2000),
        store: store,
        locate: weather.getDeviceLocation,
        rules: rules,
      );
    } catch (e, st) {
      debugPrint('Model load failed: $e\n$st');
      if (mounted) _loadError.value = '$e';
    }
  }

  @override
  void dispose() {
    _triage.dispose();
    _classifier.dispose();
    _segmenter.dispose();
    _scan.value?.store.close();
    _scan.dispose();
    _loadError.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.appTitle),
        actions: [
          if (widget.locale != null)
            Tooltip(
              message: l.switchLanguageTooltip,
              child: TextButton(
                onPressed: widget.locale!.toggle,
                child: Text(l.switchLanguage, style: const TextStyle(fontSize: 16)),
              ),
            ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          ScanTab(service: _scan, loadError: _loadError),
          DiaryTab(key: _diaryKey, service: _scan),
          AgentTab(gemma: _gemma, rag: _rag, agent: _agent),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          setState(() => _index = i);
          // Sprays can be logged from a scan result, so reload when shown.
          if (i == 1) _diaryKey.currentState?.refresh();
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.grass), label: l.navScan),
          NavigationDestination(icon: const Icon(Icons.edit_calendar), label: l.navDiary),
          NavigationDestination(icon: const Icon(Icons.smart_toy), label: l.navAdvisor),
        ],
      ),
    );
  }
}
