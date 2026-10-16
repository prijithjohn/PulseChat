import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pulsechat/core/routing/app_router.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/auth/presentation/screens/otp_verification_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/password_creation_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/register_screen.dart';
import 'package:pulsechat/features/auth/presentation/screens/verified_screen.dart';

class _FakeAuthNotifier extends AuthNotifier {
  Map<String, dynamic>? registrationResponse = {
    'status': 'pending_verification',
    'email': 'verified@example.test',
    'expires_in': 300,
    'resend_cooldown': 42,
  };
  Completer<Map<String, dynamic>?>? registrationCompleter;
  String? registrationError;
  bool verificationResult = true;
  String? verificationError;
  Completer<bool>? verificationCompleter;
  Map<String, dynamic>? resendResponse = {
    'status': 'sent',
    'email': 'verified@example.test',
    'expires_in': 240,
    'resend_cooldown': 45,
  };
  String? resendError;
  int registrationCalls = 0;
  int verificationCalls = 0;
  int resendCalls = 0;
  String? verifiedEmail;
  String? submittedOtp;
  String? verificationPurpose;

  @override
  AuthState build() => AuthState.unauthenticated();

  @override
  Future<Map<String, dynamic>?> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    registrationCalls++;
    state = state.copyWith(isLoading: true, errorMessage: null);
    final response = registrationCompleter == null
        ? registrationResponse
        : await registrationCompleter!.future;
    state = state.copyWith(isLoading: false, errorMessage: registrationError);
    return response;
  }

  @override
  Future<bool> verifyOtp({
    String? email,
    String? phone,
    required String otp,
    String purpose = 'registration',
  }) async {
    verificationCalls++;
    verifiedEmail = email;
    submittedOtp = otp;
    verificationPurpose = purpose;
    state = state.copyWith(isLoading: true, errorMessage: null);

    final result = verificationCompleter == null
        ? verificationResult
        : await verificationCompleter!.future;
    state = state.copyWith(
      isLoading: false,
      errorMessage: result ? null : verificationError,
    );
    return result;
  }

  @override
  Future<Map<String, dynamic>?> resendOtp({
    String? email,
    String? phone,
    String purpose = 'registration',
  }) async {
    resendCalls++;
    state = state.copyWith(isLoading: true, errorMessage: null);
    state = state.copyWith(isLoading: false, errorMessage: resendError);
    return resendResponse;
  }
}

class _RoutedHarness {
  final _FakeAuthNotifier notifier;
  final ProviderContainer container;
  final GoRouter router;

  const _RoutedHarness(this.notifier, this.container, this.router);
}

class _RoutedMaterialApp extends ConsumerWidget {
  const _RoutedMaterialApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router);
  }
}

Future<_RoutedHarness> _pumpRoutedApp(
  WidgetTester tester, {
  _FakeAuthNotifier? notifier,
  bool startAtOtp = false,
  Map<String, dynamic>? otpExtra,
}) async {
  final fake = notifier ?? _FakeAuthNotifier();
  final container = ProviderContainer(
    overrides: [authNotifierProvider.overrideWith(() => fake)],
  );
  final router = container.read(routerProvider);
  if (startAtOtp) {
    router.go(
      '/verify-otp',
      extra:
          otpExtra ??
          {
            'email': 'verified@example.test',
            'purpose': 'registration',
            'expires_in': 300,
            'resend_cooldown': 60,
          },
    );
  }
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const _RoutedMaterialApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 350));
  return _RoutedHarness(fake, container, router);
}

Future<void> _enterOtp(WidgetTester tester, String value) async {
  for (var index = 0; index < value.length; index++) {
    await tester.enterText(find.byKey(Key('otp_digit_$index')), value[index]);
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Registration and email OTP flow', () {
    testWidgets('registration response opens OTP screen with server data', (
      tester,
    ) async {
      final notifier = _FakeAuthNotifier()
        ..registrationCompleter = Completer<Map<String, dynamic>?>();
      final harness = await _pumpRoutedApp(tester, notifier: notifier);

      await tester.tap(find.byKey(const Key('welcome_create_account_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterScreen), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('reg_name_input')),
        'Test User',
      );
      await tester.enterText(
        find.byKey(const Key('reg_email_input')),
        'typed@example.test',
      );
      await tester.enterText(
        find.byKey(const Key('reg_phone_input')),
        '+15550123456',
      );
      await tester.tap(find.byKey(const Key('reg_continue_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(PasswordCreationScreen), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('create_pass_input')),
        'SecurePass1!',
      );
      await tester.enterText(
        find.byKey(const Key('create_pass_confirm_input')),
        'SecurePass1!',
      );
      await tester.tap(find.byKey(const Key('create_pass_submit_btn')));
      await tester.pump();
      expect(find.byType(PasswordCreationScreen), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const Key('create_pass_submit_btn')),
            )
            .onPressed,
        isNull,
      );
      expect(notifier.registrationCalls, 1);
      notifier.registrationCompleter!.complete(notifier.registrationResponse);
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(OtpVerificationScreen), findsOneWidget);
      expect(find.text('verified@example.test'), findsOneWidget);
      expect(find.text('Resend available in: 00:42'), findsOneWidget);
      expect(harness.notifier.registrationCalls, 1);
    });

    testWidgets('registration failure remains visible and does not navigate', (
      tester,
    ) async {
      final notifier = _FakeAuthNotifier()
        ..registrationResponse = null
        ..registrationError = 'Registration service unavailable.';
      await _pumpRoutedApp(tester, notifier: notifier);

      await tester.tap(find.byKey(const Key('welcome_create_account_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('reg_name_input')),
        'Test User',
      );
      await tester.enterText(
        find.byKey(const Key('reg_email_input')),
        'typed@example.test',
      );
      await tester.enterText(
        find.byKey(const Key('reg_phone_input')),
        '+15550123456',
      );
      await tester.tap(find.byKey(const Key('reg_continue_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('create_pass_input')),
        'SecurePass1!',
      );
      await tester.enterText(
        find.byKey(const Key('create_pass_confirm_input')),
        'SecurePass1!',
      );
      await tester.tap(find.byKey(const Key('create_pass_submit_btn')));
      await tester.pump();

      expect(find.text('Registration service unavailable.'), findsOneWidget);
      expect(find.byType(OtpVerificationScreen), findsNothing);
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const Key('create_pass_submit_btn')),
            )
            .onPressed,
        isNotNull,
      );
      expect(notifier.registrationCalls, 1);
    });

    testWidgets('incomplete OTP is rejected before calling verification', (
      tester,
    ) async {
      final harness = await _pumpRoutedApp(tester, startAtOtp: true);
      await tester.tap(find.byKey(const Key('otp_verify_btn')));
      await tester.pump();

      expect(
        find.text('Please enter the complete 6-digit code.'),
        findsOneWidget,
      );
      expect(harness.notifier.verificationCalls, 0);
    });

    testWidgets('valid OTP submits once and shows verification success', (
      tester,
    ) async {
      final harness = await _pumpRoutedApp(tester, startAtOtp: true);
      await _enterOtp(tester, '123456');
      await tester.tap(find.byKey(const Key('otp_verify_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(VerifiedScreen), findsOneWidget);
      expect(harness.notifier.verificationCalls, 1);
      expect(harness.notifier.verifiedEmail, 'verified@example.test');
      expect(harness.notifier.submittedOtp, '123456');
      expect(harness.notifier.verificationPurpose, 'registration');
    });

    testWidgets('verification displays server errors and remains retryable', (
      tester,
    ) async {
      final notifier = _FakeAuthNotifier()
        ..verificationResult = false
        ..verificationError =
            'Authorization code has expired. Please request a new code.';
      await _pumpRoutedApp(tester, notifier: notifier, startAtOtp: true);
      await _enterOtp(tester, '123456');
      await tester.tap(find.byKey(const Key('otp_verify_btn')));
      await tester.pump();

      expect(
        find.text('Authorization code has expired. Please request a new code.'),
        findsOneWidget,
      );
      expect(find.byType(OtpVerificationScreen), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('otp_verify_btn')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets(
      'invalid-code response is displayed without verifying locally',
      (tester) async {
        final notifier = _FakeAuthNotifier()
          ..verificationResult = false
          ..verificationError =
              'Invalid verification code. 4 attempts remaining.';
        await _pumpRoutedApp(tester, notifier: notifier, startAtOtp: true);
        await _enterOtp(tester, '123456');
        await tester.tap(find.byKey(const Key('otp_verify_btn')));
        await tester.pump();

        expect(
          find.text('Invalid verification code. 4 attempts remaining.'),
          findsOneWidget,
        );
        expect(notifier.verificationCalls, 1);
      },
    );

    testWidgets('network errors are shown on the verification screen', (
      tester,
    ) async {
      final notifier = _FakeAuthNotifier()
        ..verificationResult = false
        ..verificationError =
            'Unable to connect. Check your network and retry.';
      await _pumpRoutedApp(tester, notifier: notifier, startAtOtp: true);
      await _enterOtp(tester, '123456');
      await tester.tap(find.byKey(const Key('otp_verify_btn')));
      await tester.pump();

      expect(
        find.text('Unable to connect. Check your network and retry.'),
        findsOneWidget,
      );
    });

    testWidgets('verification loading disables duplicate submissions', (
      tester,
    ) async {
      final notifier = _FakeAuthNotifier()
        ..verificationCompleter = Completer<bool>();
      await _pumpRoutedApp(tester, notifier: notifier, startAtOtp: true);
      await _enterOtp(tester, '123456');
      await tester.tap(find.byKey(const Key('otp_verify_btn')));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('otp_verify_btn')))
            .onPressed,
        isNull,
      );
      expect(notifier.verificationCalls, 1);

      notifier.verificationCompleter!.complete(true);
      await tester.pumpAndSettle();
      expect(find.byType(VerifiedScreen), findsOneWidget);
    });

    testWidgets('resend observes cooldown and server timing values', (
      tester,
    ) async {
      final harness = await _pumpRoutedApp(
        tester,
        startAtOtp: true,
        otpExtra: {
          'email': 'verified@example.test',
          'purpose': 'registration',
          'expires_in': 300,
          'resend_cooldown': 1,
        },
      );

      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('otp_resend_btn')))
            .onPressed,
        isNull,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('otp_resend_btn')))
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key('otp_resend_btn')));
      await tester.pump();
      expect(harness.notifier.resendCalls, 1);
      expect(find.text('Resend available in: 00:45'), findsOneWidget);
      expect(find.text('Code expires in: 04:00'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('otp_resend_btn')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('resend limit errors are shown without resetting cooldown', (
      tester,
    ) async {
      final notifier = _FakeAuthNotifier()
        ..resendResponse = null
        ..resendError = 'Maximum resend attempts reached for this hour.';
      await _pumpRoutedApp(
        tester,
        notifier: notifier,
        startAtOtp: true,
        otpExtra: {
          'email': 'verified@example.test',
          'purpose': 'registration',
          'expires_in': 300,
          'resend_cooldown': 0,
        },
      );

      await tester.tap(find.byKey(const Key('otp_resend_btn')));
      await tester.pump();
      expect(
        find.text('Maximum resend attempts reached for this hour.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('otp_resend_btn')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets(
      'OTP screen remains usable at narrow sizes with keyboard inset',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);

        for (final size in [const Size(280, 480), const Size(320, 568)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.view.viewInsets = const FakeViewPadding(bottom: 240);

          final notifier = _FakeAuthNotifier();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [authNotifierProvider.overrideWith(() => notifier)],
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: const OtpVerificationScreen(
                  email: 'verified@example.test',
                  resendCooldownSeconds: 0,
                  expiresInSeconds: 300,
                ),
              ),
            ),
          );
          await tester.pump();

          expect(tester.takeException(), isNull, reason: 'layout at $size');
          await tester.ensureVisible(find.byKey(const Key('otp_digit_0')));
          await tester.pump(const Duration(milliseconds: 350));
          await tester.ensureVisible(find.byKey(const Key('otp_verify_btn')));
          await tester.pump(const Duration(milliseconds: 350));
          expect(tester.takeException(), isNull, reason: 'keyboard at $size');
          expect(find.byKey(const Key('otp_verify_btn')), findsOneWidget);
        }
      },
    );
  });
}
