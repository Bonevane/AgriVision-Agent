import 'package:flutter/material.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';

import '../screens/farmer_home_screen.dart';
import '../screens/home_screen.dart';
import 'flavor.dart';

/// Shared startup for both flavours.
void bootstrap(FlavorConfig config) {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterGemma.initialize(
    inferenceEngines: const [LiteRtLmEngine()],
    // No embeddingBackends: embeddings run on MiniLM via onnxruntime
    // (see rag/minilm_embedder.dart). flutter_gemma's LiteRT embedder is
    // SentencePiece-only with Gemma token ids hardcoded, so a WordPiece model
    // cannot load through it -- and EmbeddingGemma would need a gated download
    // with an HF token baked into the binary.
    //
    // WheatRagService drives its own QdrantVectorStore so it can declare the
    // FilterSchema the region gate depends on.
    vectorStore: QdrantVectorStore(),
  );

  runApp(AgriVisionApp(config: config));
}

class AgriVisionApp extends StatelessWidget {
  final FlavorConfig config;
  const AgriVisionApp({super.key, required this.config});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: config.appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green)),
      home: switch (config.flavor) {
        AppFlavor.research => HomeScreen(config: config),
        AppFlavor.farmer => FarmerHomeScreen(config: config),
      },
    );
  }
}
