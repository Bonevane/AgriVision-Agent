import '../rules/rust_rules.dart';
import '../scan/scan_record.dart';

// What the Advisor is told when the farmer taps "ask about this" on a
// result (UX audit 10.5). Never shown. The farm itself is in the system
// prompt (advisor/prompt.dart) and the get_farm_record tool.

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
