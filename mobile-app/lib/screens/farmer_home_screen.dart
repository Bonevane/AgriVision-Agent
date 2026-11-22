import 'package:flutter/material.dart';

import '../agent/wheat_agent_service.dart';
import '../app/flavor.dart';
import '../llm/gemma_service.dart';
import '../rag/wheat_rag_service.dart';
import '../vision/rust_classifier.dart';
import '../vision/rust_mask_segmenter.dart';
import '../vision/classifier_models.dart';
import '../vision/segmentation_models.dart';
import 'agent_tab.dart';
import 'vision_tab.dart';

/// Farmer-flavour home. A thin shell for now: Scan (the vision pipeline) and
/// Advisor (the agent), both on the one fixed model pair from FlavorConfig.
/// The scouting flow, history, logs and Urdu UI replace this screen.
///
/// The fixed pair is ~13 MB of ONNX sessions, so unlike HomeScreen it is
/// loaded once and kept resident instead of being swapped per tab.
class FarmerHomeScreen extends StatefulWidget {
  final FlavorConfig config;
  const FarmerHomeScreen({super.key, this.config = FlavorConfig.farmer});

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
  final _modelsLoaded = ValueNotifier<bool>(false);
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  Future<void> _loadModels() async {
    await _classifier.load();
    await _segmenter.load();
    if (mounted) _modelsLoaded.value = true;
  }

  @override
  void dispose() {
    _classifier.dispose();
    _segmenter.dispose();
    _modelsLoaded.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.config.appTitle)),
      body: IndexedStack(
        index: _index,
        children: [
          VisionTab(
            classifier: _classifier,
            segmenter: _segmenter,
            selectedClassifier: widget.config.classifier,
            selectedModel: widget.config.segmenter,
            modelsLoaded: _modelsLoaded,
          ),
          AgentTab(gemma: _gemma, rag: _rag, agent: _agent),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.grass), label: 'Scan'),
          NavigationDestination(icon: Icon(Icons.smart_toy), label: 'Advisor'),
        ],
      ),
    );
  }
}
