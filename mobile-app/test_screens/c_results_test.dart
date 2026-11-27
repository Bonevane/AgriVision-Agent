// Results and what opens from them. See harness.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/scan/scan_record.dart';
import 'package:wheat_agent_mobile/screens/farmer/crop_stage_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/dealer_screen.dart';
import 'package:wheat_agent_mobile/screens/scan_result_screen.dart';

import 'harness.dart';

const _s = 'Results';

const _urduContrast = 'Flutter measures the box around each Urdu line; at 1.3x those tall boxes overlap the tile '
    'above, so it samples the wrong colours. Checked by eye: the text is dark on light.';

void main() => runScenes([
      Scene('20_result_spray',
          section: _s,
          title: 'Stripe rust: spray',
          note: 'Verdict with a one-line reason, how much rust, the crop, the medicine, what to do next. '
              'The per-tank dose is a placeholder until the agronomist gives it.',
          build: (c) async {
            final store = await c.io(c.f.emptyStore);
            return ScanResultScreen(
                record: c.f.rec(22), rules: c.f.rules, logs: store.logs, field: c.f.field, onAsk: () {}, onRetake: () {}, now: clock);
          }),
      Scene('21_result_why',
          section: _s,
          title: 'Why, and safety (opened)',
          note: 'Collapsed by default: the full reason, label and gloves, the agronomist warning, numbers for officers.',
          fullLength: true,
          build: (c) async => ScanResultScreen(record: c.f.rec(22), rules: c.f.rules, field: c.f.field, now: clock),
          then: (t, l) async {
            await t.scrollUntilVisible(find.text(l.whyAndSafety), 300);
            await t.ensureVisible(find.text(l.whyAndSafety));
            await t.pumpAndSettle();
            await t.tap(find.text(l.whyAndSafety));
          }),
      Scene('22_result_healthy',
          section: _s,
          title: 'No rust',
          build: (c) async => ScanResultScreen(
              record: c.f.rec(0), rules: c.f.rules, field: c.f.field, onAsk: () {}, onRetake: () {}, now: clock)),
      Scene('23_result_other',
          section: _s,
          title: 'Another disease',
          note: 'Non-rust classes show written advice. Sample text: the real text waits on Zain and the agronomist.',
          build: (c) async => ScanResultScreen(
              record: c.f.rec(0, kind: ScanKind.other), rules: c.f.rules, onAsk: () {}, onRetake: () {}, now: clock)),
      Scene('24_result_ask_expert',
          section: _s,
          title: 'Unknown to the app',
          note: 'No advice written yet: points to an expert and the Advisor.',
          build: (c) async => ScanResultScreen(
              record: c.f.rec(0, kind: ScanKind.other, advice: false),
              rules: c.f.rules,
              onAsk: () {},
              onRetake: () {},
              now: clock)),
      Scene('25_sheet_medicines',
          section: _s,
          title: 'Other medicines',
          build: (c) async => ScanResultScreen(record: c.f.rec(22), rules: c.f.rules, field: c.f.field, now: clock),
          then: (t, l) async {
            await t.scrollUntilVisible(find.byTooltip(l.otherMedicines), 300);
            await t.pumpAndSettle();
            await t.tap(find.byTooltip(l.otherMedicines));
          }),
      Scene('26_dialog_delete',
          section: _s,
          title: 'Delete a scan',
          note: 'The only confirmation dialog in the app.',
          build: (c) async =>
              ScanResultScreen(record: c.f.rec(22), rules: c.f.rules, onDelete: () async {}, now: clock),
          then: (t, l) => t.tap(find.byTooltip(l.delete))),
      Scene('27_stage',
          section: _s,
          title: 'Crop stage picker',
          note: 'Pictures, not dropdowns. Opened from a result.',
          accepted: {'contrast': _urduContrast},
          build: (c) async => CropStageScreen(initialStage: 'jointing', initialVariety: 'akbar_2019', rules: c.f.rules)),
      Scene('28_dealer',
          section: _s,
          title: 'Show to the dealer',
          note: 'Brand in big type to hold up at the shop; total for the farmer\'s acres (from My field).',
          build: (c) async => DealerScreen(product: c.f.rules.products.first, initialAcres: c.f.field.acres)),
    ]);
