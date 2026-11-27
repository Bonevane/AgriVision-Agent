import 'dart:typed_data';

import '../agent/cobb_scale.dart';
import '../rules/rust_rules.dart';
import '../triage/triage_contract.dart';
import '../vision/rust_pipeline.dart';
import 'scan_record.dart';
import 'scan_store.dart';

enum ScanStage { checking, measuringRust, saving, done }

typedef Classify = Future<TriageResult> Function(Uint8List photo);
typedef MeasureRust = Future<RustPipelineResult> Function(Uint8List photo);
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

  /// Spray rules for the result screen; null hides the spray advice.
  final RustRules? rules;

  ScanService({
    required this.classify,
    required this.measureRust,
    required this.store,
    this.locate,
    this.rules,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  /// Returns the saved record, or an unsaved one with kind [ScanKind.retake].
  Future<ScanRecord> scan(Uint8List photo, {void Function(ScanStage)? onStage}) async {
    final startedAt = now();
    // Location runs alongside the models; a slow or refused fix never blocks a scan.
    final location = _locate();

    onStage?.call(ScanStage.checking);
    final triage = await classify(photo);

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
      rust = await measureRust(photo);
      cobb = CobbScaleSeverity.fromRustPercentage(rust.rustPercentage);
    }

    onStage?.call(ScanStage.saving);
    final loc = await location;
    // Stage and variety rarely change between scans: start from the last ones.
    final previous = (await store.list(limit: 1)).firstOrNull;
    final draft = _draft(startedAt, triage, label, kind,
            rust: rust, cobb: cobb, lat: loc?.lat, lon: loc?.lon)
        .copyWith(cropStage: previous?.cropStage, variety: previous?.variety);
    final saved = await store.save(draft, photo, overlayPng: rust?.overlayPng);
    onStage?.call(ScanStage.done);
    return saved;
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
        adviceEn: t.advice?.en ?? '',
        adviceUr: t.advice?.ur ?? '',
        lat: lat,
        lon: lon,
        dummyModel: t.fromDummyModel,
      );
}
