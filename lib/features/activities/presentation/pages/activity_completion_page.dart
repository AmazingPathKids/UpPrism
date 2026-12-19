import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/cards/raised_surface.dart';
import '../../../assessment/domain/results_sections.dart';
import '../../../dashboard/presentation/pages/dashboard_page.dart'
    show domainIcon;
import '../../../dashboard/data/dashboard_repository.dart';
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../data/activity_repository.dart';
import '../../../../core/theme/app_icons.dart';

/// Shown once Finish is recorded (FT-045): what was done and for how long,
/// then two optional questions that save as they're tapped (FT-046).
/// Engagement only, so no scores or progress figures.
class ActivityCompletionPage extends ConsumerStatefulWidget {
  final String activityId;
  final String? sessionId;
  final Duration? duration;

  const ActivityCompletionPage({
    super.key,
    required this.activityId,
    this.sessionId,
    this.duration,
  });

  @override
  ConsumerState<ActivityCompletionPage> createState() =>
      _ActivityCompletionPageState();
}

class _ActivityCompletionPageState
    extends ConsumerState<ActivityCompletionPage> {
  String? _difficulty;
  String? _engagement;

  /// Shows the tap at once and saves it; a failed save puts the previous
  /// answer back and says so.
  Future<void> _answer({String? difficulty, String? engagement}) async {
    final sessionId = widget.sessionId;
    if (sessionId == null) return;
    final before = (_difficulty, _engagement);
    setState(() {
      _difficulty = difficulty ?? _difficulty;
      _engagement = engagement ?? _engagement;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(activityRepositoryProvider)
          .saveFeedback(
            sessionId,
            difficulty: difficulty,
            engagement: engagement,
          );
    } catch (e) {
      debugPrint('Saving feedback failed: $e');
      if (!mounted) return;
      setState(() {
        _difficulty = before.$1;
        _engagement = before.$2;
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text("Couldn't save your answer. Please try again."),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final activityId = widget.activityId;
    final duration = widget.duration;
    final scheme = ref.watch(activeColorSchemeProvider);
    final activity = ref.watch(activityByIdProvider(activityId)).valueOrNull;
    final child = ref.watch(childNotifierProvider);
    final childName = child?.name;
    final weekCount = child == null
        ? null
        : ref
              .watch(
                completedThisWeekProvider((
                  childId: child.id,
                  activityId: activityId,
                )),
              )
              .valueOrNull;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final body = scheme.textBody;
    void home() => context.go(AppRoutes.home);

    // FT-048: the next of today's picks not done yet, other than this one.
    // None (or the plan not loaded) leaves only Back to home.
    final plan = child == null
        ? null
        : ref.watch(dashboardHomeProvider(child.id)).valueOrNull;
    final next = (plan?.today ?? const <DashboardActivity>[])
        .where((a) => !a.done && a.activityId != widget.activityId)
        .fold<DashboardActivity?>(
          null,
          (best, a) => best == null || a.slot < best.slot ? a : best,
        );

    return PopScope(
      // Back goes home: the session is finished.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) home();
      },
      child: Scaffold(
        backgroundColor: scheme.background,
        body: ListView(
          padding: EdgeInsets.fromLTRB(20, top + 8, 20, bottom + 24),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Semantics(
                button: true,
                label: 'Close',
                excludeSemantics: true,
                child: Material(
                  color: scheme.surface.withValues(
                    alpha: scheme.isDark ? 1 : 0.85,
                  ),
                  shape: CircleBorder(side: BorderSide(color: scheme.hairline)),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: home,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        AppIcons.x,
                        size: 20,
                        color: scheme.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 210,
                  height: 210,
                  child: Stack(
                    children: [
                      Center(
                        child: Icon(
                          activity == null
                              ? AppIcons.check
                              : domainIcon(activity.domainCode),
                          size: 92,
                          color: scheme.textPrimary,
                        ),
                      ),
                      Positioned(
                        right: 36,
                        bottom: 36,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scheme.background,
                              width: 3,
                            ),
                          ),
                          child: RaisedSurface(
                            borderRadius: BorderRadius.circular(27),
                            shadows: AppShadows.raisedLg(scheme),
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Icon(
                                AppIcons.check,
                                size: 24,
                                color: scheme.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Semantics(
              header: true,
              child: Text(
                activity == null ? 'Activity done' : '${activity.title}, done',
                textAlign: TextAlign.center,
                style: AppTypography.typeTitle.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              childName == null
                  ? 'Nice work today.'
                  : 'Nice work with $childName today.',
              textAlign: TextAlign.center,
              style: AppTypography.typeBodyLarge.copyWith(color: body),
            ),
            if (activity != null) ...[
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: scheme.hairline),
                  boxShadow: scheme.isDark ? null : AppShadows.elev3,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ResultsSections.nameOf(activity.domainCode),
                      style: AppTypography.typeMicro.copyWith(
                        color: scheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      activity.targetSkill,
                      style: AppTypography.typeNumeral.copyWith(
                        fontSize: 19,
                        letterSpacing: -0.01 * 19,
                        color: scheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      activity.benefits,
                      style: AppTypography.typeBody.copyWith(
                        fontSize: 14.5,
                        height: 21 / 14.5,
                        color: body,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, thickness: 1, color: scheme.divider),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          if (duration != null)
                            _Meta(AppIcons.clock, _minutes(duration)),
                          _Meta(
                            AppIcons.check,
                            '${activity.steps.length} of '
                            '${activity.steps.length} '
                            '${activity.steps.length == 1 ? 'step' : 'steps'}',
                          ),
                          if (weekCount != null)
                            _Meta(
                              AppIcons.calendarBlank,
                              '$weekCount this week',
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (widget.sessionId != null) ...[
              const SizedBox(height: 28),
              _Question(
                title: childName == null
                    ? 'How did it feel?'
                    : 'How did it feel for $childName?',
                options: const {
                  'too_easy': 'Too easy',
                  'just_right': 'Just right',
                  'too_difficult': 'Too hard',
                },
                chosen: _difficulty,
                onChosen: (v) => _answer(difficulty: v),
              ),
              const SizedBox(height: 28),
              _Question(
                title: switch (child?.gender) {
                  'girl' => 'How into it was she?',
                  'boy' => 'How into it was he?',
                  _ => 'How into it were they?',
                },
                options: const {
                  'low': 'Not really',
                  'moderate': 'A bit',
                  'high': 'Loved it',
                },
                chosen: _engagement,
                onChosen: (v) => _answer(engagement: v),
              ),
              const SizedBox(height: 12),
              Text(
                'Optional. Answers save as you tap and help shape what comes next.',
                style: AppTypography.typeCaption.copyWith(
                  color: scheme.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 28),
            AppButton.primary(label: 'Back to home', onPressed: home),
            if (next != null) ...[
              const SizedBox(height: 10),
              _NextButton(
                title: next.title,
                // Replaces the stack, so Back on the next activity goes home.
                onPressed: () => context.go(
                  AppRoutes.activity(
                    next.activityId,
                    todaysPick: next.slot == 1,
                    recommendationId: next.recommendationId,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One optional question: three equal pills, the chosen one raised.
class _Question extends ConsumerWidget {
  final String title;
  final Map<String, String> options;
  final String? chosen;
  final ValueChanged<String> onChosen;

  const _Question({
    required this.title,
    required this.options,
    required this.chosen,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final radius = BorderRadius.circular(18);
    final pills = <Widget>[];
    for (final MapEntry(key: value, value: label) in options.entries) {
      final selected = value == chosen;
      final text = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: AppTypography.typeBodyStrong.copyWith(
            color: selected ? scheme.onPrimary : scheme.textPrimary,
          ),
        ),
      );
      if (pills.isNotEmpty) pills.add(const SizedBox(width: 10));
      pills.add(
        Expanded(
          child: Semantics(
            button: true,
            selected: selected,
            label: label,
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: selected
                  ? RaisedSurface(
                      borderRadius: radius,
                      shadows: AppShadows.raisedLg(scheme),
                      child: Center(child: text),
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        boxShadow: AppShadows.elevation1(scheme.isDark),
                      ),
                      child: Material(
                        color: scheme.isDark ? scheme.surface : Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: radius,
                          side: BorderSide(color: scheme.hairline),
                        ),
                        shadowColor: Colors.transparent,
                        child: InkWell(
                          borderRadius: radius,
                          onTap: () => onChosen(value),
                          child: Center(child: text),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: AppTypography.typeSection.copyWith(
              color: scheme.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: pills,
          ),
        ),
      ],
    );
  }
}

/// One item in the card footer: a small icon and a caption.
class _Meta extends ConsumerWidget {
  final IconData icon;
  final String label;

  const _Meta(this.icon, this.label);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: scheme.textSecondary),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.typeCaption.copyWith(
            color: scheme.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// "9 min", at least 1.
String _minutes(Duration d) {
  final m = (d.inSeconds / 60).round();
  return '${m < 1 ? 1 : m} min';
}

/// "Next: <title>" under Back to home: a quiet soft-filled pill.
class _NextButton extends ConsumerWidget {
  final String title;
  final VoidCallback onPressed;

  const _NextButton({required this.title, required this.onPressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final ink = scheme.primaryStrong;
    return Semantics(
      button: true,
      label: 'Next: $title',
      excludeSemantics: true,
      child: Material(
        color: scheme.primary.withValues(alpha: scheme.isDark ? 0.14 : 0.08),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      'Next: $title',
                      textAlign: TextAlign.center,
                      style: AppTypography.typeButton.copyWith(
                        fontSize: 16,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(AppIcons.arrowRight, size: 18, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
