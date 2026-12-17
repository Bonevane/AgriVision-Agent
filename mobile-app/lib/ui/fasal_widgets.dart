import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'fasal_theme.dart';

/// Shared Material 3 Expressive pieces for the farmer build.

/// Numbers, units and Latin brand names: always Google Sans Flex, left-to-right,
/// even inside Urdu text (docs/UX_AUDIT.md 11.3).
class Num extends StatelessWidget {
  final String text;
  final double? size;
  final FontWeight weight;
  final Color? color;
  const Num(this.text, {super.key, this.size, this.weight = FontWeight.w600, this.color});

  @override
  Widget build(BuildContext context) => Text(
        text,
        textDirection: TextDirection.ltr,
        style: numStyle(context, size: size, weight: weight, color: color),
      );
}

TextStyle numStyle(BuildContext context, {double? size, FontWeight weight = FontWeight.w600, Color? color}) =>
    TextStyle(
      fontFamily: Fasal.latinFont,
      // Urdu units next to a number ("65 گرام") fall back to Noto Naskh Arabic.
      fontFamilyFallback: const [Fasal.urduFont],
      fontSize: size ?? DefaultTextStyle.of(context).style.fontSize,
      fontWeight: weight,
      // Variable font: drive the weight axis directly so 600 isn't a faked bold.
      fontVariations: [FontVariation.weight(weight.value.toDouble())],
      height: 1.2,
      color: color,
    );

/// A span for numbers inside running Urdu text.
InlineSpan numSpan(BuildContext context, String text, {double? size, FontWeight weight = FontWeight.w600}) =>
    TextSpan(text: '\u2066$text\u2069', style: numStyle(context, size: size, weight: weight));

/// Material Symbols icon that mirrors in right-to-left (back arrows, chevrons).
class DirIcon extends StatelessWidget {
  final IconData icon;
  final double? size;
  final Color? color;
  const DirIcon(this.icon, {super.key, this.size, this.color});

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final child = Icon(icon, size: size, color: color);
    // Directional symbols (chevrons, arrows) already mirror themselves.
    return rtl && !icon.matchTextDirection ? Transform.flip(flipX: true, child: child) : child;
  }
}

/// The M3 Expressive "cookie": a circle with [lobes] soft scallops. Used for the
/// one hero action on a screen (scan, speak) and the loading indicator.
class CookieBorder extends OutlinedBorder {
  final int lobes;

  /// Scallop depth as a fraction of the radius.
  final double depth;
  final double rotation;

  const CookieBorder({this.lobes = 9, this.depth = 0.08, this.rotation = 0, super.side});

  Path _path(Rect rect) {
    final c = rect.center;
    final r = rect.shortestSide / 2 * (1 - depth);
    final a = rect.shortestSide / 2 * depth;
    final path = Path();
    const steps = 180;
    for (var i = 0; i <= steps; i++) {
      final t = 2 * math.pi * i / steps;
      final rr = r + a * math.cos(lobes * t);
      final p = Offset(c.dx + rr * math.sin(t + rotation), c.dy - rr * math.cos(t + rotation));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(_path(rect), side.toPaint());
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  @override
  ShapeBorder scale(double t) => CookieBorder(lobes: lobes, depth: depth, rotation: rotation, side: side.scale(t));

  @override
  CookieBorder copyWith({BorderSide? side}) =>
      CookieBorder(lobes: lobes, depth: depth, rotation: rotation, side: side ?? this.side);
}

/// The big cookie-shaped action with a label under it.
class CookieAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final String? semanticLabel;

  const CookieAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = 184,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final t = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: enabled ? Fasal.primary : Fasal.surfaceContainerHigh,
            shape: const CookieBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox.square(
                dimension: size,
                child: Icon(icon, size: size * 0.37, fill: 1, opticalSize: 48,
                    color: enabled ? Fasal.onPrimary : Fasal.outline),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: t.headlineSmall, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// M3 Expressive loading indicator: a slowly turning cookie.
class LoadingCookie extends StatefulWidget {
  final double size;
  final Color color;
  const LoadingCookie({super.key, this.size = 32, this.color = Fasal.tertiaryContainer});

  @override
  State<LoadingCookie> createState() => _LoadingCookieState();
}

class _LoadingCookieState extends State<LoadingCookie> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    final shape = DecoratedBox(
      decoration: ShapeDecoration(color: widget.color, shape: const CookieBorder(lobes: 12, depth: 0.09)),
      child: SizedBox.square(dimension: widget.size),
    );
    if (still) return shape;
    return RotationTransition(turns: _c, child: shape);
  }
}

/// Light-hearted status lines that take turns while the app waits, each one
/// fading and sliding up into place. [lines] is one string with the lines
/// separated by "|"; the first is the plain status. Screen readers hear only
/// the first line, once.
class RotatingText extends StatefulWidget {
  final String lines;
  final TextStyle? style;
  final TextAlign? textAlign;
  final Duration period;
  const RotatingText(this.lines, {super.key, this.style, this.textAlign, this.period = const Duration(milliseconds: 2600)});

  @override
  State<RotatingText> createState() => _RotatingTextState();
}

class _RotatingTextState extends State<RotatingText> {
  int _i = 0;
  Timer? _t;
  final _random = math.Random();

  /// The plain first line, then the rest in a new random order on each pass.
  late List<String> _order = _shuffled();

  List<String> get _lines => widget.lines.split('|').where((l) => l.trim().isNotEmpty).toList();

  List<String> _shuffled({bool keepFirst = true}) {
    final lines = _lines;
    if (lines.length < 2) return lines;
    final rest = lines.sublist(1)..shuffle(_random);
    return keepFirst ? [lines.first, ...rest] : rest;
  }

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(widget.period, (_) {
      if (!mounted) return;
      setState(() {
        _i++;
        if (_i >= _order.length) {
          _order = _shuffled(keepFirst: false);
          _i = 0;
        }
      });
    });
  }

  @override
  void didUpdateWidget(RotatingText old) {
    super.didUpdateWidget(old);
    if (old.lines != widget.lines) {
      _order = _shuffled();
      _i = 0;
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    if (lines.isEmpty || _order.isEmpty) return const SizedBox.shrink();
    final line = _order[_i % _order.length];
    final text = Text(line, key: ValueKey(line), style: widget.style, textAlign: widget.textAlign);
    final still = MediaQuery.of(context).disableAnimations;
    return Semantics(
      label: lines.first,
      liveRegion: false,
      child: ExcludeSemantics(
        child: still
            ? text
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: widget.textAlign == TextAlign.center ? Alignment.center : AlignmentDirectional.centerStart,
                  children: [...previous, ?current],
                ),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.45), end: Offset.zero).animate(anim),
                    child: child,
                  ),
                ),
                child: text,
              ),
      ),
    );
  }
}

/// M3 Expressive wavy linear progress: wave for the done part, flat track after.
/// [value] null = indeterminate (the wave travels).
class WavyProgress extends StatefulWidget {
  final double? value;
  final Color color;
  final Color trackColor;
  final double height;

  const WavyProgress({
    super.key,
    this.value,
    this.color = Fasal.primary,
    this.trackColor = Fasal.surfaceContainerHigh,
    this.height = 14,
  });

  @override
  State<WavyProgress> createState() => _WavyProgressState();
}

class _WavyProgressState extends State<WavyProgress> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return Semantics(
      value: widget.value == null ? null : '${(widget.value! * 100).round()}%',
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            painter: _WavyPainter(
              value: widget.value,
              phase: still ? 0 : _c.value,
              color: widget.color,
              track: widget.trackColor,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
      ),
    );
  }
}

class _WavyPainter extends CustomPainter {
  final double? value;
  final double phase;
  final Color color;
  final Color track;
  final bool rtl;
  _WavyPainter({required this.value, required this.phase, required this.color, required this.track, required this.rtl});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    final mid = size.height / 2;
    final amp = (size.height - stroke) / 2 * 0.75;
    const wavelength = 20.0;
    final done = (value ?? 1).clamp(0.0, 1.0) * size.width;
    final gap = value == null || value! >= 1 ? 0.0 : 6.0;

    final wave = Path();
    for (double x = 0; x <= done; x += 1) {
      final y = mid + amp * math.sin(2 * math.pi * (x / wavelength - phase));
      x == 0 ? wave.moveTo(x, y) : wave.lineTo(x, y);
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final trackPaint = Paint()
      ..color = track
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    canvas.drawPath(wave, paint);
    if (done + gap < size.width - stroke) {
      canvas.drawLine(Offset(done + gap + stroke, mid), Offset(size.width - stroke, mid), trackPaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WavyPainter old) => old.value != value || old.phase != phase || old.color != color;
}

/// M3 Expressive segmented list: items 3 px apart, big outer corners, small
/// inner ones, no borders.
class SegmentedGroup extends StatelessWidget {
  final List<Widget> children;
  final Color color;
  final double outer;
  const SegmentedGroup({super.key, required this.children, this.color = Fasal.surfaceContainer, this.outer = 28});

  @override
  Widget build(BuildContext context) {
    final n = children.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) const SizedBox(height: 3),
          Material(
            color: color,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(i == 0 ? outer : 6),
                bottom: Radius.circular(i == n - 1 ? outer : 6),
              ),
            ),
            child: children[i],
          ),
        ],
      ],
    );
  }
}

/// A row inside a [SegmentedGroup]: icon, two lines, optional trailing.
class SegmentRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String? overline;
  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool iconFilled;

  const SegmentRow({
    super.key,
    required this.icon,
    required this.title,
    this.overline,
    this.trailing,
    this.onTap,
    this.iconColor,
    this.iconFilled = false,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 76),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, Space.m, 14, Space.m),
          child: Row(children: [
            Icon(icon, size: 28, fill: iconFilled ? 1 : 0, color: iconColor ?? Fasal.primary),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (overline != null) ...[
                  Text(overline!, style: t.bodySmall!.copyWith(color: Fasal.onSurfaceVariant)),
                  const SizedBox(height: 2),
                ],
                Text(title, style: t.titleMedium),
              ]),
            ),
            ?trailing,
          ]),
        ),
      ),
    );
  }
}

/// Chevron that points "forward" in either direction.
class ForwardChevron extends StatelessWidget {
  const ForwardChevron({super.key});
  @override
  Widget build(BuildContext context) =>
      const DirIcon(Symbols.chevron_right_rounded, color: Fasal.onSurfaceVariant);
}

/// Small status chip: icon + word on a tonal container (never colour alone).
class StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? iconColor;

  const StatusChip({
    super.key,
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(18)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 20, fill: 1, color: iconColor ?? foreground),
          const SizedBox(width: 4),
          Text(label, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: foreground, height: 1.6)),
        ]),
      );
}

/// Section heading with an icon.
class SectionTitle extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? trailing;
  const SectionTitle({super.key, required this.icon, required this.text, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.m),
        child: Row(children: [
          Icon(icon, size: 22),
          const SizedBox(width: Space.s),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
          ?trailing,
        ]),
      );
}

/// One line of advice: an uncontained icon and text.
class IconLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  final bool filled;
  const IconLine({super.key, required this.icon, required this.text, this.color = Fasal.primary, this.filled = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.s),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Sits on the first line of the text, whatever the line height.
          Padding(
            padding: EdgeInsets.only(top: Fasal.isUrdu(context) ? 9 : 2),
            child: Icon(icon, size: 26, color: color, fill: filled ? 1 : 0),
          ),
          const SizedBox(width: Space.m + 2),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyLarge)),
        ]),
      );
}

/// M3 filter chip, Urdu-friendly height.
class ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  const ChoicePill({super.key, required this.label, required this.selected, required this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? Fasal.secondaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: selected ? BorderSide.none : const BorderSide(color: Fasal.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (selected)
                  const Padding(
                    padding: EdgeInsetsDirectional.only(end: 6),
                    child: Icon(Symbols.check_rounded, size: 20, color: Fasal.onSecondaryContainer),
                  )
                else if (icon != null)
                  Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Icon(icon, size: 20)),
                Flexible(child: Text(label, style: t.bodyLarge!.copyWith(height: 1.7))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
