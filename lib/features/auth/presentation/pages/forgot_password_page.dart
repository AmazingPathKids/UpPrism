import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/overlays/app_bottom_sheet.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/inputs/app_text_field.dart';
import '../../data/auth_gateway.dart';
import '../../data/email_apps.dart';
import '../../domain/auth_failure.dart';
import '../../domain/auth_validators.dart';
import '../widgets/auth_step_scaffold.dart';
import '../../../../core/theme/app_icons.dart';

/// Forgot password (FT-015, PRD screen 5): email, then "Check your email".
/// The confirmation reads the same whether or not the address has an
/// account (Security & Access §1.2), so it can't be used to probe for one.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  final String? email;

  const ForgotPasswordPage({super.key, this.email});

  static const resendCooldown = Duration(seconds: 60);

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _email = TextEditingController();

  bool _sending = false;
  bool _sent = false;
  String? _emailError;

  /// Bumped on every send so the same error shakes the field again.
  int _attempt = 0;
  AuthFailure? _failure;

  Timer? _ticker;
  int _resendIn = 0;

  @override
  void initState() {
    super.initState();
    _email.text = widget.email?.trim() ?? '';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _email.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _ticker?.cancel();
    _resendIn = ForgotPasswordPage.resendCooldown.inSeconds;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {
        if (--_resendIn <= 0) {
          _resendIn = 0;
          t.cancel();
        }
      });
    });
  }

  Future<void> _send() async {
    if (_sending || (_sent && _resendIn > 0)) return;
    FocusScope.of(context).unfocus();
    final error = AuthValidators.email(_email.text);
    setState(() {
      _attempt++;
      _emailError = error;
      _failure = null;
    });
    if (error != null) return;

    setState(() => _sending = true);
    try {
      await ref
          .read(authGatewayProvider)
          .sendPasswordReset(email: _email.text.trim());
      if (!mounted) return;
      setState(() => _sent = true);
      _startResendCooldown();
    } on AuthFailure catch (f) {
      debugPrint('Password reset email failed: ${f.code}');
      if (!mounted) return;
      if (f.field == AuthField.email) {
        setState(() => _emailError = f.message);
      } else {
        setState(() => _failure = f);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _useDifferentEmail() {
    _ticker?.cancel();
    setState(() {
      _sent = false;
      _resendIn = 0;
      _failure = null;
    });
  }

  void _backToSignIn() {
    final email = _email.text.trim();
    context.go(
      email.isEmpty
          ? AppRoutes.signIn
          : '${AppRoutes.signIn}?email=${Uri.encodeComponent(email)}',
    );
  }

  void _back() {
    if (_sent) return _useDifferentEmail();
    if (context.canPop()) return context.pop();
    _backToSignIn();
  }

  /// One app: straight there. More than one: let the parent pick, since
  /// Mail being installed doesn't mean it's where their email is.
  Future<void> _openEmailApp(List<EmailApp> apps) async {
    if (apps.length == 1) return openEmailApp(apps.single);
    final scheme = ref.read(activeColorSchemeProvider);
    final picked = await showAppBottomSheet<EmailApp>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final app in apps)
            ListTile(
              leading: Icon(
                AppIcons.envelopeSimple,
                color: scheme.textSecondary,
              ),
              title: Text(
                'Open ${app.name}',
                style: AppTypography.typeBody.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
              onTap: () => Navigator.of(context).pop(app),
            ),
        ],
      ),
    );
    if (picked != null) await openEmailApp(picked);
  }

  static String _mmss(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return _sent ? _checkEmail() : _form();
  }

  Widget _form() {
    return AuthStepScaffold(
      icon: AppIcons.lockKey,
      title: 'Forgot password?',
      body: const Text(
        'Enter the email you use for UpPrism and we’ll send you a link to '
        'set a new password.',
      ),
      onBack: _back,
      card: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              key: const ValueKey('forgot-email'),
              controller: _email,
              hint: 'Email',
              prefixIcon: AppIcons.envelopeSimple,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.done,
              errorText: _emailError,
              shakeTrigger: _attempt,
              onChanged: (_) {
                if (_emailError != null || _failure != null) {
                  setState(() {
                    _emailError = null;
                    _failure = null;
                  });
                }
              },
              onSubmitted: (_) => _send(),
            ),
            const SizedBox(height: AppSpacing.space3),
            if (_failure != null) ...[
              AuthFormMessage(_failure!.message),
              const SizedBox(height: AppSpacing.space3),
            ],
            AppButton.primary(
              label: 'Send reset link',
              isLoading: _sending,
              onPressed: _sending ? null : _send,
            ),
          ],
        ),
      ),
      footer: AppButton.tertiary(
        label: 'Back to sign in',
        onPressed: _backToSignIn,
      ),
    );
  }

  Widget _checkEmail() {
    final scheme = ref.watch(activeColorSchemeProvider);
    final email = _email.text.trim();
    final emailApps =
        ref.watch(installedEmailAppsProvider).value ?? const <EmailApp>[];
    return AuthStepScaffold(
      icon: AppIcons.envelopeOpen,
      title: 'Check your email',
      onBack: _back,
      body: Text.rich(
        TextSpan(
          text: 'If there’s an UpPrism account for ',
          children: [
            TextSpan(
              text: email,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: scheme.textPrimary,
              ),
            ),
            const TextSpan(text: ', we’ve sent a link to set a new password.'),
          ],
        ),
      ),
      card: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthFormMessage(
            'Open the link on this phone. It works once, and only the '
            'newest link works. Can’t find it? Check your spam or junk '
            'folder.',
            isError: false,
          ),
          if (_failure != null) ...[
            const SizedBox(height: AppSpacing.space3),
            AuthFormMessage(_failure!.message),
          ],
          if (emailApps.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.space4),
            AppButton.primary(
              label: 'Open email app',
              onPressed: () => _openEmailApp(emailApps),
            ),
          ],
        ],
      ),
      below: [
        const SizedBox(height: AppSpacing.space5),
        _ResendLine(
          remaining: _resendIn,
          sending: _sending,
          format: _mmss,
          onResend: _send,
        ),
        Center(
          child: AppButton.tertiary(
            label: 'Use a different email',
            onPressed: _useDifferentEmail,
          ),
        ),
      ],
      footer: AppButton.tertiary(
        label: 'Back to sign in',
        onPressed: _backToSignIn,
      ),
    );
  }
}

/// "Didn't get it? Resend in 0:42" → "Didn't get it? Resend link".
class _ResendLine extends ConsumerWidget {
  final int remaining;
  final bool sending;
  final String Function(int) format;
  final VoidCallback onResend;

  const _ResendLine({
    required this.remaining,
    required this.sending,
    required this.format,
    required this.onResend,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final style = AppTypography.typeBody.copyWith(color: scheme.textSecondary);

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Didn’t get it? ', style: style),
        if (remaining > 0)
          Text(
            'Resend in ${format(remaining)}',
            style: style
                .merge(AppTypography.tabular)
                .copyWith(color: scheme.textMuted, fontWeight: FontWeight.w600),
          )
        else
          Semantics(
            button: true,
            child: InkWell(
              onTap: sending ? null : onResend,
              borderRadius: AppRadius.smRadius,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    sending ? 'Sending…' : 'Resend link',
                    style: style.copyWith(
                      color: scheme.primaryStrong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
