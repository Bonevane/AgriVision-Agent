import '../triage/triage_contract.dart';

/// What the app decided about a photo, as saved in history.
enum ScanKind {
  /// Wheat stripe rust: has rust %, Cobb severity and the mask overlay.
  rust,

  /// Another crop or problem: label + short advice.
  other,

  /// Not usable: not a leaf, or the model wasn't sure. Never saved.
  retake,
}

ScanKind scanKindFor(TriageAction a) => switch (a) {
      TriageAction.runRustPipeline => ScanKind.rust,
      TriageAction.showAdvice => ScanKind.other,
      TriageAction.retake => ScanKind.retake,
    };

class ScanRecord {
  final String id;
  final DateTime createdAt;
  final String photoPath;
  final String? overlayPath;

  final ScanKind kind;
  final String classId;
  final String crop;
  final String labelEn;
  final String labelUr;
  final double confidence;

  /// Rust scans only.
  final double? rustPercent;
  final String? severityLevel;
  final String? cobbLabel;

  final String adviceEn;
  final String adviceUr;

  final double? lat;
  final double? lon;

  /// The triage model was the untrained placeholder: only stripe rust was checked.
  final bool dummyModel;

  /// What the farmer told us for the spray rules (rust scans). Keys from
  /// rust_rules.dart: cropStageKey / VarietyResistance.name.
  final String cropStage;
  final String variety;

  const ScanRecord({
    required this.id,
    required this.createdAt,
    required this.photoPath,
    this.overlayPath,
    required this.kind,
    required this.classId,
    required this.crop,
    required this.labelEn,
    required this.labelUr,
    required this.confidence,
    this.rustPercent,
    this.severityLevel,
    this.cobbLabel,
    this.adviceEn = '',
    this.adviceUr = '',
    this.lat,
    this.lon,
    this.dummyModel = false,
    this.cropStage = 'unknown',
    this.variety = 'unknown',
  });

  bool get hasLocation => lat != null && lon != null;

  Map<String, Object?> toRow() => {
        'id': id,
        'created_at': createdAt.millisecondsSinceEpoch,
        'photo_path': photoPath,
        'overlay_path': overlayPath,
        'kind': kind.name,
        'class_id': classId,
        'crop': crop,
        'label_en': labelEn,
        'label_ur': labelUr,
        'confidence': confidence,
        'rust_percent': rustPercent,
        'severity_level': severityLevel,
        'cobb_label': cobbLabel,
        'advice_en': adviceEn,
        'advice_ur': adviceUr,
        'lat': lat,
        'lon': lon,
        'dummy_model': dummyModel ? 1 : 0,
        'crop_stage': cropStage,
        'variety': variety,
      };

  factory ScanRecord.fromRow(Map<String, Object?> r) => ScanRecord(
        id: r['id'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        photoPath: r['photo_path'] as String,
        overlayPath: r['overlay_path'] as String?,
        kind: ScanKind.values.byName(r['kind'] as String),
        classId: r['class_id'] as String,
        crop: r['crop'] as String,
        labelEn: r['label_en'] as String,
        labelUr: r['label_ur'] as String,
        confidence: (r['confidence'] as num).toDouble(),
        rustPercent: (r['rust_percent'] as num?)?.toDouble(),
        severityLevel: r['severity_level'] as String?,
        cobbLabel: r['cobb_label'] as String?,
        adviceEn: r['advice_en'] as String? ?? '',
        adviceUr: r['advice_ur'] as String? ?? '',
        lat: (r['lat'] as num?)?.toDouble(),
        lon: (r['lon'] as num?)?.toDouble(),
        dummyModel: (r['dummy_model'] as int? ?? 0) == 1,
        cropStage: r['crop_stage'] as String? ?? 'unknown',
        variety: r['variety'] as String? ?? 'unknown',
      );

  ScanRecord copyWith({
    String? id,
    String? photoPath,
    String? overlayPath,
    String? cropStage,
    String? variety,
  }) =>
      ScanRecord(
        id: id ?? this.id,
        createdAt: createdAt,
        photoPath: photoPath ?? this.photoPath,
        overlayPath: overlayPath ?? this.overlayPath,
        kind: kind,
        classId: classId,
        crop: crop,
        labelEn: labelEn,
        labelUr: labelUr,
        confidence: confidence,
        rustPercent: rustPercent,
        severityLevel: severityLevel,
        cobbLabel: cobbLabel,
        adviceEn: adviceEn,
        adviceUr: adviceUr,
        lat: lat,
        lon: lon,
        dummyModel: dummyModel,
        cropStage: cropStage ?? this.cropStage,
        variety: variety ?? this.variety,
      );
}
