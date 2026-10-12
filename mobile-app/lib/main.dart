import 'package:flutter/material.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';

import 'screens/home_screen.dart';

void main() {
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

  runApp(const WheatAgentApp());
}

class WheatAgentApp extends StatelessWidget {
  const WheatAgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wheat Rust Agent',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green)),
      home: const HomeScreen(),
    );
  }
}
