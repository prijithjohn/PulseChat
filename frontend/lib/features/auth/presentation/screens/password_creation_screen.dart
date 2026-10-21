import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';

class PasswordCreationScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> registrationData;

  const PasswordCreationScreen({super.key, required this.registrationData});

  @override
  ConsumerState<PasswordCreationScreen> createState() =>
      _PasswordCreationScreenState();
}

class _PasswordCreationScreenState
    extends ConsumerState<PasswordCreationScreen> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  bool _hasMinLength = false;
  bool _hasUpper = false;
  bool _hasLower = false;
  bool _hasDigitOrSpecial = false;

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_evaluatePassword);
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _evaluatePassword() {
    final val = _passwordController.text;
    setState(() {
      _hasMinLength = val.length >= 8;
      _hasUpper = RegExp(r'[A-Z]').hasMatch(val);
      _hasLower = RegExp(r'[a-z]').hasMatch(val);
      _hasDigitOrSpecial = RegExp(r'[\d!@#\$%^&*(),.?":{}|<>]').hasMatch(val);
    });
  }

  double get _strengthScore {
    int count = 0;
    if (_hasMinLength) count++;
    if (_hasUpper) count++;
    if (_hasLower) count++;
    if (_hasDigitOrSpecial) count++;
    return count / 4.0;
  }

  String get _strengthLabel {
    if (_strengthScore >= 1.0) return 'Strong (Enterprise Grade)';
    if (_strengthScore >= 0.75) return 'Good';
    if (_strengthScore >= 0.5) return 'Moderate';
    return 'Weak';
  }

  Color _strengthColor(ColorScheme scheme) {
    if (_strengthScore >= 1.0) return successAccentFor(scheme);
    if (_strengthScore >= 0.75) return scheme.secondary;
    if (_strengthScore >= 0.5) return Colors.orange;
    return scheme.error;
  }

  Future<void> _submitRegistration() async {
    final password = _passwordController.text;
    final confirm = _confirmController.text;
    final colorScheme = Theme.of(context).colorScheme;

    if (_strengthScore < 0.5) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Please choose a stronger password (at least 8 characters).',
            style: TextStyle(color: colorScheme.onError),
          ),
          backgroundColor: colorScheme.error,
        ),
      );
      return;
    }

    if (password != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Passwords do not match.',
            style: TextStyle(color: colorScheme.onError),
          ),
          backgroundColor: colorScheme.error,
        ),
      );
      return;
    }

    final name = widget.registrationData['name'] as String;
    final email = widget.registrationData['email'] as String;
    final phone = widget.registrationData['phone'] as String;

    final res = await ref
        .read(authNotifierProvider.notifier)
        .register(name: name, email: email, phone: phone, password: password);

    if (!mounted) return;

    final registeredEmail = res?['email'];
    if (res?['status'] == 'pending_verification' &&
        registeredEmail is String &&
        registeredEmail.isNotEmpty) {
      // Navigate to OTP Verification Screen (Step 3 of 3)
      context.push(
        '/verify-otp',
        extra: {
          'email': registeredEmail,
          'purpose': 'registration',
          'expires_in': res?['expires_in'],
          'resend_cooldown': res?['resend_cooldown'],
        },
      );
    } else {
      final error = ref.read(authNotifierProvider).errorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error ?? 'Registration could not start email verification.',
            style: TextStyle(color: colorScheme.onError),
          ),
          backgroundColor: colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final strengthColor = _strengthColor(colorScheme);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'STEP 2 OF 3',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colorScheme.secondary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Create a password',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Choose a strong password to protect your account.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              Text(
                'Master Password',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              TextFormField(
                key: const Key('create_pass_input'),
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  hintText: 'Enter secure password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'Password strength',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    _strengthLabel,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: strengthColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: _strengthScore,
                  minHeight: 6,
                  backgroundColor: colorScheme.surfaceContainerHigh,
                  color: strengthColor,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Confirm Password',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              TextFormField(
                key: const Key('create_pass_confirm_input'),
                controller: _confirmController,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  hintText: 'Re-enter password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirm
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PASSWORD REQUIREMENTS',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildCheckItem(
                      'At least 8 characters long',
                      _hasMinLength,
                      colorScheme,
                    ),
                    const SizedBox(height: 6),
                    _buildCheckItem(
                      'Uppercase and lowercase letters',
                      _hasUpper && _hasLower,
                      colorScheme,
                    ),
                    const SizedBox(height: 6),
                    _buildCheckItem(
                      'Number or special symbol',
                      _hasDigitOrSpecial,
                      colorScheme,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                key: const Key('create_pass_submit_btn'),
                onPressed: authState.isLoading ? null : _submitRegistration,
                child: authState.isLoading
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.onSecondary,
                        ),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'Create Account & Verify Email',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward_rounded, size: 18),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCheckItem(String text, bool isMet, ColorScheme scheme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          isMet
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          color: isMet ? successAccentFor(scheme) : scheme.outline,
          size: 18,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: isMet ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
