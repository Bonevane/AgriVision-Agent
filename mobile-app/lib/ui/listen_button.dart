import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../l10n/app_localizations.dart';
import 'fasal_theme.dart';

/// Reads [text] aloud in the app's language (UX audit 11.1).
///
/// Uses the phone's text-to-speech. Not every phone has an Urdu voice; if it
/// doesn't, the farmer is told so once instead of hearing nothing. Recorded
/// Urdu clips for the fixed sentences can replace this later.
class ListenButton extends StatefulWidget {
  final String text;
  final Color background;
  final Color foreground;
  final double size;

  const ListenButton({
    super.key,
    required this.text,
    this.background = Fasal.tertiaryContainer,
    this.foreground = Fasal.tertiary,
    this.size = 48,
  });

  @override
  State<ListenButton> createState() => _ListenButtonState();
}

class _ListenButtonState extends State<ListenButton> {
  static final _tts = FlutterTts();
  bool _speaking = false;

  @override
  void dispose() {
    if (_speaking) _tts.stop();
    super.dispose();
  }

  Future<void> _toggle() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (_speaking) {
      await _tts.stop();
      if (mounted) setState(() => _speaking = false);
      return;
    }
    final lang = Fasal.isUrdu(context) ? 'ur-PK' : 'en-US';
    try {
      final available = await _tts.isLanguageAvailable(lang);
      if (available != true) {
        messenger.showSnackBar(SnackBar(content: Text(l.voiceReadUnavailable)));
        return;
      }
      await _tts.setLanguage(lang);
      await _tts.setSpeechRate(0.45);
      _tts.setCompletionHandler(() {
        if (mounted) setState(() => _speaking = false);
      });
      setState(() => _speaking = true);
      await _tts.speak(widget.text);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.voiceReadUnavailable)));
      if (mounted) setState(() => _speaking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return IconButton(
      tooltip: _speaking ? l.stopListening : l.listen,
      onPressed: _toggle,
      style: IconButton.styleFrom(
        backgroundColor: widget.background,
        foregroundColor: widget.foreground,
        minimumSize: Size.square(widget.size),
      ),
      icon: Icon(_speaking ? Symbols.stop_rounded : Symbols.volume_up_rounded, fill: 1),
    );
  }
}
