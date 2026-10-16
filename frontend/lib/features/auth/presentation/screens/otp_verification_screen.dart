import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';

class OtpVerificationScreen extends ConsumerStatefulWidget {
  final String? email;
  final String? phone;
  final String purpose;
  final int expiresInSeconds;
  final int resendCooldownSeconds;

  const OtpVerificationScreen({
    super.key,
    this.email,
    this.phone,
    this.purpose = 'registration',
    this.expiresInSeconds = 300,
    this.resendCooldownSeconds = 60,
  });

  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

  int _cooldownSeconds = 0;
  int _expiresInSeconds = 0;
  bool _isVerifying = false;
  bool _isResending = false;
  String? _errorMessage;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _cooldownSeconds = widget.resendCooldownSeconds > 0
        ? widget.resendCooldownSeconds
        : 0;
    _expiresInSeconds = widget.expiresInSeconds > 0
        ? widget.expiresInSeconds
        : 0;
    _startCountdownTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _startCountdownTimer() {
    if (_cooldownSeconds == 0 && _expiresInSeconds == 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() {
        if (_cooldownSeconds > 0) _cooldownSeconds--;
        if (_expiresInSeconds > 0) _expiresInSeconds--;
      });
      if (_cooldownSeconds == 0 && _expiresInSeconds == 0) timer.cancel();
    });
  }

  void _resetCountdown({required int cooldownSeconds, required int expiresIn}) {
    _timer?.cancel();
    setState(() {
      _cooldownSeconds = cooldownSeconds > 0 ? cooldownSeconds : 0;
      _expiresInSeconds = expiresIn > 0 ? expiresIn : 0;
    });
    _startCountdownTimer();
  }

  String _formatCountdown(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
  }

  String get _enteredOtp => _controllers.map((c) => c.text).join();

  Future<void> _verifyOtp() async {
    if (_isVerifying ||
        _isResending ||
        ref.read(authNotifierProvider).isLoading) {
      return;
    }

    final otp = _enteredOtp;
    if (otp.length != 6) {
      setState(() => _errorMessage = 'Please enter the complete 6-digit code.');
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorMessage = null;
    });

    try {
      final success = await ref
          .read(authNotifierProvider.notifier)
          .verifyOtp(
            email: widget.email,
            phone: widget.phone,
            otp: otp,
            purpose: widget.purpose,
          );

      if (!mounted) return;

      if (!success) {
        setState(() {
          _errorMessage =
              ref.read(authNotifierProvider).errorMessage ??
              'Verification failed. Please check the code and try again.';
        });
        return;
      }

      if (widget.purpose == 'registration') {
        context.go('/verified');
      } else if (widget.purpose == 'password_reset') {
        final resetToken =
            ref.read(authNotifierProvider.notifier).resetPasswordToken ?? '';
        context.push(
          '/reset-password',
          extra: {'email': widget.email, 'reset_token': resetToken},
        );
      }
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _resendCode() async {
    if (_cooldownSeconds > 0 ||
        _isVerifying ||
        _isResending ||
        ref.read(authNotifierProvider).isLoading) {
      return;
    }

    setState(() {
      _isResending = true;
      _errorMessage = null;
    });

    try {
      final response = await ref
          .read(authNotifierProvider.notifier)
          .resendOtp(
            email: widget.email,
            phone: widget.phone,
            purpose: widget.purpose,
          );

      if (!mounted) return;

      if (response != null) {
        _resetCountdown(
          cooldownSeconds: _secondsFromResponse(
            response['resend_cooldown'],
            widget.resendCooldownSeconds,
          ),
          expiresIn: _secondsFromResponse(
            response['expires_in'],
            widget.expiresInSeconds,
          ),
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('New authorization code sent to your email.'),
            backgroundColor: AppColors.primary,
          ),
        );
      } else {
        setState(() {
          _errorMessage =
              ref.read(authNotifierProvider).errorMessage ??
              'Could not resend the code. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  int _secondsFromResponse(Object? value, int fallback) {
    if (value is int && value >= 0) return value;
    return fallback > 0 ? fallback : 0;
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final isBusy = authState.isLoading || _isVerifying || _isResending;
    final errorMessage = _errorMessage ?? authState.errorMessage;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'STEP 3 OF 3',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.secondary,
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
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.mark_email_read_outlined,
                  color: AppColors.secondary,
                  size: 26,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Check your email',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                widget.purpose == 'password_reset' && widget.email == null
                    ? 'Enter the 6-digit code we sent to the email linked to:'
                    : 'Enter the 6-digit code sent to:',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width - 48,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    widget.email ?? widget.phone ?? '',
                    softWrap: true,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                'Security Verification Token',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 12),
              Row(
                children: List.generate(6, (index) {
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
                      child: SizedBox(
                        height: 56,
                        child: Semantics(
                          label: 'Verification code digit ${index + 1} of 6',
                          child: TextFormField(
                            key: Key('otp_digit_$index'),
                            controller: _controllers[index],
                            focusNode: _focusNodes[index],
                            keyboardType: TextInputType.number,
                            textInputAction: index == 5
                                ? TextInputAction.done
                                : TextInputAction.next,
                            autofillHints: index == 0
                                ? const [AutofillHints.oneTimeCode]
                                : null,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign: TextAlign.center,
                            maxLength: 1,
                            style: Theme.of(context).textTheme.headlineMedium,
                            decoration: InputDecoration(
                              counterText: '',
                              filled: true,
                              fillColor: AppColors.surfaceContainerLowest,
                              contentPadding: EdgeInsets.zero,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onChanged: (value) {
                              setState(() => _errorMessage = null);
                              if (value.isNotEmpty && index < 5) {
                                _focusNodes[index + 1].requestFocus();
                              } else if (value.isEmpty && index > 0) {
                                _focusNodes[index - 1].requestFocus();
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              if (errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  errorMessage,
                  key: const Key('otp_error_message'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.error),
                ),
              ],
              const SizedBox(height: 28),
              Center(
                child: Column(
                  children: [
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        const Icon(
                          Icons.timer_outlined,
                          size: 16,
                          color: AppColors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _cooldownSeconds > 0
                              ? 'Resend available in: ${_formatCountdown(_cooldownSeconds)}'
                              : 'Ready to request a new code',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: _cooldownSeconds > 0
                                    ? AppColors.secondary
                                    : AppColors.onSurfaceVariant,
                                fontWeight: _cooldownSeconds > 0
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _expiresInSeconds > 0
                          ? 'Code expires in: ${_formatCountdown(_expiresInSeconds)}'
                          : 'The code may have expired. Request a new code.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('otp_resend_btn'),
                      onPressed: _cooldownSeconds == 0 && !isBusy
                          ? _resendCode
                          : null,
                      child: _isResending
                          ? const Text('Resending...')
                          : const Text('Resend New Email Code'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                key: const Key('otp_verify_btn'),
                onPressed: isBusy ? null : _verifyOtp,
                child: _isVerifying
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'Verify Token & Continue',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          SizedBox(width: 8),
                          Icon(Icons.check_rounded, size: 18),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
