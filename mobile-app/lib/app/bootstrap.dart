import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';

import '../screens/farmer/onboarding.dart';
import '../screens/farmer_home_screen.dart';
import '../screens/home_screen.dart';
import '../l10n/app_localizations.dart';
import '../ui/fasal_theme.dart';
import '../rules/weather_sync.dart';
import 'flavor.dart';
import 'locale_controller.dart';

/// Shared startup for both flavours.
Future<void> bootstrap(FlavorConfig config) async {
  WidgetsFlutterBinding.ensureInitialized();

  await FlutterGemma.initialize(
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

  // Farmers get Urdu by default; the research bench stays in English.
  final locale = await LocaleController.load(
    fallback: config.flavor == AppFlavor.farmer ? const Locale('ur') : const Locale('en'),
  );
  runApp(AgriVisionApp(config: config, locale: locale));
  // After the first frame is queued: saved weather keeps rust risk and the
  // forecast working offline (lib/rules/weather_cache.dart).
  if (config.flavor == AppFlavor.farmer) unawaited(scheduleWeatherSync());
}

class AgriVisionApp extends StatelessWidget {
  final FlavorConfig config;
  final LocaleController locale;
  const AgriVisionApp({super.key, required this.config, required this.locale});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: locale,
      builder: (context, l, _) => MaterialApp(
        title: config.appTitle,
        debugShowCheckedModeBanner: false,
        // Farmer build: the Fasal design system (lib/ui/). Research keeps the plain bench theme.
        theme: config.flavor == AppFlavor.farmer
            ? fasalTheme(l)
            : ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green)),
        // Urdu switches the whole app to right-to-left through these delegates.
        locale: l,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: switch (config.flavor) {
          AppFlavor.research => HomeScreen(config: config),
          AppFlavor.farmer => OnboardingGate(locale: locale, child: FarmerHomeScreen(config: config, locale: locale)),
        },
      ),
    );
  }
}
