# Flincy — Flutter edition

Native, offline-first vocabulary learning app built with Flutter.

- Create and organize vocabulary decks
- Add, edit, and remove flashcards
- Review mode with Again / Hard / Good / Easy ratings
- Adaptive review intervals and due-card queue
- Daily review target and progress dashboard
- Light and dark themes
- Local device storage

## Build
```bash
cd flutter_app
flutter pub get
flutter analyze
flutter build apk --release
```

GitHub Actions builds the release APK from the `flutter-native` branch.
