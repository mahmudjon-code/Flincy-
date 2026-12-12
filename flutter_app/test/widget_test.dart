import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flincy/main.dart';

void main() {
  testWidgets('Flincy opens the offline library when local data is ready', (tester) async {
    app.markReady();
    await tester.pumpWidget(const WordCardsApp());
    await tester.pump();

    expect(find.text('Библиотека'), findsOneWidget);
    expect(find.text('Сегодня'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
