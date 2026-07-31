import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image_picker/image_picker.dart';

import '../vision/rust_classifier.dart';
import '../vision/rust_mask_segmenter.dart';
import '../vision/rust_pipeline.dart';
import '../vision/segmentation_models.dart';

class VisionTab extends StatefulWidget {
  final RustClassifier classifier;
  final RustMaskSegmenter segmenter;
  final SegmentationModelId selectedModel;
  final ValueListenable<bool> modelsLoaded;

  const VisionTab({
    super.key,
    required this.classifier,
    required this.segmenter,
    required this.selectedModel,
    required this.modelsLoaded,
  });

  @override
  State<VisionTab> createState() => _VisionTabState();
}

class _VisionTabState extends State<VisionTab> {
  static const _samplePath = 'assets/samples/wheat2.jpg';

  final _picker = ImagePicker();
  final _logs = <String>[];
  final _scrollController = ScrollController();

  bool _running = false;
  RustPipelineResult? _result;

  void _log(String message) {
    debugPrint('[VisionPipeline] $message');
    setState(() => _logs.add(message));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _runOnSample() async {
    final bytes = await rootBundle.load(_samplePath);
    await _runPipeline(bytes.buffer.asUint8List());
  }

  Future<void> _runOnGalleryImage() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    await _runPipeline(await picked.readAsBytes());
  }

  Future<void> _runPipeline(Uint8List bytes) async {
    setState(() {
      _running = true;
      _result = null;
      _logs.clear();
    });
    try {
      final pipeline = RustPipeline(
        classifier: widget.classifier,
        segmenter: widget.segmenter,
      );
      final result = await pipeline.run(bytes, onLog: _log);
      setState(() => _result = result);
    } catch (e, st) {
      _log('ERROR: $e');
      debugPrint('$st');
    } finally {
      setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: widget.modelsLoaded,
            builder: (context, modelsLoaded, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!modelsLoaded && !_running)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Loading ViT + ${segmentationModelInfo(widget.selectedModel).displayName} sessions...',
                          ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: modelsLoaded && !_running ? _runOnSample : null,
                          icon: const Icon(Icons.image),
                          label: const Text('Run on wheat2.jpg'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: modelsLoaded && !_running ? _runOnGalleryImage : null,
                          icon: const Icon(Icons.photo_library),
                          label: const Text('Pick from gallery'),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          if (_running) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Expanded(
            flex: 2,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ListView.builder(
                controller: _scrollController,
                itemCount: _logs.length,
                itemBuilder: (context, i) => Text(
                  _logs[i],
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
          if (_result != null) ...[
            const SizedBox(height: 12),
            Text(
              '${segmentationModelInfo(widget.selectedModel).displayName}: '
              '${_result!.rustPatchCount}/${_result!.totalPatches} patches rust '
              '(${_result!.rustPercentage.toStringAsFixed(1)}%), '
              '${_result!.groupCount} batch(es)',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(_result!.overlayPng, fit: BoxFit.contain),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
