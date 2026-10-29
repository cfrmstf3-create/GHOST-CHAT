// This is a basic Flutter widget test.

import 'package:flutter_test/flutter_test.dart';

import 'package:ghost_chat/main.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const GhostChatApp());
    // Verify the app builds without crashing.
    expect(find.byType(GhostChatApp), findsOneWidget);
  });
}
