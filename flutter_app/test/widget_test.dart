import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flincy/main.dart';

void main() {
  testWidgets('Flincy renders its initial native loading screen', (tester) async {
    await tester.pumpWidget(const WordCardsApp());
    await tester.pump();
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('Flincy'), findsOneWidget);\n    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}