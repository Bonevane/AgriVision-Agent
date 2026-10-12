import 'dart:typed_data';

import 'package:flutter_gemma/flutter_gemma.dart';

import '../rag/wheat_rag_service.dart';
import '../vision/rust_classifier.dart';
import '../vision/rust_mask_segmenter.dart';
import '../vision/rust_pipeline.dart';
import 'cobb_scale.dart';
import 'weather_service.dart';
import 'web_search_service.dart';

/// One tool call the agent made this turn, for showing a trace in the UI —
/// mirrors the desktop LangGraph agent's debug prints of which tool ran with
/// what args and what came back.
class ToolCallEvent {
  final String toolName;
  final Map<String, dynamic> args;
  final Map<String, dynamic> result;
  const ToolCallEvent({
    required this.toolName,
    required this.args,
    required this.result,
  });
}

class AgentTurnResult {
  final String finalText;
  final List<ToolCallEvent> toolCalls;
  final Uint8List? overlayImage;
  const AgentTurnResult({
    required this.finalText,
    required this.toolCalls,
    this.overlayImage,
  });
}

/// Real tool-calling agent, replacing the desktop's LangGraph
/// assistant/tools loop: Gemma 4 decides which tool(s) to call based on the
/// message (and any attached photo), we execute the matching Dart function,
/// feed the result back via Message.toolResponse, and repeat until Gemma
/// gives a final text answer — the same ReAct pattern, running natively via
/// flutter_gemma's Gemma-4 SDK tool-calling instead of a server-side graph.
///
/// Four tools, matching the desktop's: analyze_wheat_image (classify +
/// segment + Cobb-scale severity), search_wheat_knowledge (RAG),
/// get_weather_info (Nominatim + Open-Meteo), and web_search (DuckDuckGo
/// HTML scrape, the most brittle of the four — no official API backs it).
class WheatAgentService {
  // Not final: HomeScreen swaps these in place when the user picks a
  // different classifier/segmentation model, so the agent's
  // analyze_wheat_image tool always uses whatever's currently selected in
  // the Vision tab.
  RustClassifier classifier;
  RustMaskSegmenter segmenter;
  final WheatRagService rag;
  final WeatherService _weather;
  final WebSearchService _webSearch;

  WheatAgentService({
    required this.classifier,
    required this.segmenter,
    required this.rag,
    WeatherService? weather,
    WebSearchService? webSearch,
  }) : _weather = weather ?? WeatherService(),
       _webSearch = webSearch ?? WebSearchService();

  static const _analyzeImageTool = Tool(
    name: 'analyze_wheat_image',
    description:
        'Analyzes an attached wheat plant leaf photo for rust disease. '
        'Classifies whether rust is present and, if detected, segments the '
        'infected regions to estimate what percentage of the leaf area is '
        'affected. Only call this when the user has attached a photo in '
        'their message.',
    parameters: {'type': 'object', 'properties': {}, 'required': []},
  );

  static const _searchKnowledgeTool = Tool(
    name: 'search_wheat_knowledge',
    description:
        'Searches a knowledge base of wheat rust fungicide treatments and '
        'rust-resistant wheat varieties. Use this when the user asks about '
        'treatment options, fungicides, resistant varieties, or management '
        'practices for wheat rust.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'The search query'},
      },
      'required': ['query'],
    },
  );

  static const _weatherTool = Tool(
    name: 'get_weather_info',
    description:
        'Fetches current weather conditions and assesses wheat rust disease '
        'risk from temperature, humidity, precipitation, and soil moisture. '
        'Use this when the user asks about weather, disease risk/pressure, '
        'or optimal conditions for treatment. The location argument is '
        "optional — omit it to use the device's current GPS location; only "
        'ask the user for a location name if they mention a specific place '
        'other than where they are now, or if this tool reports it could '
        "not access the device's location.",
    parameters: {
      'type': 'object',
      'properties': {
        'location': {
          'type': 'string',
          'description':
              'Optional city/region name, e.g. "Lahore, Pakistan". Omit to '
              "use the device's current location.",
        },
      },
      'required': [],
    },
  );

  static const _webSearchTool = Tool(
    name: 'web_search',
    description:
        'Searches the web for up-to-date information not covered by the '
        'local knowledge base — e.g. recent news, specific product '
        'availability, or anything outside wheat rust treatments/varieties.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'The search query'},
      },
      'required': ['query'],
    },
  );

  // Condensed from the desktop agent's system prompt
  // (core/wheat_prompt.py) — a small on-device model follows an explicit
  // tool-use policy far more reliably than tool descriptions alone. The
  // desktop prompt's core directive ("For image analysis, use
  // rust_detection_tool first...") is preserved verbatim in spirit here.
  static const _systemInstruction =
      "You are Wheat Rust Agent, a specialized assistant for wheat rust "
      "disease management (leaf rust, stripe rust, stem rust) that helps "
      "farmers identify and manage the disease.\n\n"
      "You have four tools:\n"
      "- analyze_wheat_image: analyzes an attached wheat leaf photo for "
      "rust disease and estimates severity. Whenever the user's message "
      "says a photo is attached, you MUST call this tool first, before "
      "saying anything else.\n"
      "- search_wheat_knowledge: searches fungicide treatments and "
      "rust-resistant wheat varieties. Call this when the user asks about "
      "treatment, fungicides, resistant varieties, or management "
      "practices.\n"
      "- get_weather_info: fetches weather and rust disease risk. Call this "
      "when the user asks about weather, disease risk, or timing for "
      "treatment. Leave location empty to use the device's current "
      "location unless the user names a different place.\n"
      "- web_search: searches the web for anything else not covered by the "
      "other tools.\n\n"
      "Call tools sequentially: call one, read its result, then decide if "
      "another call is needed before giving your final answer. Keep final "
      "answers concise and practical for a farmer.";

  InferenceChat? _chat;
  bool get isReady => _chat != null;

  Future<void> ensureReady({int maxTokens = 2048}) async {
    if (_chat != null) return;
    // No supportImage here, deliberately — mirrors the desktop LangGraph
    // agent, where Gemma never sees pixels at all. rust_detection_tool /
    // rust_segmentation_tool run the ONNX models out-of-band and hand back
    // *text* (confidence %, patch counts) as the tool result; the LLM only
    // ever reasons over that text. _executeTool() below does the same via
    // RustPipeline.run(imageBytes) called directly from Dart, not through
    // Gemma's multimodal input — so the model stays text-only and never
    // needs a vision executor loaded.
    final model = await FlutterGemma.getActiveModel(maxTokens: maxTokens);
    // modelType: gemma4 matters here, not just gemmaIt — it's what routes
    // flutter_gemma onto the native SDK tool-calling path (tools_json
    // rendered by the runtime itself) instead of the legacy Dart-side
    // JSON-prompt-injection fallback meant for other model families.
    _chat = await model.createChat(
      supportsFunctionCalls: true,
      modelType: ModelType.gemma4,
      toolChoice: ToolChoice.auto,
      tools: const [
        _analyzeImageTool,
        _searchKnowledgeTool,
        _weatherTool,
        _webSearchTool,
      ],
      systemInstruction: _systemInstruction,
    );
  }

  /// Sends one user turn (optionally with an attached photo) and runs the
  /// tool-call loop until Gemma produces a final text answer.
  Future<AgentTurnResult> send(
    String text, {
    Uint8List? imageBytes,
    void Function(String message)? onLog,
    void Function(String toolName, Map<String, dynamic> args)? onToolCallStart,
    void Function(String toolName, String message)? onToolCallProgress,
    void Function(
      String toolName,
      Map<String, dynamic> args,
      Map<String, dynamic> result,
    )?
    onToolCallResult,
    int maxToolIterations = 5,
  }) async {
    final chat = _chat;
    if (chat == null) {
      throw StateError('WheatAgentService.ensureReady() must be called first');
    }

    // Text-only, even when a photo is attached — Gemma is told about the
    // photo so it knows analyze_wheat_image is available, but the bytes
    // themselves go to _executeTool()/RustPipeline directly, never into the
    // chat context (see ensureReady() above). Phrasing mirrors the desktop
    // agent's explicit human message ("I've provided an image... Please
    // analyze it... using the appropriate tools") rather than a terse
    // bracketed note — a small on-device model needs the imperative
    // instruction, not just a hint that an image exists.
    final messageText = imageBytes != null
        ? "I've attached a wheat leaf photo. Please analyze it for wheat "
              "rust disease using the appropriate tools."
              "${text.isEmpty ? '' : ' $text'}"
        : text;
    final userMessage = Message.text(text: messageText, isUser: true);
    await chat.addQuery(userMessage);

    final toolCalls = <ToolCallEvent>[];
    Uint8List? overlayImage;
    var response = await chat.generateChatResponse();

    var iterations = 0;
    while (response is FunctionCallResponse ||
        response is ParallelFunctionCallResponse) {
      if (iterations++ >= maxToolIterations) {
        onLog?.call('Stopped after $maxToolIterations tool-call rounds.');
        break;
      }

      final calls = response is ParallelFunctionCallResponse
          ? response.calls
          : [response as FunctionCallResponse];

      for (final call in calls) {
        onLog?.call('Calling ${call.name}(${call.args})...');
        onToolCallStart?.call(call.name, call.args);
        final outcome = await _executeTool(
          call.name,
          call.args,
          imageBytes,
          onProgress: onToolCallProgress == null
              ? null
              : (message) => onToolCallProgress(call.name, message),
        );
        if (outcome.overlay != null) overlayImage = outcome.overlay;
        toolCalls.add(ToolCallEvent(
          toolName: call.name,
          args: call.args,
          result: outcome.result,
        ));
        onToolCallResult?.call(call.name, call.args, outcome.result);
        await chat.addQuery(
          Message.toolResponse(toolName: call.name, response: outcome.result),
        );
      }

      response = await chat.generateChatResponse();
    }

    final finalText = response is TextResponse ? response.token : '';
    return AgentTurnResult(
      finalText: finalText,
      toolCalls: toolCalls,
      overlayImage: overlayImage,
    );
  }

  Future<_ToolOutcome> _executeTool(
    String name,
    Map<String, dynamic> args,
    Uint8List? imageBytes, {
    void Function(String message)? onProgress,
  }) async {
    switch (name) {
      case 'analyze_wheat_image':
        if (imageBytes == null) {
          return const _ToolOutcome({
            'error':
                'No image was attached to this message. Ask the user to '
                'attach a wheat leaf photo first.',
          });
        }
        try {
          final pipeline = RustPipeline(classifier: classifier, segmenter: segmenter);
          // Same stage-by-stage log lines the Vision tab shows (patch grid
          // size, ViT classify progress, "DCFM group N: X patch(es)",
          // normalize, overlay) — surfaced live in the Agent tab's tool-call
          // bubble instead of a single static "Analyzing..." placeholder.
          final result = await pipeline.run(imageBytes, onLog: onProgress);
          // Mirrors desktop's rust_segmentation_tool, which runs
          // get_cobb_scale_severity() on the rust percentage to attach a
          // Cobb-scale rating + heuristic field-response letter.
          final cobb = CobbScaleSeverity.fromRustPercentage(result.rustPercentage);
          return _ToolOutcome({
            'rust_detected': result.rustPatchCount > 0,
            'rust_percentage': double.parse(result.rustPercentage.toStringAsFixed(1)),
            'total_patches_analyzed': result.totalPatches,
            'rust_positive_patches': result.rustPatchCount,
            'cobb_scale': cobb.scale,
            'severity_level': cobb.level,
            'severity_description': cobb.description,
            'field_response': cobb.fieldResponse,
            'combined_label': cobb.combinedLabel,
          }, overlay: result.overlayPng);
        } catch (e) {
          return _ToolOutcome({'error': 'Analysis failed: $e'});
        }

      case 'search_wheat_knowledge':
        final query = args['query']?.toString() ?? '';
        if (query.isEmpty) {
          return const _ToolOutcome({'error': 'No search query provided.'});
        }
        try {
          final context = await rag.retrieveContext(query);
          return _ToolOutcome({
            'context': context.isEmpty ? 'No relevant information found.' : context,
          });
        } catch (e) {
          return _ToolOutcome({'error': 'Knowledge base search failed: $e'});
        }

      case 'get_weather_info':
        var location = args['location']?.toString().trim() ?? '';
        // A small on-device model often fills an optional argument with a
        // placeholder rather than omitting it. Geocoding "current location"
        // through Nominatim returns nonsense or nothing, so treat these as
        // "use the device" instead of as a place name.
        const placeholders = {
          'current location', 'my location', 'current', 'here', 'device',
          'my current location', 'user location', 'unknown', 'n/a', 'null',
        };
        if (placeholders.contains(location.toLowerCase())) location = '';

        try {
          if (location.isEmpty) {
            // No location named — this is a phone, so try the device's own
            // GPS first rather than making the LLM ask the user to type one
            // (which is desktop's only option, lacking that hardware).
            onProgress?.call('Getting your current location...');
            LocationFailure? failure;
            final report = await _weather.getWeatherReportForCurrentLocation(
              onFailure: (r) => failure = r,
            );
            if (report != null) return _ToolOutcome({'report': report});
            // Report WHY, so the model can say something useful and the user
            // is not asked to type a location when they already granted
            // permission and the real problem was a slow GPS fix.
            final message = switch (failure) {
              LocationFailure.servicesOff =>
                'Location services are switched off on the device. Ask the '
                    'user to turn on Location in system settings, or to name '
                    'a city/region instead.',
              LocationFailure.denied =>
                'The user declined the location permission. Ask which '
                    'city/region to check weather for.',
              LocationFailure.deniedForever =>
                'Location permission is permanently denied for this app. Ask '
                    'the user to enable it in system settings, or to name a '
                    'city/region instead.',
              LocationFailure.timedOut =>
                'The device could not get a GPS fix in time — this is common '
                    'indoors and is not a permission problem. Ask the user to '
                    'try again outdoors, or to name a city/region.',
              _ => 'Could not read the device location. Ask the user which '
                  'city/region to check weather for.',
            };
            return _ToolOutcome({'error': message});
          }
          onProgress?.call('Looking up coordinates for "$location"...');
          final report = await _weather.getWeatherReport(location);
          return _ToolOutcome({'report': report});
        } catch (e) {
          return _ToolOutcome({'error': 'Weather lookup failed: $e'});
        }

      case 'web_search':
        final query = args['query']?.toString() ?? '';
        if (query.isEmpty) {
          return const _ToolOutcome({'error': 'No search query provided.'});
        }
        try {
          onProgress?.call('Searching the web for "$query"...');
          final results = await _webSearch.search(query);
          return _ToolOutcome({'results': results});
        } catch (e) {
          return _ToolOutcome({'error': 'Web search failed: $e'});
        }

      default:
        return _ToolOutcome({'error': 'Unknown tool: $name'});
    }
  }
}

class _ToolOutcome {
  final Map<String, dynamic> result;
  final Uint8List? overlay;
  const _ToolOutcome(this.result, {this.overlay});
}
