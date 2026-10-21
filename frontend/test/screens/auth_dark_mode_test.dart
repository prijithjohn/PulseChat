import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/auth/presentation/screens/change_password_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/login_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/otp_verification_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/password_creation_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/register_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/verified_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/welcome_screen.dart';

/// The authentication flow must render with the palette of the *active*
/// theme. These tests pump every auth screen with the dark theme and assert
/// that the screens resolve their colours from the dark [ColorScheme] instead
/// of the hard-coded light [AppColors] constants.
class _UnauthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState.unauthenticated();
}

Widget _wrap(Widget child, {required ThemeData theme}) {
  return ProviderScope(
    overrides: [
      authNotifierProvider.overrideWith(_UnauthenticatedAuthNotifier.new),
    ],
    child: MaterialApp(theme: theme, home: child),
  );
}

Future<ColorScheme> _pumpDark(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(_wrap(screen, theme: AppTheme.darkTheme));
  await tester.pumpAndSettle();
  final context = tester.element(find.byType(Scaffold).first);
  return Theme.of(context).colorScheme;
}

Color? _textColor(WidgetTester tester, String text) {
  return tester.widget<Text>(find.text(text)).style?.color;
}

Color? _textColorContaining(WidgetTester tester, String text) {
  return tester.widget<Text>(find.textContaining(text)).style?.color;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Auth screens in dark mode', () {
    testWidgets('RegisterScreen uses only dark palette colours', (
      tester,
    ) async {
      final scheme = await _pumpDark(tester, const RegisterScreen());

      expect(scheme.brightness, Brightness.dark);
      expect(_textColor(tester, 'STEP 1 OF 3'), scheme.secondary);
      expect(_textColor(tester, 'Create your identity'), scheme.onSurface);
      expect(
        _textColor(tester, 'Tell us a bit about yourself.'),
        scheme.onSurfaceVariant,
      );
      expect(
        _textColor(tester, 'Full Legal or Display Name'),
        scheme.onSurface,
      );
      expect(
        _textColorContaining(tester, "can't be changed"),
        scheme.onSurfaceVariant,
      );

      // The privacy note is a dark surface card, not the light one.
      final noteCards = tester
          .widgetList<Container>(find.byType(Container))
          .where((container) {
            final decoration = container.decoration;
            return decoration is BoxDecoration &&
                decoration.color == scheme.surfaceContainerLow;
          });
      expect(noteCards, isNotEmpty);
      expect(scheme.surfaceContainerLow, isNot(AppColors.surfaceContainerLow));
      expect(scheme.surfaceContainerLow, AppColorsDark.surfaceContainerLow);

      // Legal links follow the dark scheme as well.
      expect(
        tester.widget<Text>(find.text('Terms & Conditions')).style?.color,
        scheme.secondary,
      );
    });

    testWidgets('RegisterScreen light palette is unchanged', (tester) async {
      await tester.pumpWidget(
        _wrap(const RegisterScreen(), theme: AppTheme.lightTheme),
      );
      await tester.pumpAndSettle();

      expect(_textColor(tester, 'STEP 1 OF 3'), AppColors.secondary);
      expect(
        _textColor(tester, 'Tell us a bit about yourself.'),
        AppColors.onSurfaceVariant,
      );
      final noteCards = tester
          .widgetList<Container>(find.byType(Container))
          .where((container) {
            final decoration = container.decoration;
            return decoration is BoxDecoration &&
                decoration.color == AppColors.surfaceContainerLow;
          });
      expect(noteCards, isNotEmpty);
    });

    testWidgets('WelcomeScreen uses the dark surface and accents', (
      tester,
    ) async {
      final scheme = await _pumpDark(tester, const WelcomeScreen());

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, scheme.surface);
      expect(
        _textColor(tester, 'Fast, direct, real-time messaging.'),
        scheme.secondary,
      );
      expect(
        _textColor(tester, 'Stay in touch with the people who matter to you.'),
        scheme.onSurfaceVariant,
      );
      final signIn = tester.widget<OutlinedButton>(
        find.byKey(const Key('welcome_login_btn')),
      );
      final style = signIn.style!;
      expect(
        style.backgroundColor?.resolve(<WidgetState>{}),
        scheme.surfaceContainerHigh,
      );
      expect(style.foregroundColor?.resolve(<WidgetState>{}), scheme.primary);
    });

    testWidgets('LoginScreen uses the dark palette', (tester) async {
      final scheme = await _pumpDark(tester, const LoginScreen());

      expect(
        _textColor(tester, 'Sign in to your PulseChat account.'),
        scheme.onSurfaceVariant,
      );
      expect(_textColor(tester, 'Forgot Password?'), scheme.secondary);
      final logo = tester.widget<Container>(
        find
            .ancestor(
              of: find.byIcon(Icons.lock_person_rounded),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (logo.decoration! as BoxDecoration).color,
        scheme.primaryContainer,
      );
    });

    testWidgets('PasswordCreationScreen uses the dark palette', (tester) async {
      final scheme = await _pumpDark(
        tester,
        const PasswordCreationScreen(
          registrationData: {
            'name': 'Test User',
            'email': 'test@example.invalid',
            'phone': '+15550123456',
          },
        ),
      );

      expect(_textColor(tester, 'STEP 2 OF 3'), scheme.secondary);
      expect(
        _textColor(tester, 'Choose a strong password to protect your account.'),
        scheme.onSurfaceVariant,
      );
      expect(
        _textColor(tester, 'PASSWORD REQUIREMENTS'),
        scheme.onSurfaceVariant,
      );
      final unmetIcon = tester.widget<Icon>(
        find.byIcon(Icons.radio_button_unchecked_rounded).first,
      );
      expect(unmetIcon.color, scheme.outline);
    });

    testWidgets('OtpVerificationScreen uses the dark palette', (tester) async {
      final scheme = await _pumpDark(
        tester,
        const OtpVerificationScreen(
          email: 'test@example.invalid',
          expiresInSeconds: 0,
          resendCooldownSeconds: 0,
        ),
      );

      expect(_textColor(tester, 'STEP 3 OF 3'), scheme.secondary);
      expect(
        _textColor(tester, 'Enter the 6-digit code sent to:'),
        scheme.onSurfaceVariant,
      );
      expect(_textColor(tester, 'test@example.invalid'), scheme.primary);
      final pill = tester.widget<Container>(
        find
            .ancestor(
              of: find.text('test@example.invalid'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (pill.decoration! as BoxDecoration).color,
        scheme.surfaceContainer,
      );
    });

    testWidgets('VerifiedScreen uses the dark success accent', (tester) async {
      final scheme = await _pumpDark(tester, const VerifiedScreen());

      final badge = tester.widget<Container>(
        find
            .ancestor(
              of: find.byIcon(Icons.verified_user_rounded),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (badge.decoration! as BoxDecoration).color,
        scheme.tertiaryContainer,
      );
      final icon = tester.widget<Icon>(
        find.byIcon(Icons.verified_user_rounded),
      );
      expect(icon.color, scheme.tertiary);
      expect(
        _textColor(
          tester,
          'Your account has been verified. Welcome to PulseChat.',
        ),
        scheme.onSurfaceVariant,
      );
    });

    testWidgets('password recovery screens use the dark palette', (
      tester,
    ) async {
      for (final screen in <Widget>[
        const ForgotPasswordScreen(),
        const ResetPasswordScreen(email: 'test@example.invalid'),
        const ChangePasswordScreen(),
      ]) {
        final scheme = await _pumpDark(tester, screen);
        expect(
          tester
              .widgetList<Text>(find.byType(Text))
              .where((text) => text.style?.color == AppColors.onSurfaceVariant),
          isEmpty,
          reason: '$screen must not use the light onSurfaceVariant',
        );
        expect(scheme.onSurfaceVariant, AppColorsDark.onSurfaceVariant);
      }
    });
  });
}
