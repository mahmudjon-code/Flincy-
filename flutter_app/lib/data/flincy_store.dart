import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Local-first persistence for Flincy. The legacy SharedPreferences payload is
/// imported once, inside a SQLite transaction, and is never deleted.
class FlincyStore {
  FlincyStore({DatabaseFactory? databaseFactoryOverride, String? databasePath})
      : _factory = databaseFactoryOverride ?? databaseFactory,
        _databasePath = databasePath;

  static final FlincyStore instance = FlincyStore();

  static const _databaseName = 'flincy.db';
  static const _databaseVersion = 1;
  static const _migrationKey = 'legacy_shared_preferences_imported';

  final DatabaseFactory _factory;
  final String? _databasePath;
  Database? _database;
  Future<void>? _initializing;

  Future<void> initialize() async {
    if (_database != null) return;
    final pending = _initializing;
    if (pending != null) return pending;
    final future = _openAndMigrate();
    _initializing = future;
    try {
      await future;
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> _openAndMigrate() async {
    final path = _databasePath ?? p.join(await getDatabasesPath(), _databaseName);
    final db = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _databaseVersion,
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE decks (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              description TEXT NOT NULL,
              position INTEGER NOT NULL
            )
          ''');
          await database.execute('''
            CREATE TABLE cards (
              id TEXT PRIMARY KEY,
              deck_id TEXT NOT NULL,
              word TEXT NOT NULL,
              meaning TEXT NOT NULL,
              example TEXT NOT NULL,
              due INTEGER NOT NULL,
              interval_days INTEGER NOT NULL,
              ease REAL NOT NULL,
              reviews INTEGER NOT NULL,
              position INTEGER NOT NULL,
              FOREIGN KEY(deck_id) REFERENCES decks(id) ON DELETE CASCADE
            )
          ''');
          await database.execute('CREATE INDEX cards_deck_position ON cards(deck_id, position)');
          await database.execute('CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          await database.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          await database.execute('CREATE TABLE daily_stats (day_key TEXT PRIMARY KEY, reviewed INTEGER NOT NULL)');
        },
      ),
    );
    try {
      await _importLegacyData(db);
      _database = db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  Future<void> _importLegacyData(Database db) async {
    await db.transaction((txn) async {
      final marker = await txn.query(
        'app_meta',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [_migrationKey],
        limit: 1,
      );
      if (marker.isNotEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString('flincy_decks');
      if (legacy == null) {
        await _insertDeck(txn, {
          'id': 'starter',
          'name': 'Everyday English',
          'description': 'Useful words for daily communication',
          'cards': [
            {'id': 'a', 'word': 'Curious', 'meaning': 'Eager to learn or know something.', 'example': 'I am curious about science.'},
            {'id': 'b', 'word': 'Reliable', 'meaning': 'Able to be trusted or depended on.', 'example': 'A reliable teammate keeps promises.'},
            {'id': 'c', 'word': 'Improve', 'meaning': 'To make something better.', 'example': 'Practice helps you improve.'},
          ],
        }, 0);
      } else {
        final decoded = jsonDecode(legacy);
        if (decoded is! List) {
          throw const FormatException('Saved Flincy decks are not a valid list. Original data has been preserved.');
        }
        for (var i = 0; i < decoded.length; i++) {
          final value = decoded[i];
          if (value is! Map) {
            throw const FormatException('A saved Flincy deck is invalid. Original data has been preserved.');
          }
          await _insertDeck(txn, Map<String, dynamic>.from(value), i);
        }
      }

      for (final key in prefs.getKeys()) {
        if (!key.startsWith('reviewed_')) continue;
        final count = prefs.getInt(key);
        if (count != null) {
          await txn.insert('daily_stats', {
            'day_key': key.substring('reviewed_'.length),
            'reviewed': count,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await txn.insert('app_meta', {'key': _migrationKey, 'value': '1'});
    });
  }

  Future<void> _insertDeck(Transaction txn, Map<String, dynamic> deck, int position) async {
    final id = deck['id']?.toString();
    final name = deck['name']?.toString();
    if (id == null || id.isEmpty || name == null || name.isEmpty) {
      throw const FormatException('A saved Flincy deck is missing its ID or name. Original data has been preserved.');
    }
    await txn.insert('decks', {
      'id': id,
      'name': name,
      'description': deck['description']?.toString() ?? '',
      'position': position,
    });
    final cards = deck['cards'];
    if (cards is! List) {
      if (cards == null) return;
      throw const FormatException('A saved Flincy deck contains invalid cards. Original data has been preserved.');
    }
    for (var i = 0; i < cards.length; i++) {
      final value = cards[i];
      if (value is! Map) {
        throw const FormatException('A saved Flincy card is invalid. Original data has been preserved.');
      }
      final card = Map<String, dynamic>.from(value);
      final cardId = card['id']?.toString();
      final word = card['word']?.toString();
      final meaning = card['meaning']?.toString();
      if (cardId == null || cardId.isEmpty || word == null || meaning == null) {
        throw const FormatException('A saved Flincy card is missing required data. Original data has been preserved.');
      }
      await txn.insert('cards', {
        'id': cardId,
        'deck_id': id,
        'word': word,
        'meaning': meaning,
        'example': card['example']?.toString() ?? '',
        'due': _asInt(card['due'], 0),
        'interval_days': _asInt(card['interval'], 0),
        'ease': _asDouble(card['ease'], 2.5),
        'reviews': _asInt(card['reviews'], 0),
        'position': i,
      });
    }
  }

  static int _asInt(dynamic value, int fallback) => value is num ? value.toInt() : fallback;
  static double _asDouble(dynamic value, double fallback) => value is num ? value.toDouble() : fallback;

  Future<Database> _readyDatabase() async {
    await initialize();
    return _database!;
  }

  Future<List<Map<String, dynamic>>> loadDecks() async {
    final db = await _readyDatabase();
    final rows = await db.query('decks', orderBy: 'position ASC');
    final result = <Map<String, dynamic>>[];
    for (final row in rows) {
      final cardRows = await db.query(
        'cards',
        where: 'deck_id = ?',
        whereArgs: [row['id']],
        orderBy: 'position ASC',
      );
      result.add({
        'id': row['id'],
        'name': row['name'],
        'description': row['description'],
        'cards': cardRows.map((card) => <String, dynamic>{
          'id': card['id'],
          'word': card['word'],
          'meaning': card['meaning'],
          'example': card['example'],
          'due': card['due'],
          'interval': card['interval_days'],
          'ease': card['ease'],
          'reviews': card['reviews'],
        }).toList(),
      });
    }
    return result;
  }

  /// Replaces the snapshot atomically: a failed write leaves the previous
  /// complete collection intact rather than partially saving it.
  Future<void> saveDecks(List<Map<String, dynamic>> decks) async {
    final db = await _readyDatabase();
    await db.transaction((txn) async {
      await txn.delete('cards');
      await txn.delete('decks');
      for (var i = 0; i < decks.length; i++) {
        await _insertDeck(txn, decks[i], i);
      }
    });
  }

  Future<int> loadReviewCount(String dayKey) async {
    final db = await _readyDatabase();
    final rows = await db.query('daily_stats', columns: ['reviewed'], where: 'day_key = ?', whereArgs: [dayKey], limit: 1);
    return rows.isEmpty ? 0 : _asInt(rows.first['reviewed'], 0);
  }

  Future<void> saveReviewCount(String dayKey, int count) async {
    final db = await _readyDatabase();
    await db.insert('daily_stats', {'day_key': dayKey, 'reviewed': count}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Commits the review schedule and its daily counter as one transaction.
  Future<void> saveProgress(List<Map<String, dynamic>> decks, String dayKey, int count) async {
    final db = await _readyDatabase();
    await db.transaction((txn) async {
      await txn.delete('cards');
      await txn.delete('decks');
      for (var i = 0; i < decks.length; i++) {
        await _insertDeck(txn, decks[i], i);
      }
      await txn.insert('daily_stats', {'day_key': dayKey, 'reviewed': count}, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<bool?> loadDarkMode() async {
    final db = await _readyDatabase();
    final rows = await db.query('settings', columns: ['value'], where: 'key = ?', whereArgs: ['theme.dark'], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] == 'true';
  }

  Future<void> saveDarkMode(bool enabled) async {
    final db = await _readyDatabase();
    await db.insert('settings', {'key': 'theme.dark', 'value': enabled.toString()}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    _initializing = null;
    await db?.close();
  }
}
