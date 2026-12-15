import 'package:sqflite/sqflite.dart';

/// What the farmer did in the field.
enum FarmActivity { spray, irrigate, fertilise }

class FarmLog {
  final int? id;
  final DateTime at;
  final FarmActivity activity;

  /// Spray only: a product id from rust_rules.json, or null for "other / don't know".
  final String? productId;
  final String note;

  /// The scan this was logged from, if any.
  final String? scanId;

  const FarmLog({
    this.id,
    required this.at,
    required this.activity,
    this.productId,
    this.note = '',
    this.scanId,
  });

  Map<String, Object?> toRow() => {
        if (id != null) 'id': id,
        'at': at.millisecondsSinceEpoch,
        'activity': activity.name,
        'product_id': productId,
        'note': note,
        'scan_id': scanId,
      };

  factory FarmLog.fromRow(Map<String, Object?> r) => FarmLog(
        id: r['id'] as int,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        activity: FarmActivity.values.byName(r['activity'] as String),
        productId: r['product_id'] as String?,
        note: r['note'] as String? ?? '',
        scanId: r['scan_id'] as String?,
      );

  /// Whole days from [at] to [now], counting calendar days (sprayed yesterday = 1).
  int daysBefore(DateTime now) {
    final a = DateTime(at.year, at.month, at.day);
    final b = DateTime(now.year, now.month, now.day);
    return b.difference(a).inDays;
  }
}

/// The farm diary: sprays, irrigation and fertiliser, in the scan database.
class FarmLogStore {
  static const table = 'logs';
  static const createSql = '''
    CREATE TABLE $table (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      at INTEGER NOT NULL,
      activity TEXT NOT NULL,
      product_id TEXT,
      note TEXT NOT NULL DEFAULT '',
      scan_id TEXT
    )''';

  final Database db;
  FarmLogStore(this.db);

  Future<FarmLog> add(FarmLog log) async {
    final id = await db.insert(table, log.toRow());
    return FarmLog.fromRow({...log.toRow(), 'id': id});
  }

  /// Newest first.
  Future<List<FarmLog>> list({int limit = 200}) async {
    final rows = await db.query(table, orderBy: 'at DESC, id DESC', limit: limit);
    return rows.map(FarmLog.fromRow).toList();
  }

  /// The most recent spray on or before [now] (future-dated entries are ignored).
  Future<FarmLog?> lastSpray({required DateTime now}) async {
    final endOfToday = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
    final rows = await db.query(
      table,
      where: 'activity = ? AND at < ?',
      whereArgs: [FarmActivity.spray.name, endOfToday],
      orderBy: 'at DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : FarmLog.fromRow(rows.single);
  }

  /// Saves changes to an entry that has an id.
  Future<FarmLog> update(FarmLog log) async {
    await db.update(table, log.toRow(), where: 'id = ?', whereArgs: [log.id]);
    return log;
  }

  Future<void> delete(int id) => db.delete(table, where: 'id = ?', whereArgs: [id]);
}
