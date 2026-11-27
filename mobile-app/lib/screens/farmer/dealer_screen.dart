import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app/locale_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../rules/rust_rules.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';

/// "Show to the dealer" (UX audit 6.5): the product in big type to hold up at
/// the shop, and the total for the farmer's acres.
class DealerScreen extends StatefulWidget {
  final FungicideOption product;
  final int initialAcres;
  const DealerScreen({super.key, required this.product, this.initialAcres = 1});

  @override
  State<DealerScreen> createState() => _DealerScreenState();
}

class _DealerScreenState extends State<DealerScreen> {
  late int _acres = widget.initialAcres;

  String _amount(AppLocalizations l, num n) {
    final s = n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
    return widget.product.unit == 'ml' ? l.amountMl(s) : l.amountGrams(s);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final p = widget.product;
    final brand = p.brands.isEmpty ? p.active : p.brands.first;
    final total = p.amount * _acres;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(children: [
          const Icon(Symbols.storefront_rounded, fill: 1, color: Fasal.primary, size: 28),
          const SizedBox(width: 10),
          Flexible(child: Text(l.showDealer, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [IconButton(tooltip: l.close, onPressed: () => Navigator.pop(context), icon: const Icon(Symbols.close_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
            decoration: BoxDecoration(color: Fasal.onSurface, borderRadius: BorderRadius.circular(36)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.iNeedThis, style: t.titleLarge!.copyWith(color: Fasal.outlineVariant)),
              const SizedBox(height: Space.s),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    brand,
                    textDirection: TextDirection.ltr,
                    style: numStyle(context, size: 52, weight: FontWeight.w700, color: Fasal.surface),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(p.active,
                    textDirection: TextDirection.ltr,
                    style: numStyle(context, size: 18, weight: FontWeight.w400, color: Fasal.outlineVariant)),
              ),
              const SizedBox(height: Space.l),
              Row(children: [
                const Icon(Symbols.swap_horiz_rounded, size: 20, color: Fasal.outlineVariant),
                const SizedBox(width: 8),
                Expanded(child: Text(l.orSameIngredient, style: t.bodyLarge!.copyWith(color: Fasal.outlineVariant))),
              ]),
            ]),
          ),
          const SizedBox(height: Space.xl),
          Container(
            padding: const EdgeInsets.all(Space.l + 4),
            decoration: BoxDecoration(color: Fasal.surfaceContainer, borderRadius: BorderRadius.circular(32)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionTitle(icon: Symbols.landscape_rounded, text: l.yourArea),
              const SizedBox(height: Space.s),
              AcreStepper(value: _acres, onChanged: (v) => setState(() => _acres = v)),
            ]),
          ),
          const SizedBox(height: Space.xl),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.l + 4),
            decoration: BoxDecoration(color: Fasal.tertiaryContainer, borderRadius: BorderRadius.circular(32)),
            child: Row(children: [
              const Icon(Symbols.shopping_bag_rounded, size: 36, fill: 1, color: Fasal.tertiary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.totalAmount, style: t.titleMedium!.copyWith(color: Fasal.onTertiaryContainer)),
                  // Numbers only: an Urdu unit inside a forced-LTR run comes out jumbled.
                  Num('${p.amount} × $_acres', size: 15, weight: FontWeight.w400, color: Fasal.tertiary),
                ]),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(_amount(l, total), style: t.displaySmall!.copyWith(color: Fasal.onTertiaryContainer)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: Space.xl),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.only(top: 6), child: Icon(Symbols.info_rounded, size: 22)),
            const SizedBox(width: 10),
            Expanded(child: Text(l.dealerNote, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant))),
          ]),
          if (p.doseNote != null) ...[
            const SizedBox(height: 8),
            Text(pick(context, p.doseNote!, p.doseNoteUr ?? ''),
                style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

/// Acres, with big + and - buttons in an M3 Expressive connected group.
class AcreStepper extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const AcreStepper({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    // Outer corners round, inner ones tight.
    return Row(children: [
      _StepButton(
        icon: Symbols.remove_rounded,
        tooltip: l.decrease,
        start: true,
        onPressed: value > 1 ? () => onChanged(value - 1) : null,
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Container(
          height: 72,
          decoration: BoxDecoration(color: Fasal.surface, borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Num('$value', size: 44, weight: FontWeight.w700),
              const SizedBox(width: 10),
              Text(l.acres, style: t.titleLarge),
            ]),
          ),
        ),
      ),
      const SizedBox(width: 6),
      _StepButton(
        icon: Symbols.add_rounded,
        tooltip: l.increase,
        filled: true,
        start: false,
        onPressed: value < 500 ? () => onChanged(value + 1) : null,
      ),
    ]);
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool filled;
  final bool start;
  final VoidCallback? onPressed;
  const _StepButton({required this.icon, required this.tooltip, required this.start, this.onPressed, this.filled = false});

  @override
  Widget build(BuildContext context) {
    const big = Radius.circular(36), small = Radius.circular(12);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: filled ? Fasal.primary : Fasal.secondaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.horizontal(start: start ? big : small, end: start ? small : big)
              .resolve(Directionality.of(context)),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 72,
            child: Icon(icon, size: 32, color: filled ? Fasal.onPrimary : Fasal.onSecondaryContainer),
          ),
        ),
      ),
    );
  }
}
