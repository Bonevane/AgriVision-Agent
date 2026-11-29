import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rules/rust_rules.dart';

/// The farmer's field, asked once (UX audit 1.4): sowing date, variety and
/// area. New scans take their crop stage from the sowing date and their
/// variety from here, so the result screen rarely has to ask.
@immutable
class MyField {
  final DateTime? sownOn;

  /// A variety id from rust_rules.json, 'other' or 'unknown'.
  final String variety;
  final int acres;

  const MyField({this.sownOn, this.variety = 'unknown', this.acres = 1});

  int? daysSinceSowing(DateTime now) => sownOn == null ? null : _days(sownOn!, now);

  /// The estimated stage on [day], or null without a sowing date or once the
  /// season is over.
  CropStage? stageOn(DateTime day) => sownOn == null ? null : estimateCropStage(sownOn!, day);

  /// True when a sowing date is set but it belongs to a finished season.
  bool seasonOver(DateTime now) => sownOn != null && stageOn(now) == null;

  MyField copyWith({DateTime? sownOn, String? variety, int? acres}) =>
      MyField(sownOn: sownOn ?? this.sownOn, variety: variety ?? this.variety, acres: acres ?? this.acres);

  Map<String, dynamic> toJson() => {if (sownOn != null) 'sown_on': _ymd(sownOn!), 'variety': variety, 'acres': acres};

  factory MyField.fromJson(Map<String, dynamic> j) => MyField(
    sownOn: j['sown_on'] == null ? null : DateTime.parse(j['sown_on'] as String),
    variety: j['variety'] as String? ?? 'unknown',
    acres: (j['acres'] as num?)?.toInt() ?? 1,
  );

  @override
  bool operator ==(Object other) =>
      other is MyField && other.sownOn == sownOn && other.variety == variety && other.acres == acres;

  @override
  int get hashCode => Object.hash(sownOn, variety, acres);
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

int _days(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Days after sowing at which each stage starts, for irrigated wheat in
/// Punjab sown in November (emergence in about a week, ears out in early
/// March, harvest in late April). Approximate calendar values, not growing
/// degree days: they are for the agronomist to check, and the farmer can
/// always correct the stage on a result.
const cropStageStartDays = <(CropStage, int)>[
  (CropStage.tillering, 0),
  (CropStage.jointing, 65),
  (CropStage.flagLeaf, 90),
  (CropStage.heading, 105),
  (CropStage.grainFill, 118),
  (CropStage.ripening, 145),
];

/// Late-sown wheat meets warmer weather sooner and runs through the stages
/// faster: crops sown after this day of December use [lateSowingFactor].
const lateSowingAfterDecember = 10;
const lateSowingFactor = 0.85;

/// After this many days the crop is harvested: a new sowing date is needed.
const seasonDays = 185;

/// The crop stage [day] falls in for wheat sown on [sown]; null before
/// sowing or after the season.
CropStage? estimateCropStage(DateTime sown, DateTime day) {
  final das = _days(sown, day);
  if (das < 0) return null;
  final late = (sown.month == 12 && sown.day > lateSowingAfterDecember) || sown.month == 1;
  final f = late ? lateSowingFactor : 1.0;
  if (das > seasonDays * f) return null;
  var stage = CropStage.tillering;
  for (final (s, start) in cropStageStartDays) {
    if (das >= start * f) stage = s;
  }
  return stage;
}

/// The sowing month choices for the season that contains [now]: October to
/// January. Before August, the season started the previous October.
List<DateTime> sowingMonths(DateTime now) {
  final y = now.month >= 8 ? now.year : now.year - 1;
  return [DateTime(y, 10), DateTime(y, 11), DateTime(y, 12), DateTime(y + 1, 1)];
}

/// Remembers [MyField] between launches (shared preferences).
class MyFieldController extends ValueNotifier<MyField?> {
  static const prefsKey = 'my_field_v1';

  MyFieldController([super.value]);

  static Future<MyFieldController> load() async => MyFieldController(await read());

  static Future<MyField?> read() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(prefsKey);
      return s == null ? null : MyField.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(MyField f) async {
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, jsonEncode(f.toJson()));
    } catch (_) {}
  }

  Future<void> save(MyField f) async {
    value = f;
    await write(f);
  }
}
