import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/legal/legal_links.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_back_button.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../auth/data/auth_gateway.dart';
import '../../../auth/domain/auth_failure.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../auth/presentation/widgets/auth_step_scaffold.dart';
import '../../data/consent_repository.dart';
import '../../../../core/theme/app_icons.dart';

/// "Before we begin" (FT-017, Frontend Spec v3 Consent): three required
/// acknowledgements, one optional opt-in, then the child profile. Nothing
/// about the child exists until this is accepted; Back and "Not now" sign
/// out.
class ConsentPage extends ConsumerStatefulWidget {
  const ConsentPage({super.key});

  @override
  ConsumerState<ConsentPage> createState() => _ConsentPageState();
}

class _ConsentPageState extends ConsumerState<ConsentPage> with LegalLinkTaps {
  bool _notDiagnosis = false;
  bool _childInfo = false;
  bool _termsPrivacy = false;
  bool _summaries = false;

  bool _saving = false;
  String? _error;

  bool get _allRequired => _notDiagnosis && _childInfo && _termsPrivacy;

  Future<void> _agree() async {
    if (!_allRequired || _saving) return;
    final userId = ref.read(authGatewayProvider).currentUserId;
    if (userId == null) return _notNow();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(consentRepositoryProvider).accept(userId, {
        ...ConsentDocument.required,
        if (_summaries) ConsentDocument.aiProcessing,
      });
      if (mounted) context.go(AppRoutes.onboardingChildProfile);
    } catch (e) {
      debugPrint('Saving consent failed: ${e.runtimeType}');
      if (mounted) setState(() => _error = AuthFailure.network.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _notNow() async {
    await ref.read(authGatewayProvider).signOut();
    if (mounted) context.go(AppRoutes.signIn);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final link = TextStyle(
      color: scheme.primaryStrong,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
    );
    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space6,
                    vertical: AppSpacing.space2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AppBackButton(
                          onPressed: _saving ? null : _notNow,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.space4),
                      Semantics(
                        header: true,
                        child: Text(
                          'Before we begin',
                          style: AppTypography.typeTitle.copyWith(
                            color: scheme.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.space2),
                      Text(
                        'Three things to agree on before you add your child.',
                        style: AppTypography.typeBodyLarge.copyWith(
                          color: scheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.space6),
                      _ConsentCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _ConsentRow(
                              key: const ValueKey('consent-not-diagnosis'),
                              title: 'Support, not a diagnosis',
                              body: const TextSpan(
                                text:
                                    'UpPrism suggests everyday activities to support '
                                    'your child. It doesn’t diagnose anything or '
                                    'replace your doctor, therapist or other '
                                    'professionals.',
                              ),
                              value: _notDiagnosis,
                              onChanged: (v) =>
                                  setState(() => _notDiagnosis = v),
                            ),
                            Divider(height: 1, color: scheme.border),
                            _ConsentRow(
                              key: const ValueKey('consent-child-info'),
                              title: 'Your child’s information',
                              body: const TextSpan(
                                text:
                                    'We keep what you tell us about your child private '
                                    'and use it only to tailor activities. You can '
                                    'download or delete it at any time.',
                              ),
                              value: _childInfo,
                              onChanged: (v) => setState(() => _childInfo = v),
                            ),
                            Divider(height: 1, color: scheme.border),
                            _ConsentRow(
                              key: const ValueKey('consent-terms'),
                              title: 'Terms and privacy',
                              body: TextSpan(
                                text: 'I agree to the ',
                                children: [
                                  TextSpan(
                                    text: 'Terms of Use',
                                    style: link,
                                    recognizer: termsTap,
                                  ),
                                  const TextSpan(text: ' and '),
                                  TextSpan(
                                    text: 'Privacy\u00A0Policy',
                                    style: link,
                                    recognizer: privacyTap,
                                  ),
                                  const TextSpan(text: '.'),
                                ],
                              ),
                              value: _termsPrivacy,
                              onChanged: (v) =>
                                  setState(() => _termsPrivacy = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.space6),
                      Text(
                        'Optional',
                        style: AppTypography.typeSection.copyWith(
                          color: scheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.space3),
                      _ConsentCard(
                        child: _ConsentRow(
                          key: const ValueKey('consent-summaries'),
                          title: 'Plain-language summaries',
                          body: const TextSpan(
                            text:
                                'Let AI write a simple summary of your child’s results. '
                                'Names and identifying details are removed first.',
                          ),
                          value: _summaries,
                          onChanged: (v) => setState(() => _summaries = v),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: AppSpacing.space4),
                        AuthFormMessage(_error!),
                      ],
                      const SizedBox(height: AppSpacing.space4),
                    ],
                  ),
                ),
              ),
              // Pinned so Not now is always on screen; the cards scroll above.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.space6,
                  AppSpacing.space3,
                  AppSpacing.space6,
                  AppSpacing.space2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppButton.primary(
                      label: 'Agree and continue',
                      trailingIcon: AppIcons.arrowRight,
                      isLoading: _saving,
                      onPressed: _allRequired && !_saving ? _agree : null,
                    ),
                    const SizedBox(height: AppSpacing.space1),
                    Center(
                      child: AppButton.tertiary(
                        label: 'Not now',
                        onPressed: _saving ? null : _notNow,
                      ),
                    ),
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

/// The deck's grouped card; clipped so row ripples keep its corners.
class _ConsentCard extends StatelessWidget {
  final Widget child;

  const _ConsentCard({required this.child});

  @override
  Widget build(BuildContext context) => AuthCard(
    padding: EdgeInsets.zero,
    child: ClipRRect(
      borderRadius: AppRadius.xlRadius,
      child: Material(type: MaterialType.transparency, child: child),
    ),
  );
}

/// A checkbox with a bold title and a secondary description; the whole
/// row is the tap target.
class _ConsentRow extends ConsumerWidget {
  final String title;
  final InlineSpan body;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ConsentRow({
    super.key,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return MergeSemantics(
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.space4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: value,
                  onChanged: (v) => onChanged(v ?? false),
                  activeColor: scheme.primary,
                  checkColor: scheme.onPrimary,
                  side: BorderSide(color: scheme.controlEdge, width: 1.5),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(5)),
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: AppSpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.typeBody.copyWith(
                        color: scheme.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      body,
                      style: AppTypography.typeCaption.copyWith(
                        color: scheme.textSecondary,
                      ),
                    ),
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
