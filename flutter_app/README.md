# Flincy — Flutter edition

Native, offline-first vocabulary learning app built with Flutter.

## Core features
- Create and organize vocabulary decks
- Add, edit, and remove flashcards
- Review mode with Again / Hard / Good / Easy ratings
- Adaptive review intervals and due-card queue
- Daily review target and progress dashboard
- Light and dark themes

## Reliability and local data
- SQLite is the primary local data store; core learning features do not require internet.
- Existing SharedPreferences decks and daily review counters are imported once during the first database initialization.
- The legacy preferences payload is not deleted during migration.
- Deck/card updates use database transactions; review scheduling and its daily counter are committed together.
- A failed or malformed migration is reported in the app instead of silently replacing the user's saved collection.
- Startup and local data loading have time limits and a retryable error state.

## Build and verify
```bash
cd flutter_app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

GitHub Actions builds the release APK from the `flutter-native` branch.
