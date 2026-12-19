import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/legal/legal_links.dart';
import '../../../../core/monitoring/analytics_service.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_back_button.dart';
import '../../../auth/data/auth_gateway.dart';
import '../../../onboarding/data/consent_repository.dart';
import '../../../../core/widgets/feedback/app_skeleton.dart';

/// Every consent this parent has given, newest first (FT-056).
final consentHistoryProvider = FutureProvider.autoDispose<List<ConsentRecord>>((
  ref,
) async {
  final userId = ref.watch(authGatewayProvider).currentUserId;
  if (userId == null) return const [];
  return ref.watch(consentRepositoryProvider).history(userId);
});

/// Privacy and consent (FT-056): the optional switches, how data and AI
/// are used, and what the parent agreed to and when.
class PrivacyPage extends ConsumerStatefulWidget {
  const PrivacyPage({super.key});

  @override
  ConsumerState<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends ConsumerState<PrivacyPage> {
  /// A switch the parent just flipped, shown before the server answers.
  final Map<String, bool> _pending = {};
  String? _error;

  static const _labels = {
    ConsentDocument.productNotice: 'Support, not a diagnosis',
    ConsentDocument.childData: "Your child's information",
    ConsentDocument.terms: 'Terms of Use',
    ConsentDocument.privacy: 'Privacy Policy',
    ConsentDocument.aiProcessing: 'Plain-language summaries',
    ConsentDocument.analytics: 'Anonymous usage',
  };

  Future<void> _set(String type, bool on) async {
    setState(() {
      _pending[type] = on;
      _error = null;
    });
    try {
      await ref.read(consentRepositoryProvider).setOptional(type, on: on);
      if (type == ConsentDocument.analytics) {
        final analytics = ref.read(analyticsServiceProvider);
        on ? analytics.enable() : analytics.disable();
      }
      ref.invalidate(consentHistoryProvider);
      await ref.read(consentHistoryProvider.future);
    } catch (e) {
      debugPrint('Changing a consent failed: ${e.runtimeType}');
      if (mounted) {
        setState(
          () => _error =
              "Couldn't save that change. Check your connection and try again.",
        );
      }
    }
    if (mounted) setState(() => _pending.remove(type));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final history = ref.watch(consentHistoryProvider);
    final records = history.valueOrNull ?? const <ConsentRecord>[];

    bool isOn(String type) =>
        _pending[type] ??
        records.any(
          (r) =>
              r.type == type &&
              r.isActive &&
              r.documentVersion == ConsentDocument.version,
        );

    // Newest record per type.
    final latest = <String, ConsentRecord>{};
    for (final r in records) {
      latest.putIfAbsent(r.type, () => r);
    }
    final body = AppTypography.typeBody.copyWith(color: scheme.textSecondary);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: scheme.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: AppBackButton(
                onPressed: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.profile),
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                'Privacy and consent',
                style: AppTypography.typeTitle.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 26),
            const _Title('Your choices'),
            _Card(
              children: [
                _SwitchRow(
                  key: const ValueKey('consent-ai'),
                  title: 'Plain-language summaries',
                  note:
                      'Written with Claude, an AI model made by Anthropic. '
                      'Off means we send nothing to Anthropic.',
                  value: isOn(ConsentDocument.aiProcessing),
                  busy: _pending.containsKey(ConsentDocument.aiProcessing),
                  enabled: history.hasValue,
                  onChanged: (v) => _set(ConsentDocument.aiProcessing, v),
                ),
                _SwitchRow(
                  key: const ValueKey('consent-analytics'),
                  title: 'Share anonymous usage',
                  note:
                      'Which screens get used, to improve UpPrism. Never '
                      "your child's details.",
                  value: isOn(ConsentDocument.analytics),
                  busy: _pending.containsKey(ConsentDocument.analytics),
                  enabled: history.hasValue,
                  onChanged: (v) => _set(ConsentDocument.analytics, v),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: AppTypography.typeCaption.copyWith(
                  color: AppColors.error,
                ),
              ),
            ],
            const SizedBox(height: 26),
            const _Title('How your information is used'),
            _Card(
              children: [
                _TextBlock(
                  title: 'AI summaries',
                  text:
                      'Summaries are written with Claude, made by Anthropic. '
                      "We send your child's age in months, their results by "
                      'area, the focus areas and the suggested activities. '
                      "We never send your child's name, exact date of birth "
                      'or your email.',
                  style: body,
                ),
                _TextBlock(
                  title: 'Who can see it',
                  text:
                      "Only you can see your child's information. UpPrism "
                      'is support at home, not a diagnosis.',
                  style: body,
                ),
                _TextBlock(
                  title: 'Deleting',
                  text:
                      'Delete a child from Edit details, or your whole '
                      'account from Profile. Deleted data leaves our backups '
                      'within 30 days.',
                  style: body,
                ),
              ],
            ),
            const SizedBox(height: 26),
            const _Title('What you agreed to'),
            if (history.isLoading && records.isEmpty)
              const AppSkeletonCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeleton(width: 160, height: 14),
                    SizedBox(height: 10),
                    AppSkeleton(width: 110, height: 12),
                    SizedBox(height: 22),
                    AppSkeleton(width: 140, height: 14),
                    SizedBox(height: 10),
                    AppSkeleton(width: 120, height: 12),
                  ],
                ),
              )
            else if (history.hasError)
              Text(
                "Couldn't load your consents. Check your connection.",
                style: body,
              )
            else
              _Card(
                children: [
                  for (final type in _labels.keys)
                    if (latest[type] case final r?)
                      _RecordRow(label: _labels[type]!, record: r),
                ],
              ),
            const SizedBox(height: 26),
            const _Title('Our policies'),
            _Card(
              children: [
                _LinkRow(
                  key: const ValueKey('policy-privacy'),
                  title: 'Privacy Policy',
                  uri: LegalLinks.privacy,
                ),
                _LinkRow(
                  key: const ValueKey('policy-terms'),
                  title: 'Terms of Use',
                  uri: LegalLinks.terms,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens one of the published policies.
class _LinkRow extends ConsumerWidget {
  final String title;
  final Uri uri;

  const _LinkRow({super.key, required this.title, required this.uri});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => ref.read(legalLinkOpenerProvider)(uri),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppTypography.typeBody.copyWith(
                      fontWeight: FontWeight.w500,
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  AppIcons.caretRight,
                  size: 20,
                  color: scheme.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Title extends ConsumerWidget {
  final String text;

  const _Title(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 10),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AppTypography.typeSection.copyWith(color: scheme.textPrimary),
        ),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  final List<Widget> children;

  const _Card({required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final divider = scheme.divider;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.hairline),
        boxShadow: scheme.isDark ? null : AppShadows.elev1,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: divider),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends ConsumerWidget {
  final String title;
  final String note;
  final bool value;
  final bool busy;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    super.key,
    required this.title,
    required this.note,
    required this.value,
    required this.busy,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.typeBody.copyWith(
                      fontWeight: FontWeight.w500,
                      color: scheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    note,
                    style: AppTypography.typeCaption.copyWith(
                      color: scheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch.adaptive(
              value: value,
              activeTrackColor: scheme.primary,
              onChanged: enabled && !busy ? onChanged : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _TextBlock extends ConsumerWidget {
  final String title;
  final String text;
  final TextStyle style;

  const _TextBlock({
    required this.title,
    required this.text,
    required this.style,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.typeBody.copyWith(
              fontWeight: FontWeight.w500,
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(text, style: style),
        ],
      ),
    );
  }
}

class _RecordRow extends ConsumerWidget {
  final String label;
  final ConsentRecord record;

  const _RecordRow({required this.label, required this.record});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final date = DateFormat('d MMMM y');
    final status = record.isActive
        ? 'Accepted ${date.format(record.acceptedAt)}'
        : 'Turned off ${date.format(record.revokedAt!)}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.typeBody.copyWith(
              fontWeight: FontWeight.w500,
              color: scheme.textPrimary,
            ),
          ),
          Text(
            '$status, version ${record.documentVersion}',
            style: AppTypography.typeCaption.copyWith(
              color: scheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
