import '../field/my_field.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../scan/scan_record.dart';

/// Plain-English notes for the Advisor's prompt, so it answers about this
/// farm without the farmer explaining it (UX audit 10.5). Never shown.

String _days(int d) => d == 0 ? 'today' : (d == 1 ? 'yesterday' : '$d days ago');

/// Sowing date, stage, variety, area, the last spray and the last scan.
String describeFarm({
  MyField? field,
  FarmLog? lastSpray,
  ScanRecord? lastScan,
  RustRules? rules,
  required DateTime now,
}) {
  final parts = <String>[];
  final f = field;
  if (f != null) {
    final stage = f.stageOn(now);
    if (f.sownOn != null && stage != null) {
      parts.add('Wheat sown ${_days(f.daysSinceSowing(now)!)}, so the crop is probably at the '
          '${cropStageKey(stage).replaceAll('_', ' ')} stage.');
    }
    final v = rules?.variety(f.variety);
    if (v != null) parts.add('Variety ${v.en} (${v.resistance.name} to yellow rust).');
    parts.add('Area ${f.acres} acres.');
  }
  final s = lastSpray;
  if (s != null) {
    final p = rules?.product(s.productId);
    parts.add('Last fungicide spray ${_days(s.daysBefore(now))}'
        '${p == null ? '' : ' with ${p.brands.isEmpty ? p.active : p.brands.first} (${p.active})'}.');
  } else {
    parts.add('No fungicide spray logged this season.');
  }
  final r = lastScan;
  if (r != null) {
    final d = DateTime(now.year, now.month, now.day).difference(DateTime(r.createdAt.year, r.createdAt.month, r.createdAt.day)).inDays;
    parts.add('Last leaf scan ${_days(d)}: ${_scanResult(r)}.');
  }
  return parts.join(' ');
}

String _scanResult(ScanRecord r) => switch (r.kind) {
      ScanKind.rust => (r.rustPercent ?? 0) == 0
          ? 'no stripe rust found'
          : 'stripe (yellow) rust on about ${r.rustPercent!.toStringAsFixed(0)}% of the leaf'
              '${r.cobbLabel == null ? '' : ' (Cobb ${r.cobbLabel})'}',
      ScanKind.other => r.labelEn,
      ScanKind.retake => 'photo unclear',
    };

/// One scan and the app's spray advice for it, for "ask about this".
String describeScan(ScanRecord r, RustAdvice? advice) {
  final b = StringBuffer('The farmer is looking at a leaf scan: ${_scanResult(r)}.');
  if (advice != null) {
    final decision = switch (advice.decision) {
      SprayDecision.spray => 'spray',
      SprayDecision.monitor => 'do not spray yet, keep watching',
      SprayDecision.noSpray => 'no spray needed',
    };
    b.write(' The app\'s spray advice (fixed rules, do not contradict it): $decision. ${advice.rule.en}');
    if (advice.products.isNotEmpty) {
      final p = advice.products.first;
      b.write(' Suggested fungicide: ${p.brands.isEmpty ? p.active : p.brands.first} (${p.active}), '
          '${p.amount} ${p.unit} per acre.');
    }
  }
  return b.toString();
}
