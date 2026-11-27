import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../agent/wheat_agent_service.dart';
import '../../l10n/app_localizations.dart';
import '../../llm/gemma_service.dart';
import '../../rag/wheat_rag_service.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';

/// The farmer build's Advisor (UX audit 10.1–10.5): speak first, type if you
/// must; suggested questions; answers in the app's language; no model names.
/// The research build keeps its own test-bench AgentTab.
class FarmerAdvisorTab extends StatefulWidget {
  final GemmaService gemma;
  final WheatRagService rag;
  final WheatAgentService agent;

  /// What the app knows about this farm (sowing date, stage, variety, last
  /// spray, last scan), added to every question so the farmer never has to
  /// explain it. Null or empty adds nothing.
  final Future<String?> Function()? farmContext;

  /// Tests and screenshots only: start in the chat view without the model.
  @visibleForTesting
  final bool startReady;

  /// Tests and screenshots only: a conversation to show, as (from farmer, text).
  @visibleForTesting
  final List<(bool, String)> initialMessages;

  /// Tests and screenshots only: show the "working" line with this tool's label.
  @visibleForTesting
  final String? initialTool;

  const FarmerAdvisorTab({
    super.key,
    required this.gemma,
    required this.rag,
    required this.agent,
    this.farmContext,
    this.startReady = false,
    this.initialMessages = const [],
    this.initialTool,
  });

  @override
  State<FarmerAdvisorTab> createState() => FarmerAdvisorTabState();
}

enum _Phase { intro, downloading, preparing, ready, failed }

class _Message {
  final bool fromFarmer;
  final String text;
  final Uint8List? image;
  final Uint8List? overlay;
  _Message({required this.fromFarmer, required this.text, this.image, this.overlay});
}

class FarmerAdvisorTabState extends State<FarmerAdvisorTab> {
  late _Phase _phase = widget.startReady ? _Phase.ready : _Phase.intro;
  double? _downloadFraction;
  late final _messages = <_Message>[
    for (final (mine, text) in widget.initialMessages) _Message(fromFarmer: mine, text: text),
  ];

  /// A question asked before the advisor was ready: (shown text, hidden context).
  (String, String)? _queued;
  final _scroll = ScrollController();
  final _text = TextEditingController();
  final _speech = SpeechToText();
  final _picker = ImagePicker();
  bool _typing = false;
  bool _listening = false;
  late bool _waiting = widget.initialTool != null;
  late String? _toolStatus = widget.initialTool;
  Uint8List? _pendingImage;

  @override
  void dispose() {
    _scroll.dispose();
    _text.dispose();
    _speech.cancel();
    super.dispose();
  }

  Future<bool> _confirmDownload() async {
    if (await widget.gemma.isModelDownloaded()) return true;
    if (!mounted) return false;
    final l = AppLocalizations.of(context);
    final gb = (GemmaService.downloadBytes / 1e9).toStringAsFixed(1);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Symbols.download_rounded),
        // Isolate the size so "2.6 GB" stays in one piece inside Urdu.
        title: Text(l.advisorDownloadTitle('\u2066$gb GB\u2069')),
        content: Text(l.advisorDownloadBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.advisorDownloadConfirm)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _start() async {
    if (!await _confirmDownload()) return;
    setState(() => _phase = _Phase.downloading);
    try {
      await widget.gemma.ensureModelInstalled(onProgress: (p) {
        if (mounted) setState(() => _downloadFraction = p.totalBytes > 0 ? p.fraction : null);
      });
      if (mounted) setState(() => _phase = _Phase.preparing);
      await widget.rag.ensureReady();
      await widget.agent.ensureReady();
      if (mounted) setState(() => _phase = _Phase.ready);
      final q = _queued;
      if (q != null && mounted) {
        _queued = null;
        await ask(q.$1, extra: q.$2);
      }
    } catch (e) {
      debugPrint('Advisor failed to start: $e');
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  /// Asks about something on screen elsewhere (a scan result): [shown] goes in
  /// the farmer's bubble, [context] only to the model. Waits for the advisor
  /// if it is not ready yet.
  Future<void> askAbout(String shown, String context) async {
    if (_phase == _Phase.ready) return ask(shown, extra: context);
    setState(() => _queued = (shown, context));
  }

  /// Asks the agent. [text] is what the farmer said; the farm's details,
  /// [extra] and the language instruction go to the model only.
  Future<void> ask(String text, {Uint8List? image, String? extra}) async {
    if (text.trim().isEmpty && image == null) return;
    if (_phase != _Phase.ready || _waiting) return;
    final l = AppLocalizations.of(context);
    final urdu = Fasal.isUrdu(context);
    setState(() {
      _messages.add(_Message(fromFarmer: true, text: text.trim(), image: image));
      _waiting = true;
      _toolStatus = null;
      _pendingImage = null;
      _text.clear();
    });
    _toBottom();
    try {
      final farm = await _farmContext();
      final prompt = [
        if (farm.isNotEmpty) 'About this farmer\'s farm (from the app): $farm',
        if (extra != null && extra.isNotEmpty) extra,
        'The farmer asks: $text',
        urdu
            ? '(Answer in simple Urdu, in Urdu script, in a few short sentences.)'
            : '(Answer in simple English, in a few short sentences.)',
      ].join('\n\n');
      final result = await widget.agent.send(
        prompt,
        imageBytes: image,
        onToolCallStart: (name, _) {
          if (mounted) setState(() => _toolStatus = _toolLabel(l, name));
        },
      );
      if (!mounted) return;
      setState(() => _messages.add(_Message(fromFarmer: false, text: result.finalText.trim(), overlay: result.overlayImage)));
    } catch (e) {
      debugPrint('Advisor failed to answer: $e');
      if (mounted) setState(() => _messages.add(_Message(fromFarmer: false, text: l.scanFailedFriendly)));
    } finally {
      if (mounted) {
        setState(() {
          _waiting = false;
          _toolStatus = null;
        });
      }
      _toBottom();
    }
  }

  Future<String> _farmContext() async {
    try {
      return (await widget.farmContext?.call())?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  String _toolLabel(AppLocalizations l, String tool) => switch (tool) {
        'analyze_wheat_image' => l.toolPhoto,
        'search_wheat_knowledge' => l.toolKnowledge,
        'get_weather_info' => l.toolWeather,
        'web_search' => l.toolWeb,
        _ => l.thinking,
      };

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  Future<void> _listenStart() async {
    final l = AppLocalizations.of(context);
    final urdu = Fasal.isUrdu(context);
    final ok = await _speech.initialize(onError: (_) {
      if (mounted) setState(() => _listening = false);
    });
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.voiceUnavailable)));
        setState(() => _typing = true);
      }
      return;
    }
    setState(() {
      _listening = true;
      _text.clear();
    });
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: urdu ? 'ur_PK' : 'en_US',
        partialResults: true,
        cancelOnError: true,
      ),
      onResult: (r) {
        if (mounted) setState(() => _text.text = r.recognizedWords);
      },
    );
  }

  Future<void> _listenStop() async {
    await _speech.stop();
    if (!mounted) return;
    setState(() => _listening = false);
    // Give the recogniser a moment to deliver its final words.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted && _text.text.trim().isNotEmpty) await ask(_text.text, image: _pendingImage);
  }

  Future<void> _pickPhoto() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 2000, maxHeight: 2000);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (mounted) setState(() => _pendingImage = bytes);
  }

  @override
  Widget build(BuildContext context) => switch (_phase) {
        _Phase.ready => _chat(context),
        _ => _setup(context),
      };

  Widget _setup(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final busy = _phase == _Phase.downloading || _phase == _Phase.preparing;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
      const Center(
        child: DecoratedBox(
          decoration: ShapeDecoration(color: Fasal.secondaryContainer, shape: CookieBorder(lobes: 12, depth: 0.06)),
          child: SizedBox.square(
            dimension: 112,
            child: Icon(Symbols.forum_rounded, size: 52, fill: 1, color: Fasal.primary),
          ),
        ),
      ),
      const SizedBox(height: Space.l),
      Text(l.advisorIntroTitle, textAlign: TextAlign.center, style: t.headlineMedium),
      Text(l.advisorIntroBody,
          textAlign: TextAlign.center, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
      if (_queued != null) ...[
        const SizedBox(height: Space.xl),
        _Bubble(message: _Message(fromFarmer: true, text: _queued!.$1)),
        IconLine(icon: Symbols.schedule_rounded, color: Fasal.onSurfaceVariant, text: l.questionQueued),
      ],
      const SizedBox(height: Space.xxl),
      if (busy) ...[
        Text(_phase == _Phase.downloading ? l.advisorDownloading : l.advisorPreparing,
            textAlign: TextAlign.center, style: t.titleMedium),
        const SizedBox(height: 8),
        WavyProgress(value: _phase == _Phase.downloading ? _downloadFraction : null),
        if (_phase == _Phase.downloading && _downloadFraction != null)
          Center(child: Num('${(_downloadFraction! * 100).round()}%', size: 16)),
      ] else ...[
        if (_phase == _Phase.failed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IconLine(icon: Symbols.error_rounded, color: Fasal.error, text: l.advisorFailed),
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
          onPressed: _start,
          icon: Icon(_phase == _Phase.failed ? Symbols.refresh_rounded : Symbols.play_arrow_rounded, fill: 1),
          label: Text(_phase == _Phase.failed ? l.tryAgain : l.advisorStart),
        ),
      ],
    ]);
  }

  Widget _chat(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final suggestions = [
      (Symbols.sprinkler_rounded, Fasal.error, l.suggestMix),
      (Symbols.grain_rounded, Fasal.primary, l.suggestVariety),
      (Symbols.water_drop_rounded, Fasal.water, l.suggestWater),
      (Symbols.partly_cloudy_day_rounded, Fasal.tertiary, l.suggestWeather),
    ];
    return Column(children: [
      Expanded(
        child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), children: [
          Row(children: [
            const Icon(Symbols.wifi_off_rounded, size: 18),
            const SizedBox(width: 6),
            Flexible(child: Text(l.runsOnPhone, style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant))),
          ]),
          const SizedBox(height: Space.l),
          for (final m in _messages) _Bubble(message: m),
          if (_waiting)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                const LoadingCookie(size: 26, color: Fasal.secondaryContainer),
                const SizedBox(width: 10),
                Flexible(child: Text(_toolStatus ?? l.thinking, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant))),
              ]),
            ),
          if (_messages.isEmpty) ...[
            SectionTitle(icon: Symbols.lightbulb_rounded, text: l.youCanAsk),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (icon, color, q) in suggestions)
                ActionChip(
                  avatar: Icon(icon, size: 20, color: color),
                  label: Text(q, style: t.bodyLarge!.copyWith(height: 1.7)),
                  onPressed: () => ask(q),
                ),
            ]),
          ],
        ]),
      ),
      if (_pendingImage != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(_pendingImage!, width: 48, height: 48, fit: BoxFit.cover, cacheWidth: 144)),
            const SizedBox(width: 10),
            Expanded(child: Text(l.photoAttached, style: t.bodyMedium)),
            IconButton(
              tooltip: l.removePhoto,
              onPressed: () => setState(() => _pendingImage = null),
              icon: const Icon(Symbols.close_rounded),
            ),
          ]),
        ),
      if (_typing)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (v) => ask(v, image: _pendingImage),
                style: t.bodyLarge,
                decoration: InputDecoration(
                  hintText: l.typeHint,
                  filled: true,
                  fillColor: Fasal.surfaceContainer,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                ),
              ),
            ),
            IconButton.filled(
              tooltip: l.send,
              onPressed: _waiting ? null : () => ask(_text.text, image: _pendingImage),
              icon: const Icon(Symbols.send_rounded),
            ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton.filledTonal(
            tooltip: l.typeQuestion,
            style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
            onPressed: () => setState(() => _typing = !_typing),
            icon: const Icon(Symbols.keyboard_rounded),
          ),
          const SizedBox(width: 24),
          GestureDetector(
            onLongPressStart: _waiting ? null : (_) => _listenStart(),
            onLongPressEnd: _waiting ? null : (_) => _listenStop(),
            child: Semantics(
              button: true,
              label: l.holdToSpeak,
              child: AnimatedScale(
                scale: _listening ? 1.12 : 1,
                duration: const Duration(milliseconds: 150),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: _waiting ? Fasal.surfaceContainerHigh : (_listening ? Fasal.error : Fasal.primary),
                    shape: const CookieBorder(lobes: 12, depth: 0.06),
                  ),
                  child: SizedBox.square(
                    dimension: 104,
                    child: Icon(Symbols.mic_rounded, size: 46, fill: 1, opticalSize: 48,
                        color: _waiting ? Fasal.outline : Colors.white),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 24),
          IconButton.filledTonal(
            tooltip: l.askWithPhoto,
            style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
            onPressed: _waiting ? null : _pickPhoto,
            icon: const Icon(Symbols.add_photo_alternate_rounded),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(_listening ? l.listening : l.holdToSpeak,
            style: t.bodyLarge!.copyWith(color: _listening ? Fasal.error : Fasal.onSurfaceVariant)),
      ),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  final _Message message;
  const _Bubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final mine = message.fromFarmer;
    const big = Radius.circular(28), small = Radius.circular(8);
    return Align(
      // Like any messaging app: your own messages on the end side.
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: Space.s),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
        padding: const EdgeInsets.fromLTRB(Space.l + 2, Space.m, Space.l + 2, Space.m + 2),
        decoration: BoxDecoration(
          color: mine ? Fasal.primary : Fasal.surfaceContainer,
          borderRadius: BorderRadiusDirectional.only(
            topStart: big,
            topEnd: big,
            bottomStart: mine ? big : small,
            bottomEnd: mine ? small : big,
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (message.image != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(message.image!, height: 140, fit: BoxFit.cover, cacheWidth: 420),
              ),
            ),
          if (message.overlay != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(message.overlay!, height: 160, fit: BoxFit.cover, cacheWidth: 480),
              ),
            ),
          if (message.text.isNotEmpty)
            Text(message.text, style: t.bodyLarge!.copyWith(color: mine ? Colors.white : Fasal.onSurface)),
        ]),
      ),
    );
  }
}
