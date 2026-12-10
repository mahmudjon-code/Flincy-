import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flincy/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Flincy launches as a Flutter Material app', (tester) async {
    await tester.pumpWidget(const FlincyApp());
    await tester.pump();
    expect(find.byType(FlincyApp), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
