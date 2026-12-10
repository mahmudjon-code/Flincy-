import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flincy/main.dart';

void main() {
  testWidgets('Word Cards starts as a native Flutter Material application', (tester) async {
    await tester.pumpWidget(const WordCardsApp());
    await tester.pump();
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('Word Cards'), findsNothing); // App bar is not shown until the library is loaded.
  });
}