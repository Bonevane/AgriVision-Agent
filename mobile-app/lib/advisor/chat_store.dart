import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../rules/rust_rules.dart';
import '../rules/rust_weather.dart';
import 'advisor.dart';
import 'tools.dart';

/// One tool the Advisor ran for a reply.
class ChatStep {
  final String tool;
  bool done = false;
  bool failed = false;

  /// get_weather could not read the phone's location (not saved; this session only).
  bool needsLocation = false;
  ChatStep(this.tool, {this.done = false, this.failed = false});
}

/// A bubble in the Advisor chat: the farmer's question or the Advisor's reply.
class ChatMessage {
  final bool fromFarmer;
  final String text;
  final Uint8List? image;

  /// Where [image] is saved, once it is.
  String? imagePath;

  // Advisor replies only.
  final steps = <ChatStep>[];
  AdvisorAnswer? answer;
  AdvisorFailure? failure;

  /// What was asked (shown text, photo, hidden context), to ask again after a failure.
  final (String, Uint8List?, String?)? asked;

  ChatMessage.farmer(this.text, {this.image, this.imagePath})
      : fromFarmer = true,
        asked = null;
  ChatMessage.advisor({this.asked, this.answer})
      : fromFarmer = false,
        text = '',
        image = null;

  bool get working => !fromFarmer && answer == null && failure == null;
}

/// A saved conversation in the "Past conversations" list.
class ChatSummary {
  final String id;
  final String title;
  final DateTime updatedAt;
  const ChatSummary({required this.id, required this.title, required this.updatedAt});
}

/// The farmer's Advisor conversations, saved on the phone: two tables in the
/// scans database, photos and rust overlays as files in [dir].
class ChatStore {
  static const chatsTable = 'chats';
  static const messagesTable = 'chat_messages';
  static const createSql = [
    '''
    CREATE TABLE $chatsTable (
      id TEXT PRIMARY KEY,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      title TEXT NOT NULL
    )''',
    '''
    CREATE TABLE $messagesTable (
      chat_id TEXT NOT NULL,
      seq INTEGER NOT NULL,
      from_farmer INTEGER NOT NULL,
      text TEXT NOT NULL,
      image_path TEXT,
      data TEXT NOT NULL DEFAULT '{}',
      PRIMARY KEY (chat_id, seq)
    )''',
  ];

  final Database db;
  final Directory dir;
  ChatStore(this.db, this.dir);

  /// Newest first.
  Future<List<ChatSummary>> list({int limit = 200}) async {
    final rows = await db.query(chatsTable, orderBy: 'updated_at DESC', limit: limit);
    return [
      for (final r in rows)
        ChatSummary(
          id: r['id'] as String,
          title: r['title'] as String,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
        ),
    ];
  }

  /// Saves [messages] as conversation [id] (a new id if null) and returns the
  /// id. Replies still being written are left out.
  Future<String> save(String? id, List<ChatMessage> messages, {DateTime? now}) async {
    final at = (now ?? DateTime.now());
    final chatId = id ?? at.microsecondsSinceEpoch.toString();
    final done = messages.where((m) => !m.working).toList();
    if (done.isEmpty) return chatId;
    await dir.create(recursive: true);

    final rows = <Map<String, Object?>>[];
    for (final (i, m) in done.indexed) {
      if (m.image != null && m.imagePath == null) {
        final f = File(p.join(dir.path, '${chatId}_${at.microsecondsSinceEpoch}_$i.jpg'));
        await f.writeAsBytes(m.image!, flush: true);
        m.imagePath = f.path;
      }
      rows.add({
        'chat_id': chatId,
        'seq': i,
        'from_farmer': m.fromFarmer ? 1 : 0,
        'text': m.text,
        'image_path': m.imagePath,
        'data': m.fromFarmer ? '{}' : jsonEncode(await _replyJson(chatId, m)),
      });
    }
    final first = done.firstWhere((m) => m.fromFarmer, orElse: () => done.first);
    await db.transaction((t) async {
      final exists = (await t.query(chatsTable, where: 'id = ?', whereArgs: [chatId])).isNotEmpty;
      if (exists) {
        await t.update(chatsTable, {'updated_at': at.millisecondsSinceEpoch}, where: 'id = ?', whereArgs: [chatId]);
      } else {
        await t.insert(chatsTable, {
          'id': chatId,
          'created_at': at.millisecondsSinceEpoch,
          'updated_at': at.millisecondsSinceEpoch,
          'title': _title(first.text),
        });
      }
      await t.delete(messagesTable, where: 'chat_id = ?', whereArgs: [chatId]);
      for (final r in rows) {
        await t.insert(messagesTable, r);
      }
    });
    await _removeUnused(chatId, done);
    return chatId;
  }

  /// The conversation's messages; cards whose rule or product is no longer in
  /// [rules] are left out.
  Future<List<ChatMessage>> load(String id, RustRules rules) async {
    final rows = await db.query(messagesTable, where: 'chat_id = ?', whereArgs: [id], orderBy: 'seq');
    final out = <ChatMessage>[];
    ChatMessage? lastFarmer;
    for (final r in rows) {
      if (r['from_farmer'] == 1) {
        final path = r['image_path'] as String?;
        final m = ChatMessage.farmer(r['text'] as String, image: await _read(path), imagePath: path);
        out.add(lastFarmer = m);
        continue;
      }
      final j = jsonDecode(r['data'] as String) as Map<String, dynamic>;
      final failure = AdvisorFailure.values.where((f) => f.name == j['failure']).firstOrNull;
      final m = ChatMessage.advisor(
        asked: lastFarmer == null ? null : (lastFarmer.text, lastFarmer.image, j['extra'] as String?),
        answer: j['answer'] == null ? null : await _answer(j['answer'] as Map<String, dynamic>, rules),
      );
      m.failure = failure ?? (m.answer == null ? AdvisorFailure.model : null);
      for (final s in (j['steps'] as List? ?? const [])) {
        final step = s as Map<String, dynamic>;
        m.steps.add(ChatStep(step['tool'] as String, done: true, failed: step['failed'] == true));
      }
      out.add(m);
    }
    return out;
  }

  /// What the Advisor should remember of [messages]: each answered question.
  static List<Exchange> exchanges(List<ChatMessage> messages) => [
        for (var i = 1; i < messages.length; i++)
          if (messages[i - 1].fromFarmer && messages[i].answer != null)
            Exchange(messages[i - 1].text, messages[i].answer!.text),
      ];

  Future<void> delete(String id) async {
    await db.transaction((t) async {
      await t.delete(messagesTable, where: 'chat_id = ?', whereArgs: [id]);
      await t.delete(chatsTable, where: 'id = ?', whereArgs: [id]);
    });
    await _removeUnused(id, const []);
  }

  static String _title(String text) {
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= 80 ? t : '${t.substring(0, 79)}…';
  }

  /// Deletes this conversation's files that [kept] no longer points to.
  Future<void> _removeUnused(String chatId, List<ChatMessage> kept) async {
    if (!await dir.exists()) return;
    final used = <String>{
      for (final m in kept) ...[
        if (m.imagePath != null) m.imagePath!,
        for (final c in m.answer?.cards ?? const <AdvisorCard>[])
          if (c is PhotoCard && _overlayPaths[c] != null) _overlayPaths[c]!,
      ],
    };
    await for (final f in dir.list()) {
      if (f is File && p.basename(f.path).startsWith('${chatId}_') && !used.contains(f.path)) {
        await f.delete();
      }
    }
  }

  /// Where each photo card's overlay was saved (so it is written once).
  final _overlayPaths = Expando<String>();

  Future<Map<String, Object?>> _replyJson(String chatId, ChatMessage m) async => {
        'steps': [
          for (final s in m.steps) {'tool': s.tool, if (s.failed) 'failed': true},
        ],
        if (m.failure != null) 'failure': m.failure!.name,
        if (m.asked?.$3 != null) 'extra': m.asked!.$3,
        if (m.answer != null) 'answer': await _answerJson(chatId, m.answer!),
      };

  Future<Map<String, Object?>> _answerJson(String chatId, AdvisorAnswer a) async => {
        'text': a.text,
        'sources': [
          for (final s in a.sources) {'id': s.id, 'topic': s.topic, 'source': s.source, 'text': s.text},
        ],
        'cards': [for (final c in a.cards) await _cardJson(chatId, c)],
        if (a.unverifiedAmounts.isNotEmpty) 'unverified': a.unverifiedAmounts,
        if (a.steps.isNotEmpty) 'tools': a.steps,
      };

  Future<Map<String, Object?>> _cardJson(String chatId, AdvisorCard c) async => switch (c) {
        SprayCard(:final advice) => {'type': 'spray', 'advice': _adviceJson(advice)},
        WeatherCard(:final risk, :final days) => {
            'type': 'weather',
            'risk': risk.name,
            'days': [
              for (final d in days)
                {
                  'day': d.day.millisecondsSinceEpoch,
                  'min': d.minC,
                  'max': d.maxC,
                  'rain': d.rainMm,
                  'chance': d.rainChance,
                },
            ],
          },
        PhotoCard(:final overlayPng, :final rustPercent, :final advice) => {
            'type': 'photo',
            'overlay': await _saveOverlay(chatId, c, overlayPng),
            'percent': rustPercent,
            if (advice != null) 'advice': _adviceJson(advice),
          },
      };

  Future<String?> _saveOverlay(String chatId, PhotoCard c, Uint8List? png) async {
    if (png == null || png.isEmpty) return null;
    final known = _overlayPaths[c];
    if (known != null && await File(known).exists()) return known;
    final f = File(p.join(dir.path, '${chatId}_${DateTime.now().microsecondsSinceEpoch}_overlay.png'));
    await f.writeAsBytes(png, flush: true);
    return _overlayPaths[c] = f.path;
  }

  static Map<String, Object?> _adviceJson(RustAdvice a) => {
        'rule': a.rule.id,
        'notes': [for (final n in a.notes) n.id],
        'products': [for (final p in a.products) p.id],
        'reviewed': a.reviewed,
      };

  static RustAdvice? _advice(Map<String, dynamic>? j, RustRules rules) {
    if (j == null) return null;
    final rule = rules.rules.where((r) => r.id == j['rule']).firstOrNull;
    if (rule == null) return null;
    final products = <FungicideOption>[];
    for (final id in (j['products'] as List).cast<String>()) {
      final p = rules.products.where((p) => p.id == id).firstOrNull;
      if (p == null) return null;
      products.add(p);
    }
    return RustAdvice(
      rule: rule,
      notes: [for (final id in (j['notes'] as List).cast<String>()) ?rules.notes[id]],
      products: products,
      reviewed: j['reviewed'] == true,
    );
  }

  Future<AdvisorAnswer> _answer(Map<String, dynamic> j, RustRules rules) async {
    final cards = <AdvisorCard>[];
    for (final c in (j['cards'] as List).cast<Map<String, dynamic>>()) {
      switch (c['type']) {
        case 'spray':
          final advice = _advice(c['advice'] as Map<String, dynamic>?, rules);
          if (advice != null) cards.add(SprayCard(advice));
        case 'weather':
          cards.add(WeatherCard(
            WeatherRisk.values.where((r) => r.name == c['risk']).firstOrNull ?? WeatherRisk.unknown,
            [
              for (final d in (c['days'] as List).cast<Map<String, dynamic>>())
                DayForecast(
                  day: DateTime.fromMillisecondsSinceEpoch(d['day'] as int),
                  minC: (d['min'] as num?)?.toDouble(),
                  maxC: (d['max'] as num?)?.toDouble(),
                  rainMm: (d['rain'] as num?)?.toDouble(),
                  rainChance: d['chance'] as int?,
                ),
            ],
          ));
        case 'photo':
          final path = c['overlay'] as String?;
          final card = PhotoCard(
            overlayPng: await _read(path),
            rustPercent: (c['percent'] as num).toDouble(),
            advice: _advice(c['advice'] as Map<String, dynamic>?, rules),
          );
          if (path != null) _overlayPaths[card] = path;
          cards.add(card);
      }
    }
    return AdvisorAnswer(
      text: j['text'] as String,
      sources: [
        for (final s in (j['sources'] as List).cast<Map<String, dynamic>>())
          GuideHit(
            id: s['id'] as String,
            topic: s['topic'] as String,
            source: s['source'] as String,
            text: s['text'] as String,
          ),
      ],
      cards: cards,
      unverifiedAmounts: (j['unverified'] as List?)?.cast<String>() ?? const [],
      steps: (j['tools'] as List?)?.cast<String>() ?? const [],
    );
  }

  static Future<Uint8List?> _read(String? path) async {
    if (path == null) return null;
    final f = File(path);
    return await f.exists() ? f.readAsBytes() : null;
  }
}
