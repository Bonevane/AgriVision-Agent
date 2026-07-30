import 'package:flutter/material.dart';

import '../agent/wheat_agent_service.dart';
import '../llm/gemma_service.dart';
import '../rag/wheat_rag_service.dart';
import '../services/memory_monitor.dart';
import '../vision/rust_classifier.dart';
import '../vision/rust_segmenter.dart';
import 'agent_tab.dart';
import 'chat_tab.dart';
import 'memory_detail_sheet.dart';
import 'vision_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  final _classifier = RustClassifier();
  final _segmenter = RustSegmenter();
  final _gemma = GemmaService();
  final _rag = WheatRagService();
  late final _agent = WheatAgentService(
    classifier: _classifier,
    segmenter: _segmenter,
    rag: _rag,
  );
  final _memory = MemoryMonitor();

  late final TabController _tabController;
  final _visionModelsLoaded = ValueNotifier<bool>(false);
  bool _visionModelsBusy = false;

  // Tabs whose content needs the ViT+DCFM sessions resident: Vision (manual
  // pipeline test) and Agent (analyze_wheat_image tool). Gemma Chat (RAG
  // toggle only, no vision) doesn't need them.
  static const _visionTabIndexes = {0, 2};

  @override
  void initState() {
    super.initState();
    _memory.start();
    _tabController = TabController(length: 3, vsync: this)
      ..addListener(_handleTabChange);
    // Vision is the initially-selected tab — load its models up front.
    _loadVisionModels();
  }

  void _handleTabChange() {
    if (_tabController.indexIsChanging) return;
    if (_visionTabIndexes.contains(_tabController.index)) {
      _loadVisionModels();
    } else {
      _unloadVisionModels();
    }
  }

  // Lazy-load/dispose the ~100MB+ ViT + DCFM sessions around Vision/Agent
  // tab visibility instead of keeping them resident for the app's whole
  // lifetime — they're only in memory while one of those tabs is active,
  // freeing that memory whenever you're on the Gemma Chat tab.
  Future<void> _loadVisionModels() async {
    if (_visionModelsLoaded.value || _visionModelsBusy) return;
    _visionModelsBusy = true;
    await Future.wait([
      _memory.trackLoad('ViT Classifier', _classifier.load),
      _memory.trackLoad('DCFM Segmenter', _segmenter.load),
    ]);
    _visionModelsBusy = false;
    _visionModelsLoaded.value = true;
  }

  Future<void> _unloadVisionModels() async {
    if (!_visionModelsLoaded.value || _visionModelsBusy) return;
    _visionModelsBusy = true;
    await Future.wait([_classifier.dispose(), _segmenter.dispose()]);
    _memory.markUnloaded('ViT Classifier');
    _memory.markUnloaded('DCFM Segmenter');
    _visionModelsBusy = false;
    _visionModelsLoaded.value = false;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _classifier.dispose();
    _segmenter.dispose();
    _memory.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wheat Rust Agent'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: _RamBadge(memory: _memory)),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.grass), text: 'Vision'),
            Tab(icon: Icon(Icons.chat_bubble_outline), text: 'Gemma Chat'),
            Tab(icon: Icon(Icons.smart_toy), text: 'Agent'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        // Swipe gestures update TabController.index without going through
        // animateTo(), so indexIsChanging (used by _handleTabChange to
        // detect a settled tab switch) doesn't behave the same way it does
        // for taps — it can fire load/dispose repeatedly mid-drag instead
        // of once on settle. Restricting switching to explicit tab taps
        // keeps the lazy-load/dispose transition clean and deterministic.
        physics: const NeverScrollableScrollPhysics(),
        children: [
          VisionTab(
            classifier: _classifier,
            segmenter: _segmenter,
            modelsLoaded: _visionModelsLoaded,
          ),
          ChatTab(gemma: _gemma, rag: _rag, memory: _memory),
          AgentTab(gemma: _gemma, rag: _rag, agent: _agent),
        ],
      ),
    );
  }
}

class _RamBadge extends StatelessWidget {
  final MemoryMonitor memory;
  const _RamBadge({required this.memory});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([memory.currentMb, memory.peakMb]),
      builder: (context, _) {
        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (_) => MemoryDetailSheet(memory: memory),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${memory.currentMb.value.toStringAsFixed(0)} MB',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text(
                  'peak ${memory.peakMb.value.toStringAsFixed(0)} MB',
                  style: const TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
