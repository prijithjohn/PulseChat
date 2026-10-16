import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulsechat/core/routing/app_router.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/auth/presentation/screens/welcome_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/login_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/password_creation_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/register_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/forgot_password_screen.dart';

Widget createTestWidget(Widget child) {
  return ProviderScope(
    overrides: [
      authNotifierProvider.overrideWith(_UnauthenticatedAuthNotifier.new),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: child),
  );
}

Widget createRoutedTestWidget(WidgetTester tester) {
  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(_UnauthenticatedAuthNotifier.new),
    ],
  );
  final router = container.read(routerProvider);
  addTearDown(container.dispose);

  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
  );
}

class _UnauthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState.unauthenticated();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Auth Screens Widget Tests', () {
    testWidgets('WelcomeScreen renders hero title and action buttons', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(const WelcomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('PulseChat'), findsOneWidget);
      expect(find.text('Fast. Direct. Real-Time.'), findsOneWidget);
      expect(find.text('Create Account'), findsOneWidget);
      expect(find.text('Log In to Existing Identity'), findsOneWidget);
    });

    testWidgets('Create Account navigates to the registration route', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createRoutedTestWidget(tester));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('welcome_create_account_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterScreen), findsOneWidget);
    });

    testWidgets('existing-login action navigates to the login route', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createRoutedTestWidget(tester));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('welcome_login_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('auth screens fit narrow and short viewports', (
      WidgetTester tester,
    ) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in [const Size(280, 480), const Size(320, 568)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;

        for (final screen in [
          const WelcomeScreen(),
          const RegisterScreen(),
          const LoginScreen(),
          const PasswordCreationScreen(
            registrationData: {
              'name': 'Test User',
              'email': 'test@example.invalid',
              'phone': '+15550123456',
            },
          ),
        ]) {
          await tester.pumpWidget(createTestWidget(screen));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$screen at $size');
        }
      }
    });

    testWidgets('LoginScreen renders inputs and action button', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(const LoginScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Phone Number'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Authenticate & Connect'), findsOneWidget);
      expect(find.text('Forgot Password?'), findsOneWidget);
    });

    testWidgets('RegisterScreen renders registration inputs and validation', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget(const RegisterScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Create your identity'), findsOneWidget);
      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text('Full Legal or Display Name'), findsOneWidget);
      expect(find.text('Permanent Phone Number'), findsOneWidget);
      expect(find.text('Continue to Set Password'), findsOneWidget);
    });

    testWidgets('ForgotPasswordScreen renders email field and submit button', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(createTestWidget(const ForgotPasswordScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Password Recovery'), findsOneWidget);
      expect(find.text('Send Recovery Token'), findsOneWidget);
    });
  });
}
