import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gc/main.dart';

void main() {
  testWidgets('GC authentication preview leads into the app', (tester) async {
    await tester.pumpWidget(const GCApp());

    expect(find.text('Your people.\nYour place.'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Choose an account'), findsOneWidget);
    await tester.tap(find.text('Demo account'));
    await tester.pumpAndSettle();

    expect(find.text('Create your\nGC password'), findsOneWidget);

    final passwordFields = find.byType(TextField);
    await tester.enterText(passwordFields.at(0), 'gc-preview-123');
    await tester.enterText(passwordFields.at(1), 'gc-preview-123');

    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Make GC\nfeel like you.'), findsOneWidget);

    final profileFields = find.byType(TextField);
    await tester.enterText(profileFields.at(0), 'Test User');
    await tester.enterText(profileFields.at(1), 'testuser');

    await tester.ensureVisible(find.text('Create my GC profile'));
    await tester.tap(find.text('Create my GC profile'));
    await tester.pumpAndSettle();

    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
  });
}