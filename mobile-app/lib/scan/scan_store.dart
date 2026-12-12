import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../advisor/chat_store.dart';
import '../logs/farm_log.dart';
import 'scan_record.dart';

/// Scan history: one SQLite table, with the photo and rust overlay saved as
/// files next to it (`<app documents>/scans/`). Everything stays on the phone.
class ScanStore {
  static const _table = 'scans';
  static const _version = 4;

  final Database db;
  final Directory dir;

  /// The farm diary lives in the same database.
  final FarmLogStore logs;

  /// So do the Advisor's saved conversations (their photos in `chats/`).
  final ChatStore chats;

  ScanStore._(this.db, this.dir)
      : logs = FarmLogStore(db),
        chats = ChatStore(db, Directory(p.join(dir.path, 'chats')));

  /// [dir] and [factory] are for tests; the app uses the defaults.
  static Future<ScanStore> open({Directory? dir, DatabaseFactory? factory}) async {
    final root = dir ?? Directory(p.join((await getApplicationDocumentsDirectory()).path, 'scans'));
    await root.create(recursive: true);
    final db = await (factory ?? databaseFactory).openDatabase(
      p.join(root.path, 'scans.db'),
      options: OpenDatabaseOptions(
        version: _version,
        onCreate: (db, _) async {
          await db.execute(FarmLogStore.createSql);
          for (final sql in ChatStore.createSql) {
            await db.execute(sql);
          }
          await db.execute('''
          CREATE TABLE $_table (
            id TEXT PRIMARY KEY,
            created_at INTEGER NOT NULL,
            photo_path TEXT NOT NULL,
            overlay_path TEXT,
            kind TEXT NOT NULL,
            class_id TEXT NOT NULL,
            crop TEXT NOT NULL,
            label_en TEXT NOT NULL,
            label_ur TEXT NOT NULL,
            confidence REAL NOT NULL,
            rust_percent REAL,
            severity_level TEXT,
            cobb_label TEXT,
            advice_en TEXT NOT NULL DEFAULT '',
            advice_ur TEXT NOT NULL DEFAULT '',
            lat REAL,
            lon REAL,
            dummy_model INTEGER NOT NULL DEFAULT 0,
            crop_stage TEXT NOT NULL DEFAULT 'unknown',
            variety TEXT NOT NULL DEFAULT 'unknown'
          )''');
        },
        onUpgrade: (db, from, _) async {
          if (from < 2) {
            await db.execute("ALTER TABLE $_table ADD COLUMN crop_stage TEXT NOT NULL DEFAULT 'unknown'");
            await db.execute("ALTER TABLE $_table ADD COLUMN variety TEXT NOT NULL DEFAULT 'unknown'");
          }
          if (from < 3) await db.execute(FarmLogStore.createSql);
          if (from < 4) {
            for (final sql in ChatStore.createSql) {
              await db.execute(sql);
            }
          }
        },
      ),
    );
    return ScanStore._(db, root);
  }

  /// Saves the photo (and overlay, for rust) as files and the record as a row.
  /// The record's id and paths are filled in here.
  Future<ScanRecord> save(ScanRecord draft, Uint8List photo, {Uint8List? overlayPng}) async {
    final id = draft.createdAt.microsecondsSinceEpoch.toString();
    final photoFile = File(p.join(dir.path, '$id.jpg'));
    await photoFile.writeAsBytes(photo, flush: true);
    String? overlayPath;
    if (overlayPng != null) {
      final f = File(p.join(dir.path, '${id}_overlay.png'));
      await f.writeAsBytes(overlayPng, flush: true);
      overlayPath = f.path;
    }
    final record = draft.copyWith(id: id, photoPath: photoFile.path, overlayPath: overlayPath);
    await db.insert(_table, record.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    return record;
  }

  /// Newest first.
  Future<List<ScanRecord>> list({int limit = 200}) async {
    final rows = await db.query(_table, orderBy: 'created_at DESC', limit: limit);
    return rows.map(ScanRecord.fromRow).toList();
  }

  Future<ScanRecord?> get(String id) async {
    final rows = await db.query(_table, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : ScanRecord.fromRow(rows.single);
  }

  /// Saves the crop stage / variety the farmer picked on the result screen.
  Future<void> updateContext(String id, {required String cropStage, required String variety}) =>
      db.update(_table, {'crop_stage': cropStage, 'variety': variety}, where: 'id = ?', whereArgs: [id]);

  Future<void> delete(String id) async {
    final r = await get(id);
    if (r == null) return;
    await db.delete(_table, where: 'id = ?', whereArgs: [id]);
    for (final path in [r.photoPath, r.overlayPath]) {
      if (path == null) continue;
      final f = File(path);
      if (await f.exists()) await f.delete();
    }
  }

  Future<void> close() => db.close();
}
