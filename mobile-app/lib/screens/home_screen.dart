import 'package:flutter/material.dart';

import '../agent/wheat_agent_service.dart';
import '../app/flavor.dart';
import '../llm/gemma_service.dart';
import '../rag/wheat_rag_service.dart';
import '../services/memory_monitor.dart';
import '../vision/classifier_models.dart';
import '../vision/rust_classifier.dart';
import '../vision/rust_mask_segmenter.dart';
import '../vision/segmentation_models.dart';
import 'agent_tab.dart';
import 'benchmark_tab.dart';
import 'chat_tab.dart';
import 'memory_detail_sheet.dart';
import 'vision_tab.dart';

/// Research-flavour home: every model switchable, plus Benchmark and the
/// RAM badge. The farmer flavour uses FarmerHomeScreen instead.
class HomeScreen extends StatefulWidget {
  final FlavorConfig config;
  const HomeScreen({super.key, this.config = FlavorConfig.research});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late ClassifierModelId _selectedClassifier = widget.config.classifier;
  late RustClassifier _classifier = createClassifier(_selectedClassifier);
  late SegmentationModelId _selectedModel = widget.config.segmenter;
  late RustMaskSegmenter _segmenter = createSegmenter(_selectedModel);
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
  // ValueNotifier (not a plain bool) because _ModelPickerButton reads this
  // directly to disable itself/show a spinner — a plain field mutated
  // outside setState() would leave that button showing whatever value was
  // true at the last actual rebuild (e.g. permanently "busy" from the
  // initState()-time load) instead of reacting live.
  final _visionModelsBusy = ValueNotifier<bool>(false);

  String _segmenterLabel(SegmentationModelId id) => '${segmentationModelInfo(id).displayName} Segmenter';
  String _classifierLabel(ClassifierModelId id) => '${classifierModelInfo(id).displayName} Classifier';

  // Tabs whose content needs the ViT+segmenter sessions resident: Vision
  // (manual pipeline test) and Agent (analyze_wheat_image tool). Gemma Chat
  // (RAG toggle only, no vision) doesn't need them, and Benchmark
  // specifically must NOT have them resident -- it measures components
  // against freshly-taken baselines, which anything already loaded would
  // inflate. Leaving 3 out of this set is what unloads them on the way in.
  static const _visionTabIndexes = {0, 2};

  @override
  void initState() {
    super.initState();
    _memory.start();
    _tabController = TabController(length: 4, vsync: this)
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
    if (_visionModelsLoaded.value || _visionModelsBusy.value) return;
    _visionModelsBusy.value = true;
    // Sequential, NOT Future.wait: MemoryMonitor.trackLoad attributes a
    // component's memory by sampling whole-process RSS immediately before
    // and after it loads, which is only meaningful if nothing else is
    // concurrently allocating during that window. Loading both in parallel
    // (the original code did this via Future.wait) let each one's native
    // ONNX session creation bleed into the other's measurement window,
    // making the "By component" breakdown's split between the two
    // essentially arbitrary, even though the combined total was still
    // roughly right.
    await _memory.trackLoad(_classifierLabel(_selectedClassifier), _classifier.load);
    await _memory.trackLoad(_segmenterLabel(_selectedModel), _segmenter.load);
    _visionModelsBusy.value = false;
    _visionModelsLoaded.value = true;
  }

  Future<void> _unloadVisionModels() async {
    if (!_visionModelsLoaded.value || _visionModelsBusy.value) return;
    _visionModelsBusy.value = true;
    await Future.wait([_classifier.dispose(), _segmenter.dispose()]);
    _memory.markUnloaded(_classifierLabel(_selectedClassifier));
    _memory.markUnloaded(_segmenterLabel(_selectedModel));
    _visionModelsBusy.value = false;
    _visionModelsLoaded.value = false;
  }

  // Mirrors _switchSegmentationModel exactly, for the classifier instead of
  // the segmenter. _agent.classifier is reassigned unconditionally so its
  // analyze_wheat_image tool always uses whatever's currently selected.
  Future<void> _switchClassifierModel(ClassifierModelId newId) async {
    if (newId == _selectedClassifier || _visionModelsBusy.value) return;
    final wasLoaded = _visionModelsLoaded.value;
    _visionModelsBusy.value = true;
    _visionModelsLoaded.value = false;

    if (wasLoaded) {
      await _classifier.dispose();
      _memory.markUnloaded(_classifierLabel(_selectedClassifier));
    }

    setState(() {
      _selectedClassifier = newId;
      _classifier = createClassifier(newId);
      _agent.classifier = _classifier;
    });

    if (wasLoaded) {
      await _memory.trackLoad(_classifierLabel(newId), _classifier.load);
    }
    _visionModelsBusy.value = false;
    _visionModelsLoaded.value = wasLoaded;
  }

  // Swaps out the active segmentation-model implementation. If the vision
  // sessions were loaded (Vision/Agent tab active), the old segmenter is
  // disposed and the new one loaded in its place so the switch is visible
  // immediately; otherwise it's left unloaded, same as any other model, and
  // picked up by the next _loadVisionModels() call. _agent.segmenter is
  // reassigned unconditionally so its analyze_wheat_image tool always uses
  // whatever's currently selected, even if the agent was already built.
  Future<void> _switchSegmentationModel(SegmentationModelId newId) async {
    if (newId == _selectedModel || _visionModelsBusy.value) return;
    final wasLoaded = _visionModelsLoaded.value;
    _visionModelsBusy.value = true;
    _visionModelsLoaded.value = false;

    if (wasLoaded) {
      await _segmenter.dispose();
      _memory.markUnloaded(_segmenterLabel(_selectedModel));
    }

    setState(() {
      _selectedModel = newId;
      _segmenter = createSegmenter(newId);
      _agent.segmenter = _segmenter;
    });

    if (wasLoaded) {
      await _memory.trackLoad(_segmenterLabel(newId), _segmenter.load);
    }
    _visionModelsBusy.value = false;
    _visionModelsLoaded.value = wasLoaded;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _classifier.dispose();
    _segmenter.dispose();
    _memory.dispose();
    _visionModelsLoaded.dispose();
    _visionModelsBusy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.config.appTitle),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: _visionModelsBusy,
            builder: (context, busy, _) => _ClassifierPickerButton(
              selected: _selectedClassifier,
              busy: busy,
              onSelected: _switchClassifierModel,
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _visionModelsBusy,
            builder: (context, busy, _) => _ModelPickerButton(
              selected: _selectedModel,
              busy: busy,
              onSelected: _switchSegmentationModel,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: _RamBadge(memory: _memory)),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.grass), text: 'Vision'),
            Tab(icon: Icon(Icons.chat_bubble_outline), text: 'Gemma Chat'),
            Tab(icon: Icon(Icons.smart_toy), text: 'Agent'),
            Tab(icon: Icon(Icons.speed), text: 'Benchmark'),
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
            selectedClassifier: _selectedClassifier,
            selectedModel: _selectedModel,
            modelsLoaded: _visionModelsLoaded,
          ),
          ChatTab(gemma: _gemma, rag: _rag, memory: _memory),
          AgentTab(gemma: _gemma, rag: _rag, agent: _agent),
          BenchmarkTab(visionModelsLoaded: _visionModelsLoaded, selectedClassifier: _selectedClassifier),
        ],
      ),
    );
  }
}

/// Lets the user pick which classifier (ViT-base, or the ViT-Tiny
/// replacement candidate -- lightweight-models/classification/RESULTS.md)
/// the pipeline and the agent's analyze_wheat_image tool use. Mirrors
/// _ModelPickerButton exactly; swapping triggers
/// HomeScreen._switchClassifierModel.
class _ClassifierPickerButton extends StatelessWidget {
  final ClassifierModelId selected;
  final bool busy;
  final ValueChanged<ClassifierModelId> onSelected;

  const _ClassifierPickerButton({required this.selected, required this.busy, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final info = classifierModelInfo(selected);
    return PopupMenuButton<ClassifierModelId>(
      enabled: !busy,
      onSelected: onSelected,
      tooltip: 'Classifier model',
      itemBuilder: (context) => classifierModels.map((m) {
        return PopupMenuItem<ClassifierModelId>(
          value: m.id,
          child: Row(
            children: [
              Icon(
                m.id == selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      '${m.paramsM.toStringAsFixed(2)}M params · F1 ${m.f1.toStringAsFixed(3)} (native, quantized)',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              const Icon(Icons.psychology, size: 18),
            const SizedBox(width: 6),
            Text(info.displayName, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// Lets the user pick which of the 5 evaluated segmentation candidates
/// (Status.md, "Lightweight Segmentation Candidates") the pipeline and the
/// agent's analyze_wheat_image tool use. Swapping models triggers
/// HomeScreen._switchSegmentationModel, which disposes the old ONNX
/// session and loads the new one if the vision sessions are currently
/// resident.
class _ModelPickerButton extends StatelessWidget {
  final SegmentationModelId selected;
  final bool busy;
  final ValueChanged<SegmentationModelId> onSelected;

  const _ModelPickerButton({required this.selected, required this.busy, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final info = segmentationModelInfo(selected);
    return PopupMenuButton<SegmentationModelId>(
      enabled: !busy,
      onSelected: onSelected,
      tooltip: 'Segmentation model',
      itemBuilder: (context) => segmentationModels.map((m) {
        return PopupMenuItem<SegmentationModelId>(
          value: m.id,
          child: Row(
            children: [
              Icon(
                m.id == selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      '${m.gflops.toStringAsFixed(2)} GFLOPs · F1 ${m.f1.toStringAsFixed(3)} · '
                      '${m.percentOfDcfmF1.toStringAsFixed(0)}% of DCFM',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              const Icon(Icons.tune, size: 18),
            const SizedBox(width: 6),
            Text(info.displayName, style: const TextStyle(fontSize: 13)),
          ],
        ),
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
