import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pulsechat/core/config/legal_config.dart';
import 'package:pulsechat/core/legal/legal_launcher.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/auth/presentation/screens/welcome_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/login_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/register_screen.dart';
import 'package:pulsechat/features/user/data/user_repository.dart';
import 'package:pulsechat/features/user/domain/models/user_profile.dart';
import 'package:pulsechat/features/user/presentation/providers/user_provider.dart';
import 'package:pulsechat/features/user/presentation/screens/profile_screen.dart';

Widget createTestWidget(Widget child) {
  return ProviderScope(
    overrides: [
      authNotifierProvider.overrideWith(_UnauthenticatedAuthNotifier.new),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: child),
  );
}

class _UnauthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState.unauthenticated();
}

class _FakeUserRepository extends UserRepository {
  _FakeUserRepository() : super(dio: null);

  @override
  Future<UserProfile> getProfile() async {
    return UserProfile(
      id: 'user-1',
      name: 'Test User',
      email: 'test@example.invalid',
      phone: '+15550000000',
      isVerified: true,
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => LegalLauncher.resetBusy());
  tearDown(() => LegalLauncher.launcherOverride = null);

  group('Legal links - auth screens', () {
    testWidgets('WelcomeScreen shows both legal links', (tester) async {
      await tester.pumpWidget(createTestWidget(const WelcomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Terms & Conditions'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
    });

    testWidgets('LoginScreen shows both legal links', (tester) async {
      await tester.pumpWidget(createTestWidget(const LoginScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Terms & Conditions'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
    });

    testWidgets('RegisterScreen shows both legal links', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(const RegisterScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Terms & Conditions'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
    });

    testWidgets('Terms link opens the terms URL', (tester) async {
      Uri? captured;
      LegalLauncher.launcherOverride = (uri, mode) async {
        captured = uri;
        return true;
      };

      await tester.pumpWidget(createTestWidget(const WelcomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Terms & Conditions'));
      await tester.pumpAndSettle();

      expect(captured?.toString(), LegalConfig.termsAndConditionsUrl);
    });

    testWidgets('Privacy link opens the privacy URL', (tester) async {
      Uri? captured;
      LegalLauncher.launcherOverride = (uri, mode) async {
        captured = uri;
        return true;
      };

      await tester.pumpWidget(createTestWidget(const WelcomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();

      expect(captured?.toString(), LegalConfig.privacyPolicyUrl);
    });

    testWidgets('failed launch shows a user-friendly message', (tester) async {
      LegalLauncher.launcherOverride = (uri, mode) async => false;

      await tester.pumpWidget(createTestWidget(const WelcomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not open the page. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('thrown launch shows a user-friendly message', (tester) async {
      LegalLauncher.launcherOverride = (uri, mode) async {
        throw Exception('boom');
      };

      await tester.pumpWidget(createTestWidget(const WelcomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Terms & Conditions'));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not open the page. Please try again.'),
        findsOneWidget,
      );
    });
  });

  group('Legal links - profile screen', () {
    testWidgets('Profile screen shows the Legal section rows', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(_UnauthenticatedAuthNotifier.new),
            userRepositoryProvider.overrideWith((ref) => _FakeUserRepository()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const ProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LEGAL'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.text('Terms & Conditions'), findsOneWidget);
    });
  });
}
