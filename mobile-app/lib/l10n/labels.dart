import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import 'app_localizations.dart';

/// Translated names for the app's enums and values, shared by the farmer screens.
extension FarmerLabels on AppLocalizations {
  String stage(CropStage s) => switch (s) {
        CropStage.unknown => dontKnow,
        CropStage.tillering => stageTillering,
        CropStage.jointing => stageJointing,
        CropStage.flagLeaf => stageFlagLeaf,
        CropStage.heading => stageHeading,
        CropStage.grainFill => stageGrainFill,
        CropStage.ripening => stageRipening,
      };

  String variety(VarietyResistance v) => switch (v) {
        VarietyResistance.unknown => dontKnow,
        VarietyResistance.susceptible => varietySusceptible,
        VarietyResistance.moderate => varietyModerate,
        VarietyResistance.resistant => varietyResistant,
      };

  String decision(SprayDecision d) => switch (d) {
        SprayDecision.noSpray => decisionNoSpray,
        SprayDecision.monitor => decisionMonitor,
        SprayDecision.spray => decisionSpray,
      };

  /// [level] is CobbScaleSeverity.level ('HEALTHY', 'VERY LOW', ...).
  String severityLevel(String? level) => switch (level) {
        'HEALTHY' => severityHealthy,
        'TRACE' => severityTrace,
        'VERY LOW' => severityVeryLow,
        'LOW' => severityLow,
        'MODERATE' => severityModerate,
        'HIGH' => severityHigh,
        'VERY HIGH' => severityVeryHigh,
        'SEVERE' => severitySevere,
        _ => '-',
      };

  /// "Sprayed", for diary entries.
  String activity(FarmActivity a) => switch (a) {
        FarmActivity.spray => activitySprayed,
        FarmActivity.irrigate => activityIrrigated,
        FarmActivity.fertilise => activityFertilised,
      };

  /// "I sprayed", for the diary buttons.
  String logButton(FarmActivity a) => switch (a) {
        FarmActivity.spray => logSpray,
        FarmActivity.irrigate => logIrrigate,
        FarmActivity.fertilise => logFertilise,
      };

  /// Today / Yesterday / N days ago, as a label on its own.
  String daysAgoLabel(int days) => switch (days) { 0 => today, 1 => yesterday, _ => daysAgo(days) };

  /// The same inside a sentence ("Last spray: today").
  String daysAgoInline(int days) => switch (days) { 0 => todayInline, 1 => yesterdayInline, _ => daysAgo(days) };
}

/// 27 Nov 2026, 14:05 in English; Urdu month names in Urdu.
String formatDateTime(BuildContext context, DateTime d) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final comma = locale == 'ur' ? '، ' : ', ';
  return '${DateFormat.yMMMd(locale).format(d)}$comma${DateFormat.Hm(locale).format(d)}';
}

String formatDate(BuildContext context, DateTime d) =>
    DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag()).format(d);
