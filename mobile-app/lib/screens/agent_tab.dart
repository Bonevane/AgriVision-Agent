import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'package:image_picker/image_picker.dart';

import '../agent/wheat_agent_service.dart';
import '../llm/gemma_service.dart';
import '../llm/resumable_downloader.dart';
import '../rag/wheat_rag_service.dart';

enum _EntryKind { userText, userImage, toolCall, assistantText, assistantImage }

/// Mutable so a tool-call bubble can flip from "running" to "done" in place
/// (via the same object reference + setState) instead of only appearing
/// after the whole agent turn has finished — the user should see progress
/// (e.g. "🔧 Running analyze_wheat_image...") the moment a tool starts, not
/// a wall of trace bubbles dumped all at once at the very end.
class _ToolCallUiState {
  final String toolName;
  final Map<String, dynamic> args;
  Map<String, dynamic>? result;
  // Live sub-stage text from inside the tool's own execution — e.g.
  // RustPipeline's "Stage 1: classifying patches with ViT...", "DCFM group
  // 2: 8 patch(es)" — not just a static "running" placeholder.
  String? statusMessage;
  _ToolCallUiState({required this.toolName, required this.args});
  bool get isDone => result != null;
}

class _Entry {
  final _EntryKind kind;
  final String? text;
  final Uint8List? imageBytes;
  final _ToolCallUiState? toolCall;
  const _Entry({required this.kind, this.text, this.imageBytes, this.toolCall});
}

enum _AgentState { notStarted, loading, ready, waitingForReply }

/// The real agentic pipeline: one conversation where Gemma 4 decides
/// whether to call analyze_wheat_image (classify+segment) and/or
/// search_wheat_knowledge (RAG) based on the message and any attached
/// photo — replacing the desktop LangGraph agent's tool-calling loop.
/// Vision and Gemma Chat tabs stay as they are, for isolated testing of
/// each piece; this tab is the integrated version.
class AgentTab extends StatefulWidget {
  final GemmaService gemma;
  final WheatRagService rag;
  final WheatAgentService agent;

  const AgentTab({
    super.key,
    required this.gemma,
    required this.rag,
    required this.agent,
  });

  @override
  State<AgentTab> createState() => _AgentTabState();
}

class _AgentTabState extends State<AgentTab> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _picker = ImagePicker();
  final _entries = <_Entry>[];

  _AgentState _state = _AgentState.notStarted;
  String _loadingStatus = '';
  ResumableDownloadProgress? _downloadProgress;
  String? _error;
  Uint8List? _pendingImage;

  /// Asks before the one-off model download: it is large, and on prepaid
  /// mobile data it can cost a month's allowance (UX audit 10.1).
  Future<bool> _confirmDownload() async {
    if (await widget.gemma.isModelDownloaded()) return true;
    if (!mounted) return false;
    final l = AppLocalizations.of(context);
    final gb = (GemmaService.downloadBytes / 1e9).toStringAsFixed(1);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.download_rounded),
        title: Text(l.advisorDownloadTitle('$gb GB')),
        content: Text(l.advisorDownloadBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.advisorDownloadConfirm)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _loadAgent() async {
    if (!await _confirmDownload()) return;
    setState(() {
      _state = _AgentState.loading;
      _error = null;
      _loadingStatus = 'Preparing Gemma 4 model...';
    });
    try {
      await widget.gemma.ensureModelInstalled(
        onProgress: (p) => setState(() => _downloadProgress = p),
      );
      setState(() {
        _downloadProgress = null;
        _loadingStatus = 'Preparing wheat rust knowledge base...';
      });
      await widget.rag.ensureReady(
        onLog: (m) => setState(() => _loadingStatus = m),
      );
      setState(() => _loadingStatus = 'Starting agent session...');
      await widget.agent.ensureReady();
      setState(() => _state = _AgentState.ready);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _state = _AgentState.notStarted;
      });
    }
  }

  Future<void> _pickImage() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() => _pendingImage = bytes);
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty && _pendingImage == null) return;

    final imageBytes = _pendingImage;
    _controller.clear();
    setState(() {
      _pendingImage = null;
      if (imageBytes != null) {
        _entries.add(_Entry(kind: _EntryKind.userImage, imageBytes: imageBytes));
      }
      _entries.add(_Entry(kind: _EntryKind.userText, text: text));
      _state = _AgentState.waitingForReply;
    });
    _scrollToBottom();

    try {
      final result = await widget.agent.send(
        text,
        imageBytes: imageBytes,
        onLog: (m) => debugPrint('[Agent] $m'),
        // Tool-call bubbles are added/updated live here, not from
        // result.toolCalls after the fact — the user should see "Running
        // analyze_wheat_image..." the moment Gemma decides to call it,
        // then watch it flip to the result, instead of everything (tool
        // trace + final answer) appearing at once when the whole turn ends.
        onToolCallStart: (name, args) {
          setState(() {
            _entries.add(_Entry(
              kind: _EntryKind.toolCall,
              toolCall: _ToolCallUiState(toolName: name, args: args),
            ));
          });
          _scrollToBottom();
        },
        onToolCallProgress: (name, message) {
          setState(() {
            for (final entry in _entries.reversed) {
              final progress = entry.toolCall;
              if (progress != null &&
                  !progress.isDone &&
                  progress.toolName == name) {
                progress.statusMessage = message;
                break;
              }
            }
          });
          _scrollToBottom();
        },
        onToolCallResult: (name, args, result) {
          setState(() {
            for (final entry in _entries.reversed) {
              final progress = entry.toolCall;
              if (progress != null &&
                  !progress.isDone &&
                  progress.toolName == name) {
                progress.result = result;
                break;
              }
            }
          });
          _scrollToBottom();
        },
      );
      setState(() {
        if (result.overlayImage != null) {
          _entries.add(_Entry(kind: _EntryKind.assistantImage, imageBytes: result.overlayImage));
        }
        _entries.add(_Entry(kind: _EntryKind.assistantText, text: result.finalText));
        _state = _AgentState.ready;
      });
    } catch (e) {
      setState(() {
        _entries.add(_Entry(kind: _EntryKind.assistantText, text: 'Error: $e'));
        _state = _AgentState.ready;
      });
    }
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_state == _AgentState.notStarted) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null) ...[
                Text('Error: $_error', style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
              ],
              const Text(
                'One conversation: attach a wheat leaf photo and/or ask a '
                'question — Gemma decides whether to classify+segment the '
                'image and/or search the treatment knowledge base.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _loadAgent,
                icon: const Icon(Icons.smart_toy),
                label: const Text('Load Agent'),
              ),
            ],
          ),
        ),
      );
    }

    if (_state == _AgentState.loading) {
      final p = _downloadProgress;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                value: (p != null && p.totalBytes > 0) ? p.fraction : null,
              ),
              const SizedBox(height: 16),
              Text(_loadingStatus, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.all(12),
            itemCount: _entries.length,
            itemBuilder: (context, i) => _buildEntry(context, _entries[i]),
          ),
        ),
        if (_state == _AgentState.waitingForReply)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(),
          ),
        if (_pendingImage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(_pendingImage!, width: 48, height: 48, fit: BoxFit.cover),
                ),
                const SizedBox(width: 8),
                const Text('Photo attached', style: TextStyle(fontSize: 12)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => _pendingImage = null),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.photo_library),
                onPressed: _state == _AgentState.ready ? _pickImage : null,
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  decoration: const InputDecoration(
                    hintText: 'Ask about a wheat leaf photo or rust treatment...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.send),
                onPressed: _state == _AgentState.ready ? _send : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEntry(BuildContext context, _Entry entry) {
    switch (entry.kind) {
      case _EntryKind.userText:
        return _bubble(entry.text ?? '', alignRight: true, color: Colors.green.shade100);
      case _EntryKind.assistantText:
        return _bubble(entry.text ?? '', alignRight: false, color: Colors.grey.shade200);
      case _EntryKind.userImage:
      case _EntryKind.assistantImage:
        return Align(
          alignment: entry.kind == _EntryKind.userImage
              ? Alignment.centerRight
              : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(entry.imageBytes!, fit: BoxFit.contain),
            ),
          ),
        );
      case _EntryKind.toolCall:
        final call = entry.toolCall!;
        return Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue.shade100),
            ),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
            child: call.isDone
                ? Text(
                    '🔧 ${call.toolName}(${call.args})\n→ ${call.result}',
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          call.statusMessage ?? _runningLabel(call.toolName),
                          style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],
                  ),
          ),
        );
    }
  }

  String _runningLabel(String toolName) {
    switch (toolName) {
      case 'analyze_wheat_image':
        return 'Analyzing wheat leaf photo (classify + segment)...';
      case 'search_wheat_knowledge':
        return 'Searching treatment knowledge base...';
      case 'get_weather_info':
        return 'Fetching weather + disease risk...';
      case 'web_search':
        return 'Searching the web...';
      default:
        return 'Running $toolName...';
    }
  }

  Widget _bubble(String text, {required bool alignRight, required Color color}) {
    return Align(
      alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        child: Text(text),
      ),
    );
  }
}
