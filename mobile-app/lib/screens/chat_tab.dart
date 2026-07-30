import 'package:flutter/material.dart';

import '../llm/gemma_service.dart';
import '../llm/resumable_downloader.dart';
import '../rag/wheat_rag_service.dart';
import '../services/memory_monitor.dart';

String _formatBytes(int bytes) {
  if (bytes < 0) return '?';
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _formatSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0) return '-- MB/s';
  return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(2)} MB/s';
}

String _formatEta(Duration? eta) {
  if (eta == null) return '--';
  if (eta.inMinutes >= 1) return '${eta.inMinutes}m ${eta.inSeconds % 60}s';
  return '${eta.inSeconds}s';
}

class ChatMessage {
  final String text;
  final bool isUser;
  ChatMessage(this.text, this.isUser);
}

class ChatTab extends StatefulWidget {
  final GemmaService gemma;
  final WheatRagService rag;
  final MemoryMonitor memory;
  const ChatTab({
    super.key,
    required this.gemma,
    required this.rag,
    required this.memory,
  });

  @override
  State<ChatTab> createState() => _ChatTabState();
}

enum _ChatState { notStarted, downloadingModel, ready, waitingForReply }

class _ChatTabState extends State<ChatTab> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _messages = <ChatMessage>[];

  _ChatState _state = _ChatState.notStarted;
  ResumableDownloadProgress? _downloadProgress;
  String? _error;

  bool _ragEnabled = false;
  bool _ragLoading = false;
  String _ragStatus = 'Not loaded';

  Future<void> _initChat() async {
    setState(() {
      _state = _ChatState.downloadingModel;
      _error = null;
    });
    try {
      await widget.memory.trackLoad('Gemma 4 E2B', () async {
        await widget.gemma.ensureModelInstalled(
          onProgress: (p) => setState(() => _downloadProgress = p),
        );
        setState(() => _downloadProgress = null);
        await widget.gemma.startChat();
      });
      setState(() => _state = _ChatState.ready);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _state = _ChatState.notStarted;
      });
    }
  }

  Future<void> _toggleRag(bool enabled) async {
    setState(() => _ragEnabled = enabled);
    if (!enabled || widget.rag.isReady) return;

    setState(() {
      _ragLoading = true;
      _ragStatus = 'Loading EmbeddingGemma + knowledge base...';
    });
    try {
      await widget.memory.trackLoad(
        'EmbeddingGemma (RAG)',
        () => widget.rag.ensureReady(
          onLog: (m) => setState(() => _ragStatus = m),
        ),
      );
      setState(() => _ragStatus = 'Ready');
    } catch (e) {
      setState(() {
        _ragEnabled = false;
        _ragStatus = 'Failed to load: $e';
      });
    } finally {
      setState(() => _ragLoading = false);
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    setState(() {
      _messages.add(ChatMessage(text, true));
      _state = _ChatState.waitingForReply;
    });
    _scrollToBottom();
    try {
      var prompt = text;
      if (_ragEnabled && widget.rag.isReady) {
        final context = await widget.rag.retrieveContext(
          text,
          onLog: (m) => setState(() => _ragStatus = m),
        );
        if (context.isNotEmpty) {
          prompt =
              'Context from the wheat rust knowledge base:\n$context\n\n'
              'Question: $text\n\n'
              'Answer the question using the context above where relevant. '
              'If the context does not cover it, answer from general knowledge and say so.';
        }
      }
      final reply = await widget.gemma.ask(prompt);
      setState(() {
        _messages.add(ChatMessage(reply, false));
        _state = _ChatState.ready;
      });
    } catch (e) {
      setState(() {
        _messages.add(ChatMessage('Error: $e', false));
        _state = _ChatState.ready;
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
    if (_state == _ChatState.notStarted) {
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
                'Loads Gemma 4 E2B on-device (2.6GB download, one time).',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _initChat,
                icon: const Icon(Icons.download),
                label: const Text('Load Gemma model'),
              ),
            ],
          ),
        ),
      );
    }

    if (_state == _ChatState.downloadingModel) {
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
              Text(
                p == null
                    ? 'Starting download...'
                    : '${p.percent}% • ${_formatBytes(p.bytesDownloaded)}'
                        ' / ${_formatBytes(p.totalBytes)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (p != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${_formatSpeed(p.bytesPerSecond)} • ETA ${_formatEta(p.eta)}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'Resumable download — a dropped connection continues from '
                'where it left off instead of restarting.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        SwitchListTile(
          dense: true,
          title: const Text('Use wheat rust knowledge base (RAG)'),
          subtitle: Text(
            _ragLoading ? _ragStatus : (_ragEnabled ? _ragStatus : 'Off'),
            style: const TextStyle(fontSize: 11),
          ),
          secondary: _ragLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.menu_book),
          value: _ragEnabled,
          onChanged: _ragLoading ? null : _toggleRag,
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length,
            itemBuilder: (context, i) {
              final m = _messages[i];
              return Align(
                alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: m.isUser ? Colors.green.shade100 : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.75,
                  ),
                  child: Text(m.text),
                ),
              );
            },
          ),
        ),
        if (_state == _ChatState.waitingForReply)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  decoration: const InputDecoration(
                    hintText: 'Ask Gemma something...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.send),
                onPressed: _state == _ChatState.ready ? _send : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
