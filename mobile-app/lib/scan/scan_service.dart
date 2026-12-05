import 'dart:typed_data';

import '../agent/cobb_scale.dart';
import '../field/my_field.dart';
import '../rules/rust_rules.dart';
import '../triage/triage_contract.dart';
import '../vision/rust_pipeline.dart';
import '../vision/scan_photo.dart';
import 'scan_record.dart';
import 'scan_store.dart';

enum ScanStage { checking, measuringRust, saving, done }

/// Both get the same [ScanPhoto], so the photo is decoded once per scan.
typedef Classify = Future<TriageResult> Function(ScanPhoto photo);
typedef MeasureRust = Future<RustPipelineResult> Function(ScanPhoto photo);
typedef Locate = Future<({double lat, double lon})?> Function();

/// One scan, start to finish: triage -> (stripe rust) segmentation + Cobb
/// severity -> save to history.
///
/// Takes functions rather than the model classes so the flow is unit-tested
/// with fakes; FarmerHomeScreen wires in the real TriageClassifier and
/// RustPipeline.
class ScanService {
  final Classify classify;
  final MeasureRust measureRust;
  final ScanStore store;
  final Locate? locate;
  final DateTime Function() now;

  /// The farmer's field (sowing date, variety); null when not set up.
  final Future<MyField?> Function()? field;

  /// Spray rules for the result screen; null hides the spray advice.
  final RustRules? rules;

  ScanService({
    required this.classify,
    required this.measureRust,
    required this.store,
    this.locate,
    this.rules,
    this.field,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  /// Returns the saved record, or an unsaved one with kind [ScanKind.retake].
  Future<ScanRecord> scan(Uint8List photo, {void Function(ScanStage)? onStage}) async {
    final decoded = ScanPhoto(photo);
    try {
      return await _scan(photo, decoded, onStage);
    } finally {
      await decoded.release();
    }
  }

  Future<ScanRecord> _scan(Uint8List photo, ScanPhoto decoded, void Function(ScanStage)? onStage) async {
    final startedAt = now();
    // Location runs alongside the models; a slow or refused fix never blocks a scan.
    final location = _locate();

    onStage?.call(ScanStage.checking);
    final triage = await classify(decoded);

    // The bundled triage model is an untrained placeholder until Zain's lands:
    // its answers are noise, so check every photo for stripe rust instead.
    final action = triage.fromDummyModel ? TriageAction.runRustPipeline : triage.action;
    final kind = scanKindFor(action);
    var label = triage.top;
    if (triage.fromDummyModel) {
      label = triage.ranked.firstWhere((e) => e.label.route == TriageRoute.rustPipeline).label;
    }

    if (kind == ScanKind.retake) {
      onStage?.call(ScanStage.done);
      return _draft(startedAt, triage, label, kind);
    }

    RustPipelineResult? rust;
    CobbScaleSeverity? cobb;
    if (kind == ScanKind.rust) {
      onStage?.call(ScanStage.measuringRust);
      rust = await measureRust(decoded);
      cobb = CobbScaleSeverity.fromRustPercentage(rust.rustPercentage);
    }

    onStage?.call(ScanStage.saving);
    final loc = await location;
    // Stage from the sowing date when "my field" has one; otherwise stage and
    // variety carry over from the last scan, since they rarely change.
    final previous = (await store.list(limit: 1)).firstOrNull;
    final f = await _field();
    final estimated = f?.stageOn(startedAt);
    final variety = f != null && f.variety != 'unknown' ? f.variety : previous?.variety;
    final draft = _draft(startedAt, triage, label, kind,
            rust: rust, cobb: cobb, lat: loc?.lat, lon: loc?.lon)
        .copyWith(cropStage: estimated != null ? cropStageKey(estimated) : previous?.cropStage, variety: variety);
    final saved = await store.save(draft, photo, overlayPng: rust?.overlayPng);
    onStage?.call(ScanStage.done);
    return saved;
  }

  Future<MyField?> _field() async {
    try {
      return await field?.call();
    } catch (_) {
      return null;
    }
  }

  Future<({double lat, double lon})?> _locate() async {
    try {
      return await locate?.call();
    } catch (_) {
      return null;
    }
  }

  ScanRecord _draft(
    DateTime at,
    TriageResult t,
    TriageLabel label,
    ScanKind kind, {
    RustPipelineResult? rust,
    CobbScaleSeverity? cobb,
    double? lat,
    double? lon,
  }) =>
      ScanRecord(
        id: '',
        createdAt: at,
        photoPath: '',
        kind: kind,
        classId: label.id,
        crop: label.crop,
        labelEn: label.en,
        labelUr: label.ur,
        confidence: t.fromDummyModel ? 0 : t.confidence,
        rustPercent: rust?.rustPercentage,
        severityLevel: cobb?.level,
        cobbLabel: cobb?.combinedLabel,
        adviceEn: _withCheckNote(t.advice?.en ?? '', t.advice, _uncheckedEn),
        adviceUr: _withCheckNote(t.advice?.ur ?? '', t.advice, _uncheckedUr),
        lat: lat,
        lon: lon,
        dummyModel: t.fromDummyModel,
      );
}

const _uncheckedEn = 'General guidance, not yet checked by an agronomist.';
const _uncheckedUr = 'یہ عام رہنمائی ہے، ابھی کسی زرعی ماہر نے اس کی جانچ نہیں کی۔';

/// Advice cards are drafts until an agronomist signs them off (checked_by in
/// advice.json); the farmer is told so on the card.
String _withCheckNote(String text, TriageAdvice? a, String note) =>
    text.isEmpty || (a?.checkedBy.isNotEmpty ?? false) ? text : '$text\n\n$note';
