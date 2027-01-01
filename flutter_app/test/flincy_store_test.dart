import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:flincy/data/flincy_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  test('imports existing decks, cards and review stats without data loss', () async {
    SharedPreferences.setMockInitialValues({
      'flincy_decks': jsonEncode([
        {
          'id': 'deck-1',
          'name': 'English',
          'description': 'Saved deck',
          'cards': [
            {
              'id': 'card-1',
              'word': 'Reliable',
              'meaning': 'Can be trusted',
              'example': 'A reliable source',
              'due': 1900000000000,
              'interval': 7,
              'ease': 2.7,
              'reviews': 12,
            }
          ],
        }
      ]),
      'reviewed_2027-01-01': 9,
    });
    final store = FlincyStore(
      databaseFactoryOverride: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );

    await store.initialize();
    final decks = await store.loadDecks();
    expect(decks, hasLength(1));
    expect(decks.single['name'], 'English');
    final cards = decks.single['cards'] as List;
    expect(cards.single['word'], 'Reliable');
    expect(cards.single['interval'], 7);
    expect(cards.single['reviews'], 12);
    expect(await store.loadReviewCount('2027-01-01'), 9);

    await store.close();
  });

  test('saves updated data atomically and reloads it', () async {
    SharedPreferences.setMockInitialValues({});
    final store = FlincyStore(
      databaseFactoryOverride: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await store.initialize();
    await store.saveDecks([
      {
        'id': 'new-deck',
        'name': 'Science',
        'description': 'Terms',
        'cards': [
          {'id': 'new-card', 'word': 'Atom', 'meaning': 'Basic unit', 'example': '', 'due': 0, 'interval': 0, 'ease': 2.5, 'reviews': 0}
        ],
      }
    ]);
    final decks = await store.loadDecks();
    expect(decks.single['name'], 'Science');
    expect((decks.single['cards'] as List).single['word'], 'Atom');
    await store.saveDarkMode(true);
    expect(await store.loadDarkMode(), isTrue);
    await store.close();
  });

  test('does not silently replace malformed legacy data', () async {
    SharedPreferences.setMockInitialValues({'flincy_decks': '{broken json'});
    final prefs = await SharedPreferences.getInstance();
    final store = FlincyStore(
      databaseFactoryOverride: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );

    await expectLater(store.initialize(), throwsFormatException);
    expect(prefs.getString('flincy_decks'), '{broken json');
    await store.close();
  });
}
