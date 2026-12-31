import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/overlays/app_bottom_sheet.dart';
import '../../../../core/widgets/brand/brand_lockup.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../onboarding/data/child_repository.dart';
import '../../data/assessment_repository.dart';
import '../../../../core/theme/app_icons.dart';

enum AssessmentIntroChoice { start, notNow }

/// Remembers per child that the parent tapped Start, so the questionnaire
/// doesn't show "Before you start" again. Not now leaves it unset, so the
/// next launch shows the sheet again.
class AssessmentIntroSeen {
  static String _key(String childId) => 'assessmentIntroStarted:$childId';

  static Future<bool> get(String childId) async =>
      (await SharedPreferences.getInstance()).getBool(_key(childId)) ?? false;

  static Future<void> set(String childId) async =>
      (await SharedPreferences.getInstance()).setBool(_key(childId), true);
}

/// Starts the child's check-in, or picks up the one in progress (FT-023),
/// and keeps it in [activeAssessmentProvider]. A failure (offline, no
/// active bank yet) is logged and doesn't block the questionnaire.
Future<StartedAssessment?> beginCheckIn(WidgetRef ref, String childId) async {
  try {
    final draft = await ref.read(assessmentRepositoryProvider).start(childId);
    ref.read(activeAssessmentProvider.notifier).state = draft;
    return draft;
  } catch (e) {
    debugPrint('Starting the check-in failed: $e');
    return null;
  }
}

/// "Before you start" (FT-021, V2 deck slide 3, Frontend Spec v3
/// Questionnaire intro). Null when the sheet is swiped away.
Future<AssessmentIntroChoice?> showAssessmentIntroSheet(
  BuildContext context, {
  required String childName,
  ChildGender? gender,
}) {
  return showAppBottomSheet<AssessmentIntroChoice>(
    context: context,
    // The cards are surface-coloured.
    background: (scheme) => scheme.background,
    builder: (_) => AssessmentIntroSheet(childName: childName, gender: gender),
    // Pinned, so Start and Not now are always in reach.
    footer: (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton.primary(
            label: 'Start questionnaire',
            trailingIcon: AppIcons.arrowRight,
            onPressed: () =>
                Navigator.of(context).pop(AssessmentIntroChoice.start),
          ),
          const SizedBox(height: AppSpacing.space2),
          AppButton.tertiary(
            label: 'Not now',
            expand: true,
            onPressed: () =>
                Navigator.of(context).pop(AssessmentIntroChoice.notNow),
          ),
        ],
      ),
    ),
  );
}

class AssessmentIntroSheet extends ConsumerWidget {
  final String childName;
  final ChildGender? gender;

  const AssessmentIntroSheet({super.key, required this.childName, this.gender});

  // Questionnaire order (FT-024).
  static const areas =
      'Fine Motor, Gross Motor, Daily Living, Sensory, '
      'Attention & Play, Cognitive, Social & Emotional, Communication';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final pronoun = switch (gender) {
      ChildGender.girl => 'her',
      ChildGender.boy => 'his',
      _ => 'their',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // One line at any text size: shrink rather than break the word.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const UpPrismMark(size: 28),
                const SizedBox(width: AppSpacing.space2),
                Text(
                  'Questionnaire',
                  style: AppTypography.typeFeature.copyWith(
                    color: scheme.primaryStrong,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.space3),
          Semantics(
            header: true,
            child: Text(
              'Before you start',
              textAlign: TextAlign.center,
              style: AppTypography.typeTitle.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            'Here\'s what to expect in $childName\'s questionnaire.',
            textAlign: TextAlign.center,
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          const SizedBox(height: AppSpacing.space5),
          _Card(
            children: [
              _FactRow(
                lead: _BigNumber('40'),
                title: 'Simple questions',
                body: 'About 10 to 15 minutes in total',
              ),
              _FactRow(
                lead: _BigNumber('8'),
                title: 'Areas of development',
                body: areas,
              ),
              _FactRow(
                lead: Icon(
                  AppIcons.pauseFill,
                  size: 36,
                  color: scheme.textPrimary,
                ),
                title: 'Stop anytime',
                body: 'Your answers save, and you pick up at the same question',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.space4),
          _Card(
            heading: 'How to answer',
            children: [
              _FactRow(
                lead: const _Dots(0),
                title: 'Not yet',
                body: 'You haven\'t seen $childName do this yet',
              ),
              _FactRow(
                lead: const _Dots(2),
                title: 'Sometimes',
                body: 'Now and then, or with a little help',
              ),
              _FactRow(
                lead: const _Dots(3),
                title: 'Consistently',
                body: 'Most days, on $pronoun own',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.space4),
          Text(
            'This isn\'t a diagnosis. It shows where $childName is today, and '
            'you can take it again any time from Progress.',
            textAlign: TextAlign.center,
            style: AppTypography.typeLabel.copyWith(
              color: scheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  final String? heading;
  final List<Widget> children;

  const _Card({this.heading, required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, color: scheme.hairline));
      rows.add(children[i]);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.space4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: scheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.space4),
              child: Semantics(
                header: true,
                child: Text(
                  heading!,
                  style: AppTypography.typeCardTitle.copyWith(
                    color: scheme.textPrimary,
                  ),
                ),
              ),
            ),
          ...rows,
        ],
      ),
    );
  }
}

class _FactRow extends ConsumerWidget {
  final Widget lead;
  final String title;
  final String body;

  const _FactRow({required this.lead, required this.title, required this.body});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.space4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: ExcludeSemantics(child: Center(child: lead)),
          ),
          const SizedBox(width: AppSpacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.typeCardTitle.copyWith(
                    color: scheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: AppTypography.typeLabel.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BigNumber extends ConsumerWidget {
  final String value;
  const _BigNumber(this.value);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return FittedBox(
      child: Text(
        value,
        style: AppTypography.typeDisplay.copyWith(color: scheme.primary),
      ),
    );
  }
}

/// ○○○, ●●○ or ●●● for the three answers.
class _Dots extends ConsumerWidget {
  final int filled;
  const _Dots(this.filled);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < filled ? scheme.primary : null,
              border: i < filled
                  ? null
                  : Border.all(color: scheme.textSecondary, width: 1.5),
            ),
          ),
      ],
    );
  }
}
