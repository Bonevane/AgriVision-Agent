import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app/locale_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../rules/rust_rules.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';
import '../../ui/illustrations.dart';

/// Crop stage by picture and variety by name (UX audit 6.2–6.4). Returns the
/// choice as (stage key, variety key), or null if the farmer backs out.
class CropStageScreen extends StatefulWidget {
  final String initialStage;
  final String initialVariety;
  final RustRules rules;

  const CropStageScreen({super.key, required this.initialStage, required this.initialVariety, required this.rules});

  @override
  State<CropStageScreen> createState() => _CropStageScreenState();
}

class _CropStageScreenState extends State<CropStageScreen> {
  late CropStage _stage = cropStageFromKey(widget.initialStage);
  late String _variety = widget.initialVariety;

  static const _stages = [
    CropStage.tillering,
    CropStage.jointing,
    CropStage.flagLeaf,
    CropStage.heading,
    CropStage.grainFill,
    CropStage.ripening,
  ];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.l),
                    child: Text(l.stageQuestion, style: t.headlineMedium),
                  ),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: Fasal.isUrdu(context) ? 0.72 : 0.8,
                    children: [
                      for (final s in _stages)
                        _StageTile(
                          stage: s,
                          label: shortStageName(l, s),
                          selected: _stage == s,
                          onTap: () => setState(() => _stage = s),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.l),
                  Center(
                    child: ChoicePill(
                      label: l.dontKnow,
                      icon: Symbols.help_outline_rounded,
                      selected: _stage == CropStage.unknown,
                      onTap: () => setState(() => _stage = CropStage.unknown),
                    ),
                  ),
                  const SizedBox(height: Space.xxl),
                  SectionTitle(icon: Symbols.grain_rounded, text: l.varietyLabel),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final v in widget.rules.varieties)
                        ChoicePill(
                          label: pick(context, v.en, v.ur),
                          selected: _variety == v.id,
                          onTap: () => setState(() => _variety = v.id),
                        ),
                      ChoicePill(
                        label: l.otherVariety,
                        selected: _variety == 'other',
                        onTap: () => setState(() => _variety = 'other'),
                      ),
                      ChoicePill(
                        label: l.dontKnow,
                        selected: _variety == 'unknown',
                        onTap: () => setState(() => _variety = 'unknown'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68)),
                onPressed: () => Navigator.pop(context, (cropStageKey(_stage), _variety)),
                icon: const Icon(Symbols.check_rounded, fill: 1),
                label: Text(l.save),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StageTile extends StatelessWidget {
  final CropStage stage;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _StageTile({required this.stage, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? Fasal.primaryContainer : Fasal.surfaceContainer,
        // Selected tiles morph to a rounder top: an M3 Expressive shape change.
        shape: RoundedRectangleBorder(
          borderRadius: selected
              ? const BorderRadius.vertical(top: Radius.circular(40), bottom: Radius.circular(28))
              : BorderRadius.circular(28),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
                child: Column(
                  children: [
                    Expanded(child: FittedBox(child: StageIllustration(stage))),
                    Text(
                      label,
                      style: t.bodyLarge,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                    ),
                  ],
                ),
              ),
              if (selected)
                PositionedDirectional(
                  top: 8,
                  start: 8,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(color: Fasal.primary, shape: BoxShape.circle),
                    child: const Icon(Symbols.check_rounded, size: 20, color: Fasal.onPrimary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the picker and returns the farmer's choice.
Future<(String, String)?> pickCropContext(
  BuildContext context, {
  required String stage,
  required String variety,
  required RustRules rules,
}) => Navigator.of(context).push<(String, String)>(
  MaterialPageRoute(
    builder: (_) => CropStageScreen(initialStage: stage, initialVariety: variety, rules: rules),
  ),
);

/// The farmer-facing name of a variety key.
String varietyName(BuildContext context, RustRules rules, String key) {
  final l = AppLocalizations.of(context);
  final v = rules.variety(key);
  if (v != null) return pick(context, v.en, v.ur);
  return key == 'other' ? l.otherVariety : l.dontKnow;
}

/// The stage in one or two words, for tiles and rows.
String shortStageName(AppLocalizations l, CropStage s) => switch (s) {
  CropStage.tillering => l.stageShortTillering,
  CropStage.jointing => l.stageShortJointing,
  CropStage.flagLeaf => l.stageShortFlagLeaf,
  CropStage.heading => l.stageShortHeading,
  CropStage.grainFill => l.stageShortGrainFill,
  CropStage.ripening => l.stageShortRipening,
  CropStage.unknown => l.dontKnow,
};
