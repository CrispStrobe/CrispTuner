import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> openTunerSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump();
}

Future<void> closeTunerSettings(WidgetTester tester) async {
  final close = find.byType(CloseButton);
  await tester.ensureVisible(close);
  await tester.tap(close);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump();
}
