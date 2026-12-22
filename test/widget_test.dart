// Tests for GC's auth screens, validation and profile UI.
//
// None of these tests talk to Supabase: every case stops at client-side
// validation or at the "backend not initialised" screen, so they run offline.
// Sign-up, sign-in, session restore and the database itself need a real
// Supabase project and are checked by hand (see the testing notes).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gc/gc_profile.dart';
import 'package:gc/main.dart';

const GCProfile _testProfile = GCProfile(
  id: '11111111-1111-1111-1111-111111111111',
  username: 'testuser',
  fullName: 'Test User',
  bio: 'Testing GC.',
);

/// A phone-sized screen, so layouts match the real app instead of the
/// 800x600 default test surface.
void _usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2800);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(Widget home) {
  return MaterialApp(theme: ThemeData.dark(useMaterial3: true), home: home);
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

void main() {
  group('GCValidators', () {
    test('email', () {
      expect(GCValidators.email(''), isNotNull);
      expect(GCValidators.email('not-an-email'), isNotNull);
      expect(GCValidators.email('a@b'), isNotNull);
      expect(GCValidators.email('  Person@Example.com '), isNull);
      expect(GCValidators.normalizeEmail('  Person@Example.com '), 'person@example.com');
    });

    test('passwords', () {
      expect(GCValidators.newPassword('1234567'), isNotNull);
      expect(GCValidators.newPassword('12345678'), isNull);
      expect(GCValidators.newPassword('a' * 73), isNotNull);
      expect(GCValidators.existingPassword(''), isNotNull);
      expect(GCValidators.existingPassword('x'), isNull);
      expect(GCValidators.confirmPassword('abc12345', 'abc12345'), isNull);
      expect(GCValidators.confirmPassword('abc12345', 'abc12346'), isNotNull);
    });

    test('usernames match the database rule ^[a-z0-9_.]{3,24}\$', () {
      expect(GCValidators.normalizeUsername('  @@Riya._ '), 'riya._');
      expect(GCValidators.username('ab'), isNotNull);
      expect(GCValidators.username('abc'), isNull);
      expect(GCValidators.username('a' * 24), isNull);
      expect(GCValidators.username('a' * 25), isNotNull);
      expect(GCValidators.username('has space'), isNotNull);
      expect(GCValidators.username('bad-name'), isNotNull);
      expect(GCValidators.username('@Riya._'), isNull);
    });

    test('name and bio limits', () {
      expect(GCValidators.fullName('   '), isNotNull);
      expect(GCValidators.fullName('A' * 40), isNull);
      expect(GCValidators.fullName('A' * 41), isNotNull);
      expect(GCValidators.bio('x' * 120), isNull);
      expect(GCValidators.bio('x' * 121), isNotNull);
    });
  });

  group('GCProfile', () {
    test('fromMap reads the profiles columns', () {
      final profile = GCProfile.fromMap({
        'id': _testProfile.id,
        'username': 'swarit',
        'full_name': 'Swarit Dongre',
        'bio': null,
        'avatar_url': null,
        'created_at': '2026-12-06T10:00:00+00:00',
        'updated_at': '2026-12-06T10:05:00+00:00',
      });
      expect(profile.handle, '@swarit');
      expect(profile.firstName, 'Swarit');
      expect(profile.initials, 'SD');
      expect(profile.bio, '');
      expect(profile.avatarUrl, isNull);
      expect(profile.createdAt, isNotNull);
    });
  });

  group('AuthGate', () {
    testWidgets('shows a clear error instead of a fake login when the backend is not initialised',
        (tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(_app(const AuthGate()));

      expect(find.text('GC can’t start yet'), findsOneWidget);
      expect(find.text('Create account'), findsNothing);
      expect(find.text('Sign in'), findsNothing);
    });
  });

  group('AuthFlowPage', () {
    testWidgets('welcome screen: Google sign-in is disabled, not simulated', (tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(_app(const AuthFlowPage()));

      expect(find.text('Create account'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);

      // Exactly one FilledButton is disabled, and it is the Google one.
      final disabledFilledButtons = find.byWidgetPredicate(
        (widget) => widget is FilledButton && widget.onPressed == null,
      );
      expect(disabledFilledButtons, findsOneWidget);
      expect(
        find.descendant(of: disabledFilledButtons, matching: find.text('Continue with Google')),
        findsOneWidget,
      );
    });

    testWidgets('sign in rejects an invalid email before contacting Supabase', (tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(_app(const AuthFlowPage()));

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Welcome'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Email'), 'not-an-email');
      await tester.enterText(find.widgetWithText(TextField, 'Password'), 'whatever1');
      await _tapVisible(tester, find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();

      expect(find.text(GCValidators.email('not-an-email')!), findsOneWidget);
    });

    testWidgets('create account rejects a short password', (tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(_app(const AuthFlowPage()));

      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.textContaining('GC account'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Email'), 'person@example.com');
      await tester.enterText(find.widgetWithText(TextField, 'Create password'), 'short');
      await tester.enterText(find.widgetWithText(TextField, 'Confirm password'), 'short');
      await _tapVisible(tester, find.widgetWithText(FilledButton, 'Create account'));
      await tester.pump();

      expect(find.text(GCValidators.newPassword('short')!), findsOneWidget);
    });

    testWidgets('create account rejects mismatched passwords', (tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(_app(const AuthFlowPage()));

      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Email'), 'person@example.com');
      await tester.enterText(find.widgetWithText(TextField, 'Create password'), 'password123');
      await tester.enterText(find.widgetWithText(TextField, 'Confirm password'), 'password124');
      await _tapVisible(tester, find.widgetWithText(FilledButton, 'Create account'));
      await tester.pump();

      expect(find.text('The passwords do not match.'), findsOneWidget);
    });
  });

  group('ProfileSetupPage', () {
    testWidgets('validates the username before creating a profile', (tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(
        _app(
          ProfileSetupPage(
            userId: _testProfile.id,
            email: 'me@example.com',
            onCreated: (_) {},
          ),
        ),
      );

      expect(find.textContaining('me@example.com'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Display name'), 'Test User');
      await tester.enterText(find.widgetWithText(TextField, 'Username'), 'a b');
      await _tapVisible(tester, find.widgetWithText(FilledButton, 'Create my GC profile'));
      await tester.pump();

      expect(find.text(GCValidators.username('a b')!), findsOneWidget);
    });
  });

  group('HomePage', () {
    Future<void> pumpHome(WidgetTester tester) async {
      _usePhoneScreen(tester);
      await tester.pumpWidget(
        _app(
          HomePage(
            profile: _testProfile,
            email: 'test@example.com',
            onProfileChanged: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('keeps the five tabs and greets the real user', (tester) async {
      await pumpHome(tester);

      for (final label in ['Chats', 'Home', 'Drop', 'Content', 'Profile']) {
        expect(find.text(label), findsOneWidget, reason: 'tab "$label"');
      }
      expect(find.text('Test ✦'), findsOneWidget);
    });

    testWidgets('Chats tab shows an honest empty state instead of demo conversations', (tester) async {
      await pumpHome(tester);

      await tester.tap(find.text('Chats'));
      await tester.pumpAndSettle();

      expect(find.text('No conversations yet'), findsOneWidget);
      expect(find.text('Alex Morgan'), findsNothing);
      expect(find.text('Design Team'), findsNothing);
    });

    testWidgets('Home notifications open and user search works', (tester) async {
      await pumpHome(tester);

      expect(find.byTooltip('Notifications'), findsOneWidget);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Sign in to view your notifications.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Search users'));
      await tester.pumpAndSettle();

      expect(find.text('Find people'), findsOneWidget);
      expect(find.text('Search by someone’s name or GC username.'), findsOneWidget);
    });

    testWidgets('Content tab exposes real post and reel publishing', (tester) async {
      await pumpHome(tester);

      await tester.tap(find.text('Content'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Content'), findsWidgets);
      expect(find.text('Posts'), findsNothing);
      expect(find.byTooltip('Create post or reel'), findsOneWidget);
      expect(find.text('Content is coming next'), findsNothing);
    });

    testWidgets('Profile tab shows the profile and account details use the GC username as ID', (tester) async {
      await pumpHome(tester);

      await tester.tap(find.text('Profile'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Test User'), findsOneWidget);
      expect(find.text('@testuser'), findsNWidgets(2));
      expect(find.text('Testing GC.'), findsOneWidget);

      // The own-profile overflow menu has been removed. Settings remains
      // directly accessible from the profile navigation bar.
      expect(find.byTooltip('Profile options'), findsNothing);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      // Settings is a long ListView. Its lower account actions are built only
      // when scrolled into view, so scroll before asserting they are present.
      expect(find.text('Settings'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Log out'),
        400,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Log out'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('About GC'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('About GC'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Account info'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Account info'));
      await tester.pumpAndSettle();

      expect(find.text('Account details'), findsOneWidget);
      expect(find.text('@testuser'), findsOneWidget);
      expect(find.text('Test User'), findsOneWidget);
      expect(find.text(_testProfile.id), findsNothing);
      expect(find.text('GC ID'), findsOneWidget);
    });

    testWidgets('Edit profile opens a page and validates the username', (tester) async {
      await pumpHome(tester);

      await tester.tap(find.text('Profile'));
      await tester.pump(const Duration(milliseconds: 400));
      await _tapVisible(tester, find.text('Edit profile'));
      await tester.pumpAndSettle();

      expect(find.text('Make it yours.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.enterText(find.widgetWithText(TextField, 'Username'), 'ab');
      await _tapVisible(tester, find.widgetWithText(FilledButton, 'Save changes'));
      await tester.pump();

      expect(find.text(GCValidators.username('ab')!), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Make it yours.'), findsNothing);
    });
  });
}
