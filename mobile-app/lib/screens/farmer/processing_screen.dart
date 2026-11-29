import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import '../../scan/scan_record.dart';
import '../../scan/scan_service.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';
import '../../ui/listen_button.dart';
import 'photo_guide_screen.dart';

/// Full-screen "checking the photo" (UX audit 4.1–4.2): the photo with a
/// scanning line, clear steps, wavy progress and a cancel button. Pops with the
/// finished record (a retake record is never saved), or null if cancelled.
class ProcessingScreen extends StatefulWidget {
  final Uint8List photo;
  final ScanService service;
  const ProcessingScreen({super.key, required this.photo, required this.service});

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> with SingleTickerProviderStateMixin {
  ScanStage _stage = ScanStage.checking;
  bool _cancelled = false;
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
    ..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    try {
      final record = await widget.service.scan(
        widget.photo,
        onStage: (s) {
          if (mounted) setState(() => _stage = s);
        },
      );
      if (_cancelled) {
        // The models can't be stopped mid-run; drop what they produced instead.
        if (record.kind != ScanKind.retake) await widget.service.store.delete(record.id);
        return;
      }
      if (mounted) Navigator.pop(context, record);
    } catch (e, st) {
      debugPrint('Scan failed: $e\n$st');
      if (!mounted || _cancelled) return;
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.scanFailedFriendly)));
      Navigator.pop(context);
    }
  }

  void _cancel() {
    _cancelled = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    const onDark = Color(0xFFE1E4D9);
    final measuring = _stage == ScanStage.measuringRust;
    final pastCheck = _stage.index > ScanStage.checking.index;
    final still = MediaQuery.of(context).disableAnimations;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _cancelled = true;
      },
      child: Theme(
        data: Theme.of(context).copyWith(
          textTheme: t.apply(bodyColor: onDark, displayColor: onDark),
          iconTheme: const IconThemeData(color: onDark),
        ),
        child: Scaffold(
          backgroundColor: const Color(0xFF11140F),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              // With a big phone font the steps could push the photo off the
              // screen: they get at most 40% of the height and scroll.
              child: LayoutBuilder(
                builder: (context, screen) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l.processingTitle,
                      textAlign: TextAlign.center,
                      style: t.headlineSmall!.copyWith(color: onDark),
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(40),
                        child: LayoutBuilder(
                          builder: (context, box) => Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.memory(widget.photo, fit: BoxFit.cover, cacheWidth: 900, gaplessPlayback: true),
                              AnimatedBuilder(
                                animation: _sweep,
                                builder: (context, _) => Positioned(
                                  left: 16,
                                  right: 16,
                                  top:
                                      box.maxHeight *
                                      (still ? 0.5 : 0.06 + 0.84 * Curves.easeInOut.transform(_sweep.value)),
                                  child: Container(
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: Fasal.tertiaryContainer,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: screen.maxHeight * 0.4),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _Step(
                              done: pastCheck,
                              active: !pastCheck,
                              text: pastCheck ? l.stepLeafFound : l.stepChecking,
                            ),
                            _Step(
                              done: _stage.index > ScanStage.measuringRust.index,
                              active: measuring,
                              text: l.stepMeasuring,
                            ),
                            if (measuring || pastCheck)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(start: 44, top: 2, bottom: 6),
                                child: WavyProgress(
                                  value: _stage.index >= ScanStage.saving.index ? 1 : null,
                                  color: Fasal.tertiaryContainer,
                                  trackColor: const Color(0xFF3A4034),
                                ),
                              ),
                            _Step(
                              done: _stage == ScanStage.done,
                              active: _stage == ScanStage.saving,
                              text: l.stepAdvice,
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Symbols.wifi_off_rounded, size: 20, color: Color(0xFFA9AFA3)),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    l.processingHint(20),
                                    style: t.bodyMedium!.copyWith(color: const Color(0xFFA9AFA3)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: onDark,
                          side: const BorderSide(color: Color(0xFF5A6055)),
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                        ),
                        onPressed: _cancel,
                        icon: const Icon(Symbols.close_rounded),
                        label: Text(l.cancel),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final bool done;
  final bool active;
  final String text;
  const _Step({required this.done, required this.active, required this.text});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final color = done || active ? const Color(0xFFE1E4D9) : const Color(0xFF8D9387);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 30,
            child: done
                ? const Icon(Symbols.check_circle_rounded, fill: 1, size: 30, color: Color(0xFF98D89A))
                : active
                ? const LoadingCookie(size: 28)
                : Icon(Symbols.radio_button_unchecked_rounded, size: 30, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(text, style: (active ? t.titleLarge : t.titleMedium)!.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

/// A photo the app couldn't use: the farmer's photo next to a good example,
/// the reason, and one big "take again" button (UX audit 7.1–7.2).
/// Pops `true` when the farmer wants to retake.
class RetakeScreen extends StatelessWidget {
  final Uint8List photo;
  final bool notALeaf;
  const RetakeScreen({super.key, required this.photo, required this.notALeaf});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    Widget badge(bool ok) => Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: ok ? Fasal.primary : Fasal.error, shape: BoxShape.circle),
      child: Icon(ok ? Symbols.check_rounded : Symbols.close_rounded, size: 20, color: Colors.white),
    );
    return Scaffold(
      appBar: AppBar(
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: ListenButton(
              text: [
                l.retakeCloserTitle,
                notALeaf ? l.retakeNotLeafBody : l.retakeUnsureBody,
                l.photoGuideGood,
                l.photoGuideDaylight,
              ].join('. '),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  Icon(
                    notALeaf ? Symbols.eco_rounded : Symbols.zoom_in_rounded,
                    size: 56,
                    opticalSize: 48,
                    weight: 400,
                    color: Fasal.tertiary,
                  ),
                  Text(l.retakeCloserTitle, textAlign: TextAlign.center, style: t.headlineLarge),
                  Text(
                    notALeaf ? l.retakeNotLeafBody : l.retakeUnsureBody,
                    textAlign: TextAlign.center,
                    style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant),
                  ),
                  const SizedBox(height: Space.xl),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final ok in [false, true]) ...[
                        Expanded(
                          child: Column(
                            children: [
                              Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadiusDirectional.only(
                                      topStart: const Radius.circular(28),
                                      topEnd: const Radius.circular(28),
                                      bottomStart: Radius.circular(ok ? 10 : 28),
                                      bottomEnd: Radius.circular(ok ? 28 : 10),
                                    ),
                                    child: AspectRatio(
                                      aspectRatio: 0.9,
                                      child: ok
                                          ? const GuidePhoto(GuideShot.good)
                                          : Image.memory(photo, fit: BoxFit.cover, cacheWidth: 500),
                                    ),
                                  ),
                                  PositionedDirectional(top: 10, start: 10, child: badge(ok)),
                                ],
                              ),
                              Text(ok ? l.likeThis : l.yourPhoto, style: t.bodyLarge),
                            ],
                          ),
                        ),
                        if (!ok) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                  const SizedBox(height: Space.m),
                  IconLine(icon: Symbols.eco_rounded, text: l.photoGuideGood),
                  IconLine(
                    icon: Symbols.wb_sunny_rounded,
                    filled: true,
                    color: Fasal.tertiary,
                    text: l.photoGuideDaylight,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68)),
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Symbols.photo_camera_rounded, fill: 1),
                label: Text(l.takeAgain),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
