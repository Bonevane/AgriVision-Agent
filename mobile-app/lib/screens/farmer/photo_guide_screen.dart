import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/app_localizations.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';
import '../../ui/listen_button.dart';

/// How to take a usable photo, shown before the camera the first few times and
/// from the "?" on home (UX audit 3.1). Pops `true` when the farmer taps
/// "open the camera".
class PhotoGuideScreen extends StatelessWidget {
  const PhotoGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(actions: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 12),
          child: ListenButton(
            text: [l.photoGuideTitle, l.photoGuideGood, l.photoGuideDaylight, l.photoGuideSteady].join('. '),
          ),
        ),
      ]),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.l),
                child: Text(l.photoGuideTitle, style: t.headlineLarge),
              ),
              Stack(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: const AspectRatio(aspectRatio: 1.5, child: GuidePhoto(GuideShot.good)),
                ),
                const PositionedDirectional(top: 14, start: 14, child: _Badge(ok: true, size: 48)),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, Space.m, 6, Space.xl),
                child: Text(l.photoGuideGood, style: t.titleLarge),
              ),
              Row(children: [
                for (final (shot, label) in [
                  (GuideShot.far, l.photoGuideFar),
                  (GuideShot.blurry, l.photoGuideBlurry),
                  (GuideShot.dark, l.photoGuideDark),
                ]) ...[
                  Expanded(
                    child: Column(children: [
                      Stack(children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: AspectRatio(aspectRatio: 1.15, child: GuidePhoto(shot)),
                        ),
                        const PositionedDirectional(top: 6, start: 6, child: _Badge(ok: false, size: 28)),
                      ]),
                      Text(label, style: t.bodyLarge),
                    ]),
                  ),
                  if (shot != GuideShot.dark) const SizedBox(width: 8),
                ],
              ]),
              const SizedBox(height: Space.xl),
              IconLine(icon: Symbols.wb_sunny_rounded, filled: true, color: Fasal.tertiary, text: l.photoGuideDaylight),
              IconLine(icon: Symbols.center_focus_strong_rounded, text: l.photoGuideSteady),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68)),
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Symbols.photo_camera_rounded, fill: 1),
              label: Text(l.openCamera),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final bool ok;
  final double size;
  const _Badge({required this.ok, required this.size});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: ok ? Fasal.primary : Fasal.error, shape: BoxShape.circle),
        child: Icon(ok ? Symbols.check_rounded : Symbols.close_rounded, size: size * 0.62, color: Colors.white),
      );
}

enum GuideShot { good, far, blurry, dark }

/// Drawn example photos for the guide and the retake screen.
class GuidePhoto extends StatelessWidget {
  final GuideShot shot;
  const GuidePhoto(this.shot, {super.key});

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(painter: _GuidePainter(shot), child: const SizedBox.expand());
    if (shot == GuideShot.blurry) {
      return ClipRect(child: ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5), child: paint));
    }
    return paint;
  }
}

class _GuidePainter extends CustomPainter {
  final GuideShot shot;
  _GuidePainter(this.shot);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (shot == GuideShot.far) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFBFD9EE));
      canvas.drawRect(Rect.fromLTWH(0, h * 0.55, w, h * 0.45), Paint()..color = const Color(0xFF7DA650));
      final stem = Paint()
        ..color = const Color(0xFF4F7A2E)
        ..strokeWidth = 2.4;
      for (var i = 0; i < 12; i++) {
        final x = w * (i + 0.5) / 12;
        canvas.drawLine(Offset(x, h), Offset(x, h * (0.62 + (i % 3) * 0.04)), stem);
      }
      return;
    }
    final dark = shot == GuideShot.dark;
    canvas.drawRect(Offset.zero & size, Paint()..color = dark ? const Color(0xFF26341E) : const Color(0xFF6E9C45));
    final leaf = Path()
      ..moveTo(-0.06 * w, 0.91 * h)
      ..cubicTo(0.18 * w, 0.64 * h, 0.55 * w, 0.36 * h, 1.1 * w, 0.09 * h)
      ..lineTo(1.1 * w, 0.41 * h)
      ..cubicTo(0.6 * w, 0.59 * h, 0.27 * w, 0.82 * h, 0.06 * w, 1.14 * h)
      ..close();
    canvas.drawPath(leaf, Paint()..color = dark ? const Color(0xFF3C5328) : const Color(0xFFA9CF6A));
    final rust = Paint()
      ..color = dark ? const Color(0xFF6A5320) : const Color(0xFFF29B2F)
      ..strokeWidth = h * 0.022
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 7; i++) {
      final x = w * (0.12 + i * 0.12), y = h * (0.85 - i * 0.075);
      canvas.drawLine(Offset(x, y), Offset(x + w * 0.05, y - h * 0.045), rust);
    }
    if (shot == GuideShot.good) {
      final frame = Paint()
        ..color = Colors.white
        ..strokeWidth = 4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      const m = 18.0, c = 30.0;
      for (final (x, y, dx, dy) in [(m, m, 1, 1), (w - m, m, -1, 1), (w - m, h - m, -1, -1), (m, h - m, 1, -1)]) {
        canvas.drawPath(
          Path()
            ..moveTo(x, y + dy * c)
            ..lineTo(x, y)
            ..lineTo(x + dx * c, y),
          frame,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.shot != shot;
}
