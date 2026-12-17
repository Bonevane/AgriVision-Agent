import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_symbols_icons/symbols.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../advisor/advisor.dart';
import '../../advisor/chat_store.dart';
import '../../advisor/model.dart';
import '../../advisor/tools.dart';
import '../../agent/weather_service.dart';
import '../../l10n/app_localizations.dart';
import '../../llm/gemma_service.dart';
import '../../rag/wheat_rag_service.dart';
import '../../rules/rust_rules.dart';
import '../../rules/rust_weather.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';
import '../../ui/listen_button.dart';

/// The farmer build's Advisor (UX audit 10.1–10.5): speak first, type if you
/// must; suggested questions; answers in the app's language; no model names.
///
/// The conversation runs on [Advisor] (lib/advisor/): this screen only shows
/// its steps live (which tool is running), the answer with its cards and
/// sources, a warning on any amount the app did not give, and lets the farmer
/// stop, retry or start over. The research build keeps its own AgentTab.
class FarmerAdvisorTab extends StatefulWidget {
  final GemmaService gemma;
  final WheatRagService rag;

  /// The farm's stores and rules; null until the home screen has loaded them.
  final ValueListenable<AdvisorContext?> context;

  /// Tests and screenshots: a ready-made Advisor (e.g. on a scripted model).
  @visibleForTesting
  final Advisor? advisor;

  /// Tests and screenshots only: start in the chat view without the model.
  @visibleForTesting
  final bool startReady;

  /// Tests and screenshots only: a conversation to show, as (from farmer, text).
  @visibleForTesting
  final List<(bool, String)> initialMessages;

  /// Tests and screenshots only: show this tool (e.g. 'get_weather') running.
  @visibleForTesting
  final String? initialTool;

  const FarmerAdvisorTab({
    super.key,
    required this.gemma,
    required this.rag,
    required this.context,
    this.advisor,
    this.startReady = false,
    this.initialMessages = const [],
    this.initialTool,
  });

  @override
  State<FarmerAdvisorTab> createState() => FarmerAdvisorTabState();
}

enum _Phase { intro, downloading, preparing, ready, failed }

class FarmerAdvisorTabState extends State<FarmerAdvisorTab> {
  late _Phase _phase = widget.startReady ? _Phase.ready : _Phase.intro;
  double? _downloadFraction;
  late final _messages = <ChatMessage>[
    for (final (mine, text) in widget.initialMessages)
      mine ? ChatMessage.farmer(text) : ChatMessage.advisor(answer: AdvisorAnswer(text: text)),
    if (widget.initialTool != null) ChatMessage.advisor()..steps.add(ChatStep(widget.initialTool!)),
  ];

  /// A question asked before the advisor was ready: (shown text, hidden context).
  (String, String)? _queued;
  final _scroll = ScrollController();
  final _text = TextEditingController();
  final _speech = SpeechToText();
  final _picker = ImagePicker();
  bool _typing = false;

  /// Voice: tap the mic to start, tap again (or pause) to stop, then send,
  /// edit or discard what was heard. Replaces hold-to-talk, which cut off the
  /// first words and sent half-heard questions (Zain's test, 15 Dec 2026).
  _Voice _voice = _Voice.idle;
  bool _speechReady = false;
  double _level = 0;
  bool get _listening => _voice == _Voice.listening;
  Uint8List? _pendingImage;
  Advisor? _advisor;

  /// The saved conversation on screen; null until its first question is saved.
  String? _chatId;

  /// The Advisor does not yet remember the conversation on screen (one
  /// reopened from the saved list): restore it before the next question.
  bool _advisorBehind = false;

  /// Saved conversations, newest first, for "Past conversations".
  List<ChatSummary> _saved = const [];

  ChatStore? get _chats => widget.context.value?.scans?.chats;

  bool get _waiting => _messages.any((m) => m.working);

  @override
  void dispose() {
    _scroll.dispose();
    _text.dispose();
    _speech.cancel();
    _advisor?.stop();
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
        // Isolate the size so "1.1 GB" stays in one piece inside Urdu.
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

  /// Opening the tab starts the advisor when it is already on the phone; a
  /// first download still waits for the farmer to agree to it.
  Future<void> startIfReady() async {
    if (_phase != _Phase.intro) return;
    if (!await widget.gemma.isModelDownloaded()) return;
    if (mounted && _phase == _Phase.intro) await _start();
  }

  Future<void> _start() async {
    final have = await widget.gemma.isModelDownloaded();
    if (!have && !await _confirmDownload()) return;
    if (!mounted) return;
    setState(() => _phase = have ? _Phase.preparing : _Phase.downloading);
    try {
      await widget.gemma.ensureModelInstalled(onProgress: (p) {
        if (mounted) setState(() => _downloadFraction = p.totalBytes > 0 ? p.fraction : null);
      });
      if (mounted) setState(() => _phase = _Phase.preparing);
      await widget.rag.ensureReady();
      final q = _queued;
      // Back where the farmer left off, unless a scan question starts a new one.
      if (q == null) await openLatest();
      if (mounted) setState(() => _phase = _Phase.ready);
      if (q != null && mounted) {
        _queued = null;
        await ask(q.$1, extra: q.$2);
      }
    } catch (e) {
      debugPrint('Advisor failed to start: $e');
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  Advisor? _ensureAdvisor() {
    if (_advisor != null) return _advisor;
    if (widget.advisor != null) return _advisor = widget.advisor;
    final c = widget.context.value;
    if (c == null) return null;
    return _advisor = Advisor(model: const GemmaModel(), tools: advisorTools(), context: c);
  }

  /// Asks about something on screen elsewhere (a scan result): [shown] goes in
  /// the farmer's bubble, [context] only to the model. Waits for the advisor
  /// if it is not ready yet.
  Future<void> askAbout(String shown, String context) async {
    if (_phase == _Phase.ready) return ask(shown, extra: context);
    setState(() => _queued = (shown, context));
  }

  /// Asks the Advisor and shows its steps and answer as they come.
  Future<void> ask(String text, {Uint8List? image, String? extra}) async {
    if (text.trim().isEmpty && image == null) return;
    if (_phase != _Phase.ready || _waiting) return;
    final urdu = Fasal.isUrdu(context);
    final before = ChatStore.exchanges(_messages);
    final reply = ChatMessage.advisor(asked: (text, image, extra));
    setState(() {
      _messages
        ..add(ChatMessage.farmer(text.trim(), image: image))
        ..add(reply);
      _pendingImage = null;
      _text.clear();
    });
    _toBottom();

    final advisor = _ensureAdvisor();
    if (advisor == null) {
      setState(() => reply.failure = AdvisorFailure.model);
      return;
    }
    if (_advisorBehind) {
      await advisor.restore(before);
      _advisorBehind = false;
    }
    await _save();
    await for (final e in advisor.ask(text, urdu: urdu, photo: image, extra: extra)) {
      if (!mounted) return;
      setState(() {
        switch (e) {
          case StepStarted(:final tool):
            reply.steps.add(ChatStep(tool));
          case StepDone(:final tool, :final result):
            final step = reply.steps.lastWhere((s) => s.tool == tool && !s.done, orElse: () => ChatStep(tool));
            step
              ..done = true
              ..failed = result.failed
              ..needsLocation = tool == 'get_weather' && '${result.payload['error'] ?? ''}'.contains('location');
          case AnswerReady(:final answer):
            reply.answer = answer;
          case AdvisorFailed(:final reason):
            reply.failure = reason;
        }
      });
      _toBottom();
    }
    // A stream that ended without either (should not happen): never leave a spinner.
    if (mounted && reply.working) setState(() => reply.failure = AdvisorFailure.model);
    await _save();
  }

  /// Saves the conversation on screen (finished replies only).
  Future<void> _save() async {
    final chats = _chats;
    if (chats == null || _messages.isEmpty) return;
    try {
      _chatId = await chats.save(_chatId, _messages);
      final saved = await chats.list();
      if (mounted) setState(() => _saved = saved);
    } catch (e) {
      debugPrint('Advisor: could not save the conversation: $e');
    }
  }

  /// Reopens the newest saved conversation if the screen is empty.
  Future<void> openLatest() async {
    final chats = _chats;
    if (chats == null) return;
    try {
      _saved = await chats.list();
      if (_saved.isNotEmpty && _messages.isEmpty) await _open(_saved.first.id);
    } catch (e) {
      debugPrint('Advisor: could not load saved conversations: $e');
    }
  }

  Future<void> _open(String id) async {
    final chats = _chats, rules = widget.context.value?.rules;
    if (chats == null || rules == null || _waiting) return;
    final messages = await chats.load(id, rules);
    if (!mounted) return;
    setState(() {
      _messages
        ..clear()
        ..addAll(messages);
      _chatId = id;
      _advisorBehind = true;
    });
    _toBottom();
  }

  Future<void> _showPast() async {
    final chats = _chats;
    if (chats == null) return;
    _saved = await chats.list();
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final t = Theme.of(sheet).textTheme;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * 0.75),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(l.pastConversations, style: t.titleLarge),
              ),
              if (_saved.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  child: Text(l.noPastConversations, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
                ),
              Flexible(
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
                  for (final c in _saved)
                    ListTile(
                      selected: c.id == _chatId,
                      leading: const Icon(Symbols.forum_rounded),
                      title: Text(c.title.isEmpty ? l.photoAttached : c.title,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyLarge),
                      subtitle: Text(DateFormat.yMMMd(locale).add_jm().format(c.updatedAt)),
                      onTap: () {
                        Navigator.pop(sheet);
                        _open(c.id);
                      },
                      trailing: IconButton(
                        tooltip: l.delete,
                        icon: const Icon(Symbols.delete_rounded),
                        onPressed: () async {
                          if (!await _confirmDelete()) return;
                          await chats.delete(c.id);
                          if (c.id == _chatId) await _newConversation();
                          final saved = await chats.list();
                          if (mounted) setState(() => _saved = saved);
                          setSheet(() {});
                        },
                      ),
                    ),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }

  Future<bool> _confirmDelete() async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Symbols.delete_rounded),
        title: Text(l.deleteConversationTitle),
        content: Text(l.deleteConversationBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.delete)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _retry(ChatMessage failed) async {
    final asked = failed.asked;
    if (asked == null) return;
    final i = _messages.indexOf(failed);
    setState(() {
      _messages.removeAt(i);
      if (i > 0 && _messages[i - 1].fromFarmer) _messages.removeAt(i - 1);
    });
    await ask(asked.$1, image: asked.$2, extra: asked.$3);
  }

  /// Starts a fresh conversation; the one on screen stays in the saved list.
  Future<void> _newConversation() async {
    await _advisor?.reset();
    _chatId = null;
    _advisorBehind = false;
    if (mounted) setState(_messages.clear);
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  String _voiceLabel(AppLocalizations l) => switch (_voice) {
        _Voice.idle => l.tapToSpeak,
        _Voice.listening => l.tapToStop,
        _Voice.review => l.voiceCheck,
      };

  Future<void> _voiceTap() async {
    switch (_voice) {
      case _Voice.idle:
        await _listenStart();
      case _Voice.listening:
        await _listenStop();
      case _Voice.review:
        await _voiceSend();
    }
  }

  Future<void> _listenStart() async {
    final l = AppLocalizations.of(context);
    final urdu = Fasal.isUrdu(context);
    if (!_speechReady) {
      _speechReady = await _speech.initialize(
        onError: (e) {
          if (!mounted) return;
          // Android's recogniser needs a connection unless an offline voice
          // pack is installed; offline it failed silently (Zain's test).
          final net = e.errorMsg.contains('network') || e.errorMsg.contains('server');
          final heard = _text.text.trim().isNotEmpty;
          setState(() => _voice = heard ? _Voice.review : _Voice.idle);
          if (net) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).voiceNeedsInternet)));
            setState(() => _typing = true);
          } else if (!heard) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).voiceNothingHeard)));
          }
        },
        onStatus: (status) {
          // The recogniser stops by itself after a pause: keep what was heard for review.
          if (!mounted || _voice != _Voice.listening) return;
          if (status == SpeechToText.doneStatus || status == SpeechToText.notListeningStatus) {
            setState(() => _voice = _text.text.trim().isEmpty ? _Voice.idle : _Voice.review);
          }
        },
      );
    }
    if (!_speechReady) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.voiceUnavailable)));
        setState(() => _typing = true);
      }
      return;
    }
    setState(() {
      _voice = _Voice.listening;
      _level = 0;
      _text.clear();
    });
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: urdu ? 'ur_PK' : 'en_US',
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
      ),
      onSoundLevelChange: (v) {
        if (mounted && _listening) setState(() => _level = ((v + 2) / 12).clamp(0.0, 1.0));
      },
      onResult: (r) {
        if (mounted) setState(() => _text.text = r.recognizedWords);
      },
    );
  }

  /// Stop listening and let the farmer check what was heard.
  Future<void> _listenStop() async {
    await _speech.stop();
    // Give the recogniser a moment to deliver its final words.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    setState(() => _voice = _text.text.trim().isEmpty ? _Voice.idle : _Voice.review);
  }

  Future<void> _voiceSend() async {
    if (_listening) await _listenStop();
    if (!mounted) return;
    final q = _text.text;
    setState(() => _voice = _Voice.idle);
    if (q.trim().isNotEmpty) await ask(q, image: _pendingImage);
  }

  Future<void> _voiceDiscard() async {
    await _speech.cancel();
    if (!mounted) return;
    setState(() {
      _voice = _Voice.idle;
      _text.clear();
    });
  }

  /// Put what was heard in the text box to fix a word before sending.
  Future<void> _voiceEdit() async {
    if (_listening) await _listenStop();
    if (!mounted) return;
    setState(() {
      _voice = _Voice.idle;
      _typing = true;
    });
  }

  /// Weather failed for want of location: ask for it (or open the setting
  /// Android needs), then ask the same question again. Zain's test found the
  /// app asked for location only once, at the start.
  Future<void> _allowLocation(ChatMessage m) async {
    final loc = await WeatherService().askForLocation();
    final q = m.asked;
    if (loc != null && q != null && mounted) await ask(q.$1, image: q.$2, extra: q.$3);
  }

  /// Camera or gallery, as on the home screen.
  Future<void> _pickPhoto() async {
    final l = AppLocalizations.of(context);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Symbols.photo_camera_rounded),
            title: Text(l.takePhoto),
            onTap: () => Navigator.pop(c, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Symbols.photo_library_rounded),
            title: Text(l.fromGallery),
            onTap: () => Navigator.pop(c, ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    final picked = await _picker.pickImage(source: source, maxWidth: 2000, maxHeight: 2000);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (mounted) setState(() => _pendingImage = bytes);
  }

  @override
  Widget build(BuildContext context) => switch (_phase) {
        _Phase.ready => _chat(context),
        _ => _setup(context),
      };

  /// Loading: everything centred on the screen, with light-hearted lines
  /// taking turns while the model gets ready.
  Widget _loading(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final downloading = _phase == _Phase.downloading;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const LoadingCookie(size: 72, color: Fasal.secondaryContainer),
          const SizedBox(height: Space.xl),
          SizedBox(
            height: 64,
            child: Center(
              child: downloading
                  ? Text(l.advisorDownloading, textAlign: TextAlign.center, style: t.titleLarge)
                  : RotatingText(l.advisorPreparingLines, textAlign: TextAlign.center, style: t.titleLarge),
            ),
          ),
          const SizedBox(height: Space.m),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: WavyProgress(value: downloading ? _downloadFraction : null),
          ),
          if (downloading && _downloadFraction != null) ...[
            const SizedBox(height: Space.s),
            Num('${(_downloadFraction! * 100).round()}%', size: 16),
          ],
          if (_queued != null) ...[
            const SizedBox(height: Space.xl),
            _FarmerBubble(message: ChatMessage.farmer(_queued!.$1)),
            IconLine(icon: Symbols.schedule_rounded, color: Fasal.onSurfaceVariant, text: l.questionQueued),
          ],
        ]),
      ),
    );
  }

  Widget _setup(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final busy = _phase == _Phase.downloading || _phase == _Phase.preparing;
    if (busy) return _loading(context);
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
        _FarmerBubble(message: ChatMessage.farmer(_queued!.$1)),
        IconLine(icon: Symbols.schedule_rounded, color: Fasal.onSurfaceVariant, text: l.questionQueued),
      ],
      const SizedBox(height: Space.xxl),
      ...[
        if (_phase == _Phase.failed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.m),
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
    final waiting = _waiting;
    final suggestions = [
      (Symbols.sprinkler_rounded, Fasal.error, l.suggestMix),
      (Symbols.grain_rounded, Fasal.primary, l.suggestVariety),
      (Symbols.water_drop_rounded, Fasal.water, l.suggestWater),
      (Symbols.partly_cloudy_day_rounded, Fasal.tertiary, l.suggestWeather),
    ];
    return Column(children: [
      Expanded(
        child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Space.m,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Symbols.wifi_off_rounded, size: 18),
                const SizedBox(width: 6),
                Flexible(child: Text(l.runsOnPhone, style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant))),
              ]),
              Wrap(spacing: Space.xs, children: [
                if (_saved.isNotEmpty)
                  TextButton.icon(
                    onPressed: waiting ? null : _showPast,
                    icon: const Icon(Symbols.history_rounded, size: 20),
                    label: Text(l.pastConversations),
                  ),
                if (_messages.isNotEmpty)
                  TextButton.icon(
                    onPressed: waiting ? null : _newConversation,
                    icon: const Icon(Symbols.add_comment_rounded, size: 20),
                    label: Text(l.newConversation),
                  ),
              ]),
            ],
          ),
          const SizedBox(height: Space.l),
          for (final m in _messages)
            m.fromFarmer
                ? _FarmerBubble(message: m)
                : _AdvisorBubble(message: m, onRetry: () => _retry(m), onAllowLocation: () => _allowLocation(m)),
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
              onPressed: waiting ? null : () => ask(_text.text, image: _pendingImage),
              icon: const Icon(Symbols.send_rounded),
            ),
          ]),
        ),
      if (_voice != _Voice.idle)
        _VoicePanel(
          text: _text.text,
          listening: _listening,
          onDiscard: _voiceDiscard,
          onEdit: _voiceEdit,
          onSend: _voiceSend,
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
          // While answering, the big button stops the answer instead.
          waiting
              ? Semantics(
                  button: true,
                  label: l.stopListening,
                  child: GestureDetector(
                    onTap: () => _advisor?.stop(),
                    child: const DecoratedBox(
                      decoration: ShapeDecoration(color: Fasal.error, shape: CookieBorder(lobes: 12, depth: 0.06)),
                      child: SizedBox.square(
                        dimension: 104,
                        child: Icon(Symbols.stop_rounded, size: 46, fill: 1, opticalSize: 48, color: Colors.white),
                      ),
                    ),
                  ),
                )
              : GestureDetector(
                  onTap: _voiceTap,
                  child: Semantics(
                    button: true,
                    label: _voiceLabel(l),
                    child: AnimatedScale(
                      // Breathes with the voice while listening.
                      scale: _listening ? 1.04 + 0.12 * _level : 1,
                      duration: const Duration(milliseconds: 120),
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: _listening ? Fasal.error : Fasal.primary,
                          shape: const CookieBorder(lobes: 12, depth: 0.06),
                        ),
                        child: SizedBox.square(
                          dimension: 104,
                          child: Icon(
                              switch (_voice) {
                                _Voice.idle => Symbols.mic_rounded,
                                _Voice.listening => Symbols.stop_rounded,
                                _Voice.review => Symbols.send_rounded,
                              },
                              size: 46,
                              fill: 1,
                              opticalSize: 48,
                              color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
          const SizedBox(width: 24),
          IconButton.filledTonal(
            tooltip: l.askWithPhoto,
            style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
            onPressed: waiting ? null : _pickPhoto,
            icon: const Icon(Symbols.add_photo_alternate_rounded),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        // The button above already says this to a screen reader.
        child: ExcludeSemantics(
          child: Text(
            waiting ? l.stopListening : _voiceLabel(l),
            style: t.bodyLarge!.copyWith(color: _listening || waiting ? Fasal.error : Fasal.onSurfaceVariant),
          ),
        ),
      ),
    ]);
  }
}

const _big = Radius.circular(28), _small = Radius.circular(8);

enum _Voice { idle, listening, review }

/// What the microphone heard, with discard, edit and send.
class _VoicePanel extends StatelessWidget {
  final String text;
  final bool listening;
  final VoidCallback onDiscard, onEdit, onSend;
  const _VoicePanel({required this.text, required this.listening, required this.onDiscard, required this.onEdit, required this.onSend});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final empty = text.trim().isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(color: Fasal.surfaceContainer, borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(
              empty ? l.listening : text,
              style: t.bodyLarge!.copyWith(color: empty ? Fasal.onSurfaceVariant : Fasal.onSurface),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: Space.s),
            Row(children: [
              TextButton.icon(onPressed: onDiscard, icon: const Icon(Symbols.close_rounded), label: Text(l.voiceDiscard)),
              const Spacer(),
              TextButton.icon(onPressed: empty ? null : onEdit, icon: const Icon(Symbols.edit_rounded), label: Text(l.voiceEdit)),
              const SizedBox(width: Space.xs),
              FilledButton.icon(onPressed: empty ? null : onSend, icon: const Icon(Symbols.send_rounded), label: Text(l.send)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _FarmerBubble extends StatelessWidget {
  final ChatMessage message;
  const _FarmerBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Align(
      // Like any messaging app: your own messages on the end side.
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: Space.s),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
        padding: const EdgeInsets.fromLTRB(Space.l + 2, Space.m, Space.l + 2, Space.m + 2),
        decoration: const BoxDecoration(
          color: Fasal.primary,
          borderRadius: BorderRadiusDirectional.only(topStart: _big, topEnd: _big, bottomStart: _big, bottomEnd: _small),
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
          if (message.text.isNotEmpty) Text(message.text, style: t.bodyLarge!.copyWith(color: Colors.white)),
        ]),
      ),
    );
  }
}

String _stepLabel(AppLocalizations l, String tool, {required bool done}) => switch (tool) {
      'get_spray_advice' => done ? l.stepSprayAdvice : l.toolSprayAdvice,
      'get_farm_record' => done ? l.stepFarmRecord : l.toolFarmRecord,
      'check_photo' => done ? l.stepPhoto : l.toolPhoto,
      'search_guide' => done ? l.stepGuide : l.toolKnowledge,
      'get_weather' => done ? l.stepWeather : l.toolWeather,
      'web_search' => done ? l.stepWeb : l.toolWeb,
      _ => l.thinking,
    };

/// The advisor's reply: live steps while working, then the answer with its
/// cards, sources and any warning; or what went wrong, with "try again".
class _AdvisorBubble extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback onRetry;
  final VoidCallback onAllowLocation;
  const _AdvisorBubble({required this.message, required this.onRetry, required this.onAllowLocation});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final a = message.answer;
    final muted = t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant);
    final children = <Widget>[];

    // Steps: a spinner on the running one while working; afterwards a quiet
    // line of what was checked.
    if (message.working) {
      final steps = message.steps;
      if (steps.isEmpty || steps.every((s) => s.done)) {
        for (final s in steps) {
          children.add(_StepRow(icon: s.failed ? Symbols.error_rounded : Symbols.check_circle_rounded,
              label: _stepLabel(l, s.tool, done: true), done: true, failed: s.failed));
        }
        children.add(Row(children: [
          const LoadingCookie(size: 22, color: Fasal.primary),
          const SizedBox(width: Space.m),
          Flexible(child: RotatingText(l.thinkingLines, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant))),
        ]));
      } else {
        for (final s in steps) {
          children.add(s.done
              ? _StepRow(
                  icon: s.failed ? Symbols.error_rounded : Symbols.check_circle_rounded,
                  label: _stepLabel(l, s.tool, done: true),
                  done: true,
                  failed: s.failed)
              : _StepRow(label: _stepLabel(l, s.tool, done: false)));
        }
      }
    }

    if (a != null) {
      // Top row: what was checked, and the listen button.
      children.add(Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Wrap(spacing: Space.m, runSpacing: Space.xs, children: [
            for (final s in message.steps)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(s.failed ? Symbols.error_rounded : Symbols.check_circle_rounded,
                    size: 16, fill: 1, color: s.failed ? Fasal.error : Fasal.primary),
                const SizedBox(width: Space.xs),
                Text(_stepLabel(l, s.tool, done: true), style: muted),
              ]),
          ]),
        ),
        ListenButton(text: a.text, size: 40, background: Fasal.surface, foreground: Fasal.primary),
      ]));
      children.add(const SizedBox(height: Space.xs));
      children.add(Text(a.text, style: t.bodyLarge));
      if (message.steps.any((s) => s.needsLocation)) {
        children
          ..add(const SizedBox(height: Space.m))
          ..add(Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              onPressed: onAllowLocation,
              icon: const Icon(Symbols.location_on_rounded),
              label: Text(l.allowLocation),
            ),
          ));
      }
      for (final c in a.cards) {
        children
          ..add(const SizedBox(height: Space.m))
          ..add(_CardView(card: c));
      }
      if (a.unverifiedAmounts.isNotEmpty) {
        children
          ..add(const SizedBox(height: Space.s))
          ..add(IconLine(icon: Symbols.warning_rounded, filled: true, color: Fasal.tertiary, text: l.doseNotFromApp));
      }
      if (a.sources.isNotEmpty) {
        children
          ..add(const SizedBox(height: Space.m))
          ..add(Row(children: [
            const Icon(Symbols.menu_book_rounded, size: 18, color: Fasal.onSurfaceVariant),
            const SizedBox(width: Space.s),
            Flexible(child: Text(l.fromGuide, style: muted)),
          ]))
          ..add(const SizedBox(height: Space.xs))
          ..add(Wrap(spacing: Space.s, runSpacing: Space.s, children: [
            for (final s in a.sources.take(3))
              Container(
                constraints: const BoxConstraints(maxWidth: 260),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Fasal.surface, borderRadius: BorderRadius.circular(10)),
                child: Text(s.topic.isEmpty ? s.id : s.topic,
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: numStyle(context, size: 13, weight: FontWeight.w500, color: Fasal.onSurfaceVariant)),
              ),
          ]));
      }
    }

    final failure = message.failure;
    if (failure != null) {
      children.add(IconLine(
        icon: failure == AdvisorFailure.stopped ? Symbols.stop_circle_rounded : Symbols.error_rounded,
        color: failure == AdvisorFailure.stopped ? Fasal.onSurfaceVariant : Fasal.error,
        text: switch (failure) {
          AdvisorFailure.stopped => l.advisorStopped,
          AdvisorFailure.timeout => l.advisorTimedOut,
          AdvisorFailure.busy => l.advisorCouldNotAnswer,
          AdvisorFailure.tooManySteps => l.advisorCouldNotAnswer,
          AdvisorFailure.model => message.asked == null ? l.advisorNotLoaded : l.advisorCouldNotAnswer,
        },
      ));
      if (message.asked != null) {
        children.add(Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Symbols.refresh_rounded),
            label: Text(l.tryAgain),
          ),
        ));
      }
    }

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: Space.s),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
        padding: const EdgeInsets.fromLTRB(Space.l + 2, Space.m, Space.l + 2, Space.m + 2),
        decoration: const BoxDecoration(
          color: Fasal.surfaceContainer,
          borderRadius: BorderRadiusDirectional.only(topStart: _big, topEnd: _big, bottomStart: _small, bottomEnd: _big),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool done;
  final bool failed;
  const _StepRow({this.icon, required this.label, this.done = false, this.failed = false});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(children: [
        SizedBox.square(
          dimension: 24,
          child: icon == null
              ? const LoadingCookie(size: 22, color: Fasal.primary)
              : Icon(icon, size: 22, fill: 1, color: failed ? Fasal.error : Fasal.primary),
        ),
        const SizedBox(width: Space.m),
        Flexible(
          child: Text(label,
              style: (done ? t.bodyMedium : t.bodyLarge)!.copyWith(
                  color: done ? Fasal.onSurfaceVariant : Fasal.onSurface)),
        ),
      ]),
    );
  }
}

/// A tool's card under the answer: the spray verdict, the forecast, the photo.
class _CardView extends StatelessWidget {
  final AdvisorCard card;
  const _CardView({required this.card});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    Widget verdict(RustAdvice advice) {
      final (icon, label, bg, fg, ic) = switch (advice.decision) {
        SprayDecision.spray => (Symbols.sprinkler_rounded, l.verdictChipSpray, Fasal.errorContainer, Fasal.onErrorContainer, Fasal.error),
        SprayDecision.monitor => (Symbols.visibility_rounded, l.verdictChipWatch, Fasal.tertiaryContainer, Fasal.onTertiaryContainer, Fasal.tertiary),
        SprayDecision.noSpray => (Symbols.check_circle_rounded, l.verdictChipOk, Fasal.primaryContainer, Fasal.onPrimaryContainer, Fasal.primary),
      };
      final p = advice.products.firstOrNull;
      return Wrap(spacing: Space.m, runSpacing: Space.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
        StatusChip(icon: icon, label: label, background: bg, foreground: fg, iconColor: ic),
        if (p != null)
          Text.rich(TextSpan(children: [
            numSpan(context, p.brands.isEmpty ? p.active : p.brands.first, size: 16),
            const TextSpan(text: '  ·  '),
            TextSpan(text: p.unit == 'ml' ? l.amountMl(_n(p.amount)) : l.amountGrams(_n(p.amount))),
            TextSpan(text: ' / ${l.perAcre}'),
          ]), style: t.bodyLarge),
      ]);
    }

    return switch (card) {
      SprayCard(:final advice) => verdict(advice),
      PhotoCard(:final overlayPng, :final rustPercent, :final advice) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (overlayPng != null && overlayPng.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(overlayPng, height: 150, width: double.infinity, fit: BoxFit.cover, cacheWidth: 600),
              ),
            const SizedBox(height: Space.s),
            Row(children: [
              const Icon(Symbols.speed_rounded, size: 20, color: Fasal.onSurfaceVariant),
              const SizedBox(width: Space.s),
              Num('${rustPercent.toStringAsFixed(0)}%', size: 18),
            ]),
            if (advice != null) ...[const SizedBox(height: Space.s), verdict(advice)],
          ],
        ),
      WeatherCard(:final days) => _Forecast(days: days.take(4).toList()),
    };
  }

  static String _n(num v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';
}

class _Forecast extends StatelessWidget {
  final List<DayForecast> days;
  const _Forecast({required this.days});

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context).toLanguageTag();
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.m, horizontal: Space.s),
      decoration: BoxDecoration(color: Fasal.surface, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        for (final d in days)
          Expanded(
            child: Column(children: [
              Text(DateFormat.E(locale).format(d.day), style: t.bodyMedium, maxLines: 1),
              const SizedBox(height: Space.xs),
              Icon(
                (d.rainMm ?? 0) >= 1 || (d.rainChance ?? 0) >= 50 ? Symbols.rainy_rounded : Symbols.sunny_rounded,
                fill: 1,
                color: (d.rainMm ?? 0) >= 1 || (d.rainChance ?? 0) >= 50 ? Fasal.water : Fasal.tertiary,
              ),
              const SizedBox(height: Space.xs),
              Num(d.rainMm == null
                      ? '–'
                      : d.rainMm! < 0.05
                          ? '0 mm'
                          : '${d.rainMm!.toStringAsFixed(d.rainMm! < 10 ? 1 : 0)} mm',
                  size: 13, weight: FontWeight.w500),
              if (d.minC != null && d.maxC != null)
                Num('${d.minC!.round()}–${d.maxC!.round()}°', size: 13, weight: FontWeight.w400, color: Fasal.onSurfaceVariant),
            ]),
          ),
      ]),
    );
  }
}
