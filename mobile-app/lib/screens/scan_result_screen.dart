import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app/locale_controller.dart';
import '../field/my_field.dart';
import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../scan/scan_record.dart';
import '../ui/fasal_theme.dart';
import '../ui/fasal_widgets.dart';
import 'rust_advice_card.dart';

/// One scan's result: the photo (rust in red; hold to see the original), what
/// it is, and what to do. Opened right after a scan and from history.
class ScanResultScreen extends StatefulWidget {
  final ScanRecord record;
  final Future<void> Function()? onDelete;
  final RustRules? rules;
  final void Function(String cropStage, String variety)? onContextChanged;
  final FarmLogStore? logs;

  /// "My field": acres for the dealer screen, and the sowing date behind the stage.
  final MyField? field;

  /// Opens the Advisor; null hides the "ask" actions.
  final VoidCallback? onAsk;

  /// Back to the camera; null hides "take another photo".
  final VoidCallback? onRetake;

  /// The clock; tests and screenshots fix it.
  final DateTime Function() now;

  const ScanResultScreen({
    super.key,
    required this.record,
    this.onDelete,
    this.rules,
    this.onContextChanged,
    this.logs,
    this.field,
    this.onAsk,
    this.onRetake,
    this.now = DateTime.now,
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  bool _original = false;

  ScanRecord get r => widget.record;

  Future<void> _confirmDelete() async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Symbols.delete_rounded),
        title: Text(l.deleteScanTitle),
        content: Text(l.deleteScanBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.delete)),
        ],
      ),
    );
    if (ok != true) return;
    await widget.onDelete?.call();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(formatDateTime(context, r.createdAt),
            style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
        actions: [
          if (widget.onDelete != null)
            IconButton(icon: const Icon(Symbols.delete_rounded), tooltip: l.delete, onPressed: _confirmDelete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, Space.xs, 16, Space.xxl + 8),
        children: [
          _Photo(record: r, original: _original, onHold: (v) => setState(() => _original = v)),
          const SizedBox(height: Space.l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(scanHeadline(context, r), style: t.headlineLarge),
          ),
          if (r.dummyModel)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: IconLine(icon: Symbols.science_rounded, color: Fasal.tertiary, text: l.dummyModelBanner),
            ),
          const SizedBox(height: Space.l),
          if (r.kind == ScanKind.rust && widget.rules != null)
            RustAdviceCard(
              record: r,
              rules: widget.rules!,
              onContextChanged: widget.onContextChanged,
              logs: widget.logs,
              field: widget.field,
              onAsk: widget.onAsk,
              now: widget.now,
            ),
          if (r.kind == ScanKind.other) _OtherBody(record: r, onAsk: widget.onAsk, onRetake: widget.onRetake),
        ],
      ),
    );
  }
}

/// The photo with the rust overlay; press and hold to see the original.
class _Photo extends StatelessWidget {
  final ScanRecord record;
  final bool original;
  final ValueChanged<bool> onHold;
  const _Photo({required this.record, required this.original, required this.onHold});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final hasMask = record.overlayPath != null;
    final path = hasMask && !original ? record.overlayPath! : record.photoPath;
    Widget chip(Widget lead, String text) => Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: const Color(0xB8111410), borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            lead,
            const SizedBox(width: 6),
            Text(text, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Colors.white, height: 1.7)),
          ]),
        );
    return GestureDetector(
      onLongPressStart: hasMask ? (_) => onHold(true) : null,
      onLongPressEnd: hasMask ? (_) => onHold(false) : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(
              color: Fasal.onSurface,
              child: Image.file(
                File(path),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    const Center(child: Icon(Symbols.broken_image_rounded, size: 40, color: Fasal.outline)),
              ),
            ),
            if (hasMask)
              PositionedDirectional(
                bottom: 12,
                start: 12,
                child: chip(
                  Container(width: 12, height: 12, decoration: const BoxDecoration(color: Color(0xFFE53935), shape: BoxShape.circle)),
                  l.rustLegend,
                ),
              ),
            if (hasMask)
              PositionedDirectional(
                bottom: 12,
                end: 12,
                child: chip(const Icon(Symbols.touch_app_rounded, size: 18, color: Colors.white), l.holdForOriginal),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Another crop or disease: its advice if written, otherwise ask an expert —
/// never a dead end (UX audit 8.1).
class _OtherBody extends StatelessWidget {
  final ScanRecord record;
  final VoidCallback? onAsk;
  final VoidCallback? onRetake;
  const _OtherBody({required this.record, this.onAsk, this.onRetake});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final advice = pick(context, record.adviceEn, record.adviceUr);
    final written = advice.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!record.dummyModel)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.l),
          child: Row(children: [
            const Icon(Symbols.verified_rounded, size: 20),
            const SizedBox(width: 6),
            Flexible(
              child: Text(l.appIsSure('${(record.confidence * 100).round()}%'),
                  style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant)),
            ),
          ]),
        ),
      Container(
        padding: const EdgeInsets.all(Space.xl),
        decoration: BoxDecoration(
          color: written ? Fasal.primaryContainer : Fasal.tertiaryContainer,
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(written ? Symbols.eco_rounded : Symbols.support_agent_rounded,
                size: 36, fill: 1, color: written ? Fasal.primary : Fasal.tertiary),
            const SizedBox(width: 10),
            Expanded(child: Text(written ? l.whatToDo : l.askExpertTitle, style: t.headlineSmall)),
          ]),
          const SizedBox(height: Space.m),
          Text(written ? advice : l.askExpertBody, style: t.bodyLarge),
        ]),
      ),
      const SizedBox(height: Space.xl),
      if (onAsk != null)
        SegmentedGroup(children: [
          SegmentRow(
            icon: Symbols.mic_rounded,
            title: l.askAdvisorRow,
            overline: l.speakQuestion,
            trailing: const ForwardChevron(),
            onTap: onAsk,
          ),
        ]),
      if (onRetake != null) ...[
        const SizedBox(height: Space.l),
        OutlinedButton.icon(
          onPressed: onRetake,
          icon: const Icon(Symbols.photo_camera_rounded),
          label: Text(l.wrongRetake),
        ),
      ],
    ]);
  }
}

/// The scan's title in the app language: the problem's name, or "no stripe
/// rust found" for a rust scan with nothing measured.
String scanHeadline(BuildContext context, ScanRecord r) {
  if (r.kind == ScanKind.rust && (r.rustPercent ?? 0) == 0) return AppLocalizations.of(context).noStripeRustFound;
  return pick(context, r.labelEn, r.labelUr);
}

/// Verdict-style colour for a Cobb severity level (always shown with an icon or word).
Color severityColor(String? level) => switch (level) {
      'HEALTHY' || 'TRACE' || 'VERY LOW' => Fasal.primary,
      'LOW' || 'MODERATE' => Fasal.tertiary,
      'HIGH' || 'VERY HIGH' || 'SEVERE' => Fasal.error,
      _ => Fasal.outline,
    };
