import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../../core/monitoring/analytics_event.dart';
import '../../../../core/monitoring/analytics_service.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/brand/brand_lockup.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/cards/raised_surface.dart';
import '../../../../core/widgets/inputs/app_text_field.dart';
import '../../../onboarding/presentation/widgets/debug_intro_reset_button.dart';
import '../../data/auth_gateway.dart';
import '../../domain/auth_failure.dart';
import '../../domain/auth_validators.dart';
import '../auth_handoff.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_layout.dart';

/// Create account / Sign in (deck 2-5 and 2-7).
///
/// FT-011 owns Create account and the unverified-email path out of Sign in
/// (A-02 → code screen); FT-012 owns Continue with Google and FT-013
/// Continue with Apple (iOS only) on both tabs. The rest of Sign in is
/// FT-014; it keeps its existing behaviour here, only restyled.
class AuthPage extends ConsumerStatefulWidget {
  final String? email;
  final bool initialIsSignUp;

  const AuthPage({super.key, this.email, this.initialIsSignUp = true});

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  late bool _isSignUp = widget.initialIsSignUp;
  bool _busy = false;

  // Create account
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  // Sign in
  final _siEmail = TextEditingController();
  final _siPassword = TextEditingController();

  /// Inline errors, keyed by field. [AuthField.form] shows above the button.
  final Map<AuthField, String> _errors = {};
  String? _notice;

  @override
  void initState() {
    super.initState();
    final email = widget.email?.trim();
    if (email != null && email.isNotEmpty) {
      _email.text = email;
      _siEmail.text = email;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _email,
      _password,
      _confirm,
      _siEmail,
      _siPassword,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setTab(bool isSignUp) {
    if (_isSignUp == isSignUp || _busy) return;
    setState(() {
      _isSignUp = isSignUp;
      _errors.clear();
      _notice = null;
    });
  }

  /// Editing a field clears its own error (and any form-level one).
  void _clearError(AuthField field) {
    if (_errors.containsKey(field) || _errors.containsKey(AuthField.form)) {
      setState(() {
        _errors.remove(field);
        _errors.remove(AuthField.form);
      });
    }
  }

  void _showFailure(AuthFailure f) {
    setState(() {
      _errors[f.field] = f.message;
      _notice = null;
    });
  }

  // ── Create account ─────────────────────────────────────────────────────────

  Future<void> _createAccount() async {
    // In-flight guard: a second tap can't start a second sign-up.
    if (_busy) return;
    FocusScope.of(context).unfocus();

    final errors = <AuthField, String>{
      if (AuthValidators.name(_name.text) case final e?) AuthField.name: e,
      if (AuthValidators.email(_email.text) case final e?) AuthField.email: e,
      if (AuthValidators.newPassword(_password.text) case final e?)
        AuthField.password: e,
      if (AuthValidators.confirmPassword(_confirm.text, _password.text)
          case final e?)
        AuthField.confirmPassword: e,
    };
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
      _notice = null;
    });
    if (errors.isNotEmpty) return;

    setState(() => _busy = true);
    ref.read(analyticsServiceProvider).capture(const SignupStarted());
    final email = _email.text.trim();
    try {
      final outcome = await ref
          .read(authGatewayProvider)
          .signUp(name: _name.text, email: email, password: _password.text);
      if (!mounted) return;
      switch (outcome) {
        case SignUpOutcome.needsVerification:
          context.go(
            '${AppRoutes.verifyEmail}?email=${Uri.encodeComponent(email)}',
          );
        case SignUpOutcome.signedIn:
          // Confirmations are off in this environment: no code step.
          await completeAuthHandoff(
            context,
            ref,
            event: const SignupCompleted(method: 'email'),
          );
      }
    } on AuthFailure catch (f) {
      if (mounted) _showFailure(f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Sign in ────────────────────────────────────────────────────────────────

  Future<void> _signIn() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();

    final errors = <AuthField, String>{
      if (AuthValidators.email(_siEmail.text) case final e?) AuthField.email: e,
      if (AuthValidators.existingPassword(_siPassword.text) case final e?)
        AuthField.password: e,
    };
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
      _notice = null;
    });
    if (errors.isNotEmpty) return;

    setState(() => _busy = true);
    final email = _siEmail.text.trim();
    try {
      await ref
          .read(authGatewayProvider)
          .signIn(email: email, password: _siPassword.text);
      if (!mounted) return;
      await completeAuthHandoff(
        context,
        ref,
        event: const SigninCompleted(method: 'email'),
      );
    } on AuthFailure catch (f) {
      if (!mounted) return;
      if (f.code == AuthFailure.emailNotVerified.code) {
        // A-02: straight to the code screen, which sends a fresh code.
        context.go(
          '${AppRoutes.verifyEmail}?email=${Uri.encodeComponent(email)}&resend=1',
        );
        return;
      }
      _showFailure(f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // FT-014 owns the real reset flow; this keeps today's behaviour.
  Future<void> _forgotPassword() async {
    if (_busy) return;
    final emailError = AuthValidators.email(_siEmail.text);
    if (emailError != null) {
      setState(() {
        _errors[AuthField.email] =
            'Enter your email above, then tap Forgot password.';
        _notice = null;
      });
      return;
    }
    try {
      await ref.read(authProvider.notifier).resetPassword(_siEmail.text.trim());
      if (!mounted) return;
      setState(() {
        _errors.clear();
        _notice =
            'If there’s an account for that email, we’ve sent a reset link.';
      });
    } catch (_) {
      if (mounted) _showFailure(AuthFailure.unknown);
    }
  }

  // ── Providers ──────────────────────────────────────────────────────────────

  /// FT-012. Cancel returns quietly (A-05); a failure shows inline with
  /// the email form still right there as the fallback (A-06).
  Future<void> _googleSignIn() => _providerSignIn(
    'google',
    () => ref.read(authGatewayProvider).signInWithGoogle(),
  );

  /// FT-013, iOS only. Same handling as Google.
  Future<void> _appleSignIn() => _providerSignIn(
    'apple',
    () => ref.read(authGatewayProvider).signInWithApple(),
  );

  Future<void> _providerSignIn(
    String method,
    Future<ProviderOutcome> Function() signIn,
  ) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _errors.clear();
      _notice = null;
    });
    try {
      final outcome = await signIn();
      if (!mounted) return;
      switch (outcome) {
        case ProviderOutcome.cancelled:
          return;
        case ProviderOutcome.signedUp:
          await completeAuthHandoff(
            context,
            ref,
            event: SignupCompleted(method: method),
          );
        case ProviderOutcome.signedIn:
          await completeAuthHandoff(
            context,
            ref,
            event: SigninCompleted(method: method),
          );
      }
    } on AuthFailure catch (f) {
      if (mounted) _showFailure(f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── UI ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);

    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: SafeArea(
          child: Stack(
            children: [
              SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.space5,
                  AppSpacing.space2,
                  AppSpacing.space5,
                  AppSpacing.space3,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: BrandLockup.compact()),
                        const SizedBox(height: AppSpacing.space4),
                        AuthCard(
                          padding: const EdgeInsets.all(AppSpacing.space4),
                          child: AutofillGroup(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AuthTabs(
                                  isSignUp: _isSignUp,
                                  onChanged: _setTab,
                                ),
                                const SizedBox(height: AppSpacing.space3),
                                _TabSwitch(
                                  isSignUp: _isSignUp,
                                  slide: true,
                                  child: Column(
                                    key: ValueKey(_isSignUp),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: _isSignUp
                                        ? _signUpFields()
                                        : _signInFields(),
                                  ),
                                ),
                                _formMessage(scheme),
                                AppButton.primary(
                                  label: _isSignUp
                                      ? 'Create account'
                                      : 'Sign in',
                                  isLoading: _busy,
                                  onPressed: _busy
                                      ? null
                                      : (_isSignUp ? _createAccount : _signIn),
                                ),
                                const SizedBox(height: AppSpacing.space3),
                                const _OrDivider(),
                                const SizedBox(height: AppSpacing.space3),
                                AppButton.secondary(
                                  label: 'Continue with Google',
                                  onPressed: _busy ? null : _googleSignIn,
                                ),
                                // Apple sign-in is iOS only for launch.
                                if (defaultTargetPlatform ==
                                    TargetPlatform.iOS) ...[
                                  const SizedBox(height: AppSpacing.space3),
                                  _AppleButton(
                                    onPressed: _busy ? null : _appleSignIn,
                                  ),
                                ],
                                _TabSwitch(
                                  isSignUp: _isSignUp,
                                  child: _isSignUp
                                      ? const SizedBox(
                                          key: ValueKey(true),
                                          width: double.infinity,
                                        )
                                      : Padding(
                                          key: const ValueKey(false),
                                          padding: const EdgeInsets.only(
                                            top: AppSpacing.space1,
                                          ),
                                          child: _switchToSignUp(scheme),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _TabSwitch(
                          isSignUp: _isSignUp,
                          child: _isSignUp
                              ? const Padding(
                                  key: ValueKey(true),
                                  padding: EdgeInsets.only(
                                    top: AppSpacing.space3,
                                  ),
                                  child: _LegalLine(),
                                )
                              : const SizedBox(
                                  key: ValueKey(false),
                                  width: double.infinity,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Debug builds only; kept out of the flow so it doesn't
              // push the screen into scrolling.
              const Positioned(
                top: 0,
                right: AppSpacing.space1,
                child: DebugIntroResetButton(compact: true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _signUpFields() => [
    AppTextField(
      key: const ValueKey('signup-name'),
      controller: _name,
      hint: 'Your name',
      prefixIcon: Icons.person_outline_rounded,
      keyboardType: TextInputType.name,
      autofillHints: const [AutofillHints.name],
      textInputAction: TextInputAction.next,
      errorText: _errors[AuthField.name],
      onChanged: (_) => _clearError(AuthField.name),
    ),
    const SizedBox(height: AppSpacing.space2 + 2),
    AppTextField(
      key: const ValueKey('signup-email'),
      controller: _email,
      hint: 'Email address',
      prefixIcon: Icons.mail_outline_rounded,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      textInputAction: TextInputAction.next,
      errorText: _errors[AuthField.email],
      onChanged: (_) => _clearError(AuthField.email),
    ),
    const SizedBox(height: AppSpacing.space2 + 2),
    AppTextField(
      key: const ValueKey('signup-password'),
      controller: _password,
      hint: 'Password',
      prefixIcon: Icons.lock_outline_rounded,
      obscureText: true,
      autofillHints: const [AutofillHints.newPassword],
      textInputAction: TextInputAction.next,
      errorText: _errors[AuthField.password],
      onChanged: (_) => _clearError(AuthField.password),
    ),
    const SizedBox(height: AppSpacing.space2 + 2),
    AppTextField(
      key: const ValueKey('signup-confirm'),
      controller: _confirm,
      hint: 'Confirm password',
      prefixIcon: Icons.lock_outline_rounded,
      obscureText: true,
      autofillHints: const [AutofillHints.newPassword],
      textInputAction: TextInputAction.done,
      errorText: _errors[AuthField.confirmPassword],
      onChanged: (_) => _clearError(AuthField.confirmPassword),
      onSubmitted: (_) => _createAccount(),
      // Reaching the last field scrolls Create account into view
      // above the keyboard (earlier fields don't move the page).
      scrollPadding: _revealButtonBelow(16),
    ),
    const SizedBox(height: AppSpacing.space4),
  ];

  List<Widget> _signInFields() => [
    AppTextField(
      key: const ValueKey('signin-email'),
      controller: _siEmail,
      hint: 'Email address',
      prefixIcon: Icons.mail_outline_rounded,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      textInputAction: TextInputAction.next,
      errorText: _errors[AuthField.email],
      onChanged: (_) => _clearError(AuthField.email),
    ),
    const SizedBox(height: AppSpacing.space2 + 2),
    AppTextField(
      key: const ValueKey('signin-password'),
      controller: _siPassword,
      hint: 'Password',
      prefixIcon: Icons.lock_outline_rounded,
      obscureText: true,
      autofillHints: const [AutofillHints.password],
      textInputAction: TextInputAction.done,
      errorText: _errors[AuthField.password],
      onChanged: (_) => _clearError(AuthField.password),
      onSubmitted: (_) => _signIn(),
      // Same for Sign in; the "Forgot password?" row sits in between.
      scrollPadding: _revealButtonBelow(16 + 48 + 4),
    ),
    Align(
      alignment: Alignment.centerRight,
      child: _TextLink(
        label: 'Forgot password?',
        onTap: _busy ? null : _forgotPassword,
      ),
    ),
    const SizedBox(height: AppSpacing.space1),
  ];

  Widget _formMessage(AppColorScheme scheme) {
    final error = _errors[AuthField.form];
    final text = error ?? _notice;
    if (text == null) return const SizedBox.shrink();
    final color = error != null
        ? AppColors.statusFor(AppColors.error, isDark: scheme.isDark)
        : scheme.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.space2),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                error != null
                    ? Icons.error_outline_rounded
                    : Icons.info_outline_rounded,
                size: 16,
                color: color,
              ),
            ),
            const SizedBox(width: AppSpacing.space2),
            Expanded(
              child: Text(
                text,
                style: AppTypography.typeCaption.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchToSignUp(AppColorScheme scheme) {
    final style = AppTypography.typeBody.copyWith(color: scheme.textSecondary);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('New to UpPrism? ', style: style),
        _TextLink(label: 'Create an account', onTap: () => _setTab(true)),
      ],
    );
  }
}

/// Scroll padding for a form's last field that brings the submit button
/// into view with it. [between] is what sits between the field and the
/// button. The padding is measured from the text inside the field, so the
/// field's own inner padding and a possible error line are added too.
EdgeInsets _revealButtonBelow(double between) => EdgeInsets.fromLTRB(
  20,
  20,
  20,
  16 /* field inner padding */ +
      22 /* error line, if shown */ +
      between +
      52 /* button */ +
      12 /* breathing room */,
);

/// Pill segmented control with a raised selected pill (spec "Auth card").
/// The pill slides between the two halves; labels cross-fade colour.
class _AuthTabs extends ConsumerWidget {
  final bool isSignUp;
  final ValueChanged<bool> onChanged;

  const _AuthTabs({required this.isSignUp, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final duration = _tabMotion(context);

    Widget tab(String label, bool value) {
      final selected = isSignUp == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.space3),
                child: Center(
                  child: AnimatedDefaultTextStyle(
                    duration: duration,
                    curve: AppMotion.standardCurve,
                    style: AppTypography.typeButton.copyWith(
                      color: selected ? scheme.onPrimary : scheme.textSecondary,
                    ),
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.space1),
      decoration: BoxDecoration(
        color: scheme.surfaceSoft,
        borderRadius: AppRadius.pillRadius,
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: duration,
              curve: AppMotion.standardCurve,
              alignment: isSignUp
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              child: const FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: RaisedSurface(glow: false, child: SizedBox.expand()),
              ),
            ),
          ),
          Row(children: [tab('Create account', true), tab('Sign in', false)]),
        ],
      ),
    );
  }
}

/// Tab-switch timing: a touch longer than [AppMotion.standard] so the pill
/// and the form read as one movement. None with reduce motion on.
Duration _tabMotion(BuildContext context) => AppMotion.isReduced(context)
    ? Duration.zero
    : const Duration(milliseconds: 260);

/// Cross-fades [child] when the tab changes and eases the height between
/// the old and new content. With [slide], Create account content moves in
/// from the left and Sign in from the right, following the pill.
/// [child] must be keyed by the tab (ValueKey(isSignUp)).
class _TabSwitch extends StatelessWidget {
  final bool isSignUp;
  final bool slide;
  final Widget child;

  const _TabSwitch({
    required this.isSignUp,
    required this.child,
    this.slide = false,
  });

  @override
  Widget build(BuildContext context) {
    // Reduce motion: swap straight away. (AnimatedSize can't run with a
    // zero duration; it asserts during layout.)
    if (AppMotion.isReduced(context)) return child;
    final duration = _tabMotion(context);
    return AnimatedSize(
      duration: duration,
      curve: AppMotion.standardCurve,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: AppMotion.standardCurve,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (child, animation) {
          Widget out = FadeTransition(opacity: animation, child: child);
          if (slide) {
            final fromLeft = child.key == const ValueKey(true);
            out = SlideTransition(
              position: Tween<Offset>(
                begin: Offset(fromLeft ? -0.06 : 0.06, 0),
                end: Offset.zero,
              ).animate(animation),
              child: out,
            );
          }
          return out;
        },
        child: child,
      ),
    );
  }
}

/// Inline bold link in body text ("Forgot password?", "Create an
/// account"). Keeps a 48dp tap height without the button padding.
class _TextLink extends ConsumerWidget {
  final String label;
  final VoidCallback? onTap;

  const _TextLink({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.smRadius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: AppTypography.typeBody.copyWith(
                color: onTap == null
                    ? scheme.disabledText
                    : scheme.primaryStrong,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OrDivider extends ConsumerWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final line = Expanded(child: Divider(color: scheme.border, height: 1));
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          line,
          // Capped width so the label wraps at large text sizes instead of
          // pushing the row past the card.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.space3,
              ),
              child: Text(
                'or continue with',
                textAlign: TextAlign.center,
                style: AppTypography.typeCaption.copyWith(
                  color: scheme.textSecondary,
                ),
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// Apple's button is black with the Apple logo in both themes (their
/// guidelines), so it isn't an [AppButton] variant. Text and size match the
/// Google button above it rather than the package's own button, whose
/// text scales with height.
class _AppleButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const _AppleButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: Colors.black,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.space4,
                  vertical: AppSpacing.space3,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 20,
                      child: CustomPaint(
                        painter: AppleLogoPainter(color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.space2),
                    Flexible(
                      child: Text(
                        'Continue with Apple',
                        textAlign: TextAlign.center,
                        style: AppTypography.typeButton.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegalLine extends ConsumerWidget {
  const _LegalLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final link = TextStyle(
      color: scheme.primaryStrong,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
    );
    // Terms and Privacy pages don't exist yet (no URLs in AppConfig), so
    // these aren't tappable until they do.
    return Text.rich(
      TextSpan(
        text: 'By continuing, you agree to our ',
        children: [
          TextSpan(text: 'Terms', style: link),
          const TextSpan(text: ' and '),
          // Non-breaking space: never split "Privacy policy" across lines.
          TextSpan(text: 'Privacy\u00A0policy', style: link),
          const TextSpan(text: '.'),
        ],
      ),
      textAlign: TextAlign.center,
      style: AppTypography.typeCaption.copyWith(color: scheme.textSecondary),
    );
  }
}
