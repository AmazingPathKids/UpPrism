import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/buttons/app_back_button.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/cards/raised_surface.dart';
import '../../../../core/widgets/layout/status_bar_backing.dart';
import '../../../assessment/data/ai_summary_repository.dart';
import '../../../assessment/domain/results_sections.dart';
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../../dashboard/presentation/pages/dashboard_page.dart'
    show domainIcon;
import '../../data/activity_repository.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/widgets/feedback/app_skeleton.dart';

/// Activity detail (FT-042): what the activity is, why it helps, what you
/// need and how to do it, with Start pinned at the bottom. Reached from
/// Home and (later) search through the same route. Anything that isn't a
/// published activity with complete content shows a safe unavailable state.
class ActivityPage extends ConsumerWidget {
  final String activityId;

  /// Opened from Today's pick on Home; labels the top bar.
  final bool todaysPick;

  /// The pick this was opened from, if any; the session links to it.
  final String? recommendationId;

  const ActivityPage({
    super.key,
    required this.activityId,
    this.todaysPick = false,
    this.recommendationId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final activity = ref.watch(activityByIdProvider(activityId));
    return Scaffold(
      backgroundColor: scheme.background,
      body: activity.when(
        data: (a) => a == null
            ? const _Unavailable()
            : StatusBarBacking(
                child: _Detail(
                  activity: a,
                  todaysPick: todaysPick,
                  recommendationId: recommendationId,
                ),
              ),
        loading: () => const _DetailSkeleton(),
        error: (e, _) => _LoadFailed(
          onRetry: () => ref.invalidate(activityByIdProvider(activityId)),
        ),
      ),
    );
  }
}

/// Detail loading: back button (live, so the parent can leave), the area
/// icon, chips, title and summary, then the first two sections.
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading activity',
      child: SafeArea(
        bottom: false,
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: AppBackButton(
                onPressed: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.home),
              ),
            ),
            const SizedBox(height: 40),
            const Center(child: AppSkeleton.circle(size: 104)),
            const SizedBox(height: 44),
            Row(
              children: [
                for (final w in const [110.0, 86.0, 96.0]) ...[
                  AppSkeleton(
                    width: w,
                    height: 34,
                    borderRadius: AppRadius.pillRadius,
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 22),
            const AppSkeleton(width: 190, height: 28),
            const SizedBox(height: 14),
            const AppSkeleton(width: 250, height: 14),
            const SizedBox(height: 44),
            const AppSkeleton(width: 140, height: 20),
            const SizedBox(height: 16),
            const AppSkeletonLines(lines: 2, height: 13),
            const SizedBox(height: 36),
            const AppSkeleton(width: 150, height: 20),
            const SizedBox(height: 16),
            AppSkeletonCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  for (final w in const [110.0, 80.0])
                    SizedBox(
                      height: 52,
                      child: Row(
                        children: [
                          const AppSkeleton(width: 24, height: 24),
                          const SizedBox(width: 16),
                          AppSkeleton(width: w, height: 14),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// text-body: #3E5656 light, #C9D6D4 dark (spec 4.4, 4.13).
Color _textBody(AppColorScheme s) => s.textBody;

/// "Ages 2 to 3" from the month range.
/// Bands as in the library: 12–23 months is "1 to 2", 48–71 is "4 to 5".
String _ages(int minMonths, int maxMonths) {
  final from = minMonths ~/ 12;
  final to = (maxMonths ~/ 12).clamp(from + 1, 99);
  return 'Ages $from to $to';
}

String _capitalised(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class _Detail extends ConsumerWidget {
  final Activity activity;
  final bool todaysPick;
  final String? recommendationId;

  const _Detail({
    required this.activity,
    required this.todaysPick,
    required this.recommendationId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final pad = MediaQuery.paddingOf(context);
    final color = scheme.textPrimary;
    final domain = ResultsSections.nameOf(activity.domainCode);

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.only(bottom: pad.bottom + 122),
          children: [
            _Panel(
              activity: activity,
              todaysPick: todaysPick,
              color: color,
              domain: domain,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Heading('Why this helps'),
                  const SizedBox(height: AppSpacing.space3),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Text(
                            activity.benefits,
                            style: AppTypography.typeBody.copyWith(
                              color: _textBody(scheme),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _WhyForChild(activityId: activity.id, color: color),
                  if (activity.materials.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    _Heading('What you need'),
                    const SizedBox(height: AppSpacing.space3),
                    _Materials(items: activity.materials),
                  ],
                  const SizedBox(height: 26),
                  _Heading('How to do it'),
                  const SizedBox(height: AppSpacing.space3),
                  _Steps(steps: activity.steps),
                  if (activity.safetyNotes != null) ...[
                    const SizedBox(height: 18),
                    _Tip(text: activity.safetyNotes!),
                  ],
                ],
              ),
            ),
          ],
        ),
        // Start stays pinned over a fade so the last lines scroll under it.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Stack(
            children: [
              // The fade is only paint: drags on it still scroll the page.
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.4, 1],
                        colors: [
                          scheme.background.withValues(alpha: 0),
                          scheme.background.withValues(alpha: 0.95),
                          scheme.background,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 36, 20, pad.bottom + 12),
                child: _StartButton(
                  activity: activity,
                  recommendationId: recommendationId,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens a session on the server, then moves on. Taps while it's working
/// are ignored, and the server returns the same session for any repeat.
class _StartButton extends ConsumerStatefulWidget {
  final Activity activity;
  final String? recommendationId;

  const _StartButton({required this.activity, this.recommendationId});

  @override
  ConsumerState<_StartButton> createState() => _StartButtonState();
}

class _StartButtonState extends ConsumerState<_StartButton> {
  bool _starting = false;

  Future<void> _start() async {
    if (_starting) return;
    final child = ref.read(childNotifierProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (child == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't start. Try again.")),
      );
      return;
    }
    setState(() => _starting = true);
    try {
      final session = await ref
          .read(activityRepositoryProvider)
          .startSession(
            child.id,
            widget.activity.id,
            recommendationId: widget.recommendationId,
          );
      if (!mounted) return;
      context.push(
        AppRoutes.activitySession(
          widget.activity.id,
          session.id,
          session.startedAt,
        ),
      );
    } on ActivityUnavailableException {
      // Unpublished since it was opened: show the unavailable state.
      ref.invalidate(activityByIdProvider(widget.activity.id));
    } catch (e) {
      debugPrint('Starting the activity failed: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't start. Try again.")),
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppButton.primary(
    label: 'Start activity',
    trailingIcon: AppIcons.arrowRight,
    isLoading: _starting,
    onPressed: _start,
  );
}

class _Panel extends ConsumerWidget {
  final Activity activity;
  final bool todaysPick;
  final Color color;
  final String domain;

  const _Panel({
    required this.activity,
    required this.todaysPick,
    required this.color,
    required this.domain,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(20, top, 20, 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: scheme.panelColors,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(34)),
        boxShadow: scheme.isDark ? null : AppShadows.elev3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The label is centred on the screen whatever the back
          // button's width.
          Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: AppBackButton(
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go(AppRoutes.home),
                ),
              ),
              Text(
                todaysPick ? "Today's pick" : 'Activity',
                textAlign: TextAlign.center,
                style: AppTypography.typeBodyStrong.copyWith(
                  color: _textBody(scheme),
                ),
              ),
            ],
          ),
          // The halo runs 7pt under the chips, as drawn; its edge is
          // transparent so the overlap doesn't show.
          SizedBox(
            height: 193,
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: 200,
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: Icon(
                    domainIcon(activity.domainCode),
                    size: 88,
                    color: scheme.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          Wrap(
            spacing: AppSpacing.space2,
            runSpacing: AppSpacing.space2,
            children: [
              _Chip(text: domain, color: color),
              _Chip(
                icon: AppIcons.clock,
                text: '${activity.durationMinutes} min',
                color: scheme.textPrimary,
              ),
              _Chip(
                text: _ages(activity.ageMinMonths, activity.ageMaxMonths),
                color: scheme.textPrimary,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(
              activity.title,
              style: AppTypography.typeDisplay.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            activity.targetSkill,
            style: AppTypography.typeBodyLarge.copyWith(
              color: _textBody(scheme),
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends ConsumerWidget {
  final IconData? icon;
  final String text;
  final Color color;

  const _Chip({this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      constraints: const BoxConstraints(minHeight: 34),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: scheme.isDark ? 0.6 : 0.8),
        borderRadius: AppRadius.pillRadius,
        border: Border.all(color: scheme.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              style: AppTypography.typeCaptionStrong.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why this activity was picked for this child, from the summary
/// (SCRUM-124). Nothing when the activity isn't in their plan, the summary
/// isn't there or the server can't be reached.
class _WhyForChild extends ConsumerWidget {
  final String activityId;
  final Color color;

  const _WhyForChild({required this.activityId, required this.color});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final child = ref.watch(childNotifierProvider);
    if (child == null) return const SizedBox.shrink();
    final text = ref
        .watch(aiSummaryProvider(child.id))
        .valueOrNull
        ?.activityRationales[activityId];
    if (text == null) return const SizedBox.shrink();
    final name = child.name.trim();
    return Container(
      key: const ValueKey('activity-why-for-child'),
      margin: const EdgeInsets.only(top: AppSpacing.space4),
      padding: const EdgeInsets.all(AppSpacing.space4),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: scheme.isDark ? 1 : 0.88),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name.isEmpty ? 'For your child' : 'For $name',
            style: AppTypography.typeLabel.copyWith(
              color: scheme.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.space1),
          Text(
            text,
            style: AppTypography.typeBody.copyWith(color: _textBody(scheme)),
          ),
        ],
      ),
    );
  }
}

class _Heading extends ConsumerWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Semantics(
      header: true,
      child: Text(
        text,
        style: AppTypography.typeSection.copyWith(color: scheme.textPrimary),
      ),
    );
  }
}

/// "What you need": a checklist the parent can tick while gathering.
/// Ticks are only on this screen; they aren't saved.
class _Materials extends ConsumerStatefulWidget {
  final List<String> items;
  const _Materials({required this.items});

  @override
  ConsumerState<_Materials> createState() => _MaterialsState();
}

class _MaterialsState extends ConsumerState<_Materials> {
  final _got = <int>{};

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: scheme.isDark ? 1 : 0.88),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.hairline),
        boxShadow: scheme.isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0D112E30),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        children: [
          for (var i = 0; i < widget.items.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: scheme.border,
              ),
            _CheckRow(
              text: _capitalised(widget.items[i]),
              checked: _got.contains(i),
              onTap: () => setState(
                () => _got.contains(i) ? _got.remove(i) : _got.add(i),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CheckRow extends ConsumerWidget {
  final String text;
  final bool checked;
  final VoidCallback onTap;

  const _CheckRow({
    required this.text,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    const radius = BorderRadius.all(Radius.circular(8));
    final box = checked
        ? RaisedSurface(
            borderRadius: radius,
            glow: false,
            child: SizedBox.square(
              dimension: 24,
              child: Icon(AppIcons.check, size: 16, color: scheme.onPrimary),
            ),
          )
        : Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: radius,
              border: Border.all(
                // Control outline at 3:1 or more (spec 12).
                color: scheme.borderStrong,
              ),
            ),
          );
    return Semantics(
      checked: checked,
      label: text,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                box,
                const SizedBox(width: AppSpacing.space3),
                Expanded(
                  child: Text(
                    text,
                    style: AppTypography.typeBody.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Numbered steps in order, joined by a thin line.
class _Steps extends ConsumerWidget {
  final List<String> steps;
  const _Steps({required this.steps});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    // First title line height at the user's text size; the number circle
    // centres on it.
    final line = MediaQuery.textScalerOf(context).scale(22);
    final circleTop = line > 30 ? (line - 30) / 2 : 0.0;
    final textTop = line < 30 ? (30 - line) / 2 : 0.0;
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Semantics(
            label: 'Step ${i + 1} of ${steps.length}: ${steps[i]}',
            excludeSemantics: true,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 30,
                    child: Column(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          margin: EdgeInsets.only(top: circleTop),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.surfaceSoft,
                          ),
                          child: Text(
                            '${i + 1}',
                            textScaler: TextScaler.noScaling,
                            style: AppTypography.typeMonogram.copyWith(
                              fontSize: 14,
                              color: scheme.isDark
                                  ? scheme.primary
                                  : scheme.primaryStrong,
                            ),
                          ),
                        ),
                        if (i < steps.length - 1)
                          Expanded(
                            child: Container(width: 2, color: scheme.hairline),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: textTop,
                        bottom: i < steps.length - 1 ? 18 : 0,
                      ),
                      child: _StepText(steps[i]),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A step reads as a short title with its detail under it. Library steps
/// are one sentence; where it has a dash ("Gather what you need — plate,
/// paper, crayon") the part before is the title and the rest the detail.
class _StepText extends ConsumerWidget {
  final String step;
  const _StepText(this.step);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final cut = step.indexOf(' — ');
    final title = cut < 0 ? step : step.substring(0, cut).trim();
    final detail = cut < 0 ? '' : _capitalised(step.substring(cut + 3).trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTypography.typeCardLabel.copyWith(
            fontSize: 16,
            height: 22 / 16,
            letterSpacing: 0,
            color: scheme.textPrimary,
          ),
        ),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            detail,
            style: AppTypography.typeBody.copyWith(
              fontSize: 14.5,
              height: 21 / 14.5,
              color: _textBody(scheme),
            ),
          ),
        ],
      ],
    );
  }
}

/// Safety note under the steps, as a gentle tip.
class _Tip extends ConsumerWidget {
  final String text;
  const _Tip({required this.text});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(AppIcons.heart, size: 17, color: scheme.textSecondary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: AppTypography.typeCaption.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 21 / 14,
              color: scheme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _Unavailable extends ConsumerWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return _Message(
      title: "This activity isn't available",
      body: 'It may have been updated or removed. Pick another one from Home.',
      action: AppButton.primary(
        label: 'Back to Home',
        onPressed: () => context.go(AppRoutes.home),
      ),
      scheme: scheme,
    );
  }
}

class _LoadFailed extends ConsumerWidget {
  final VoidCallback onRetry;
  const _LoadFailed({required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return _Message(
      title: "Couldn't load this activity",
      body: 'Check your connection and try again.',
      action: AppButton.primary(label: 'Try again', onPressed: onRetry),
      scheme: scheme,
    );
  }
}

class _Message extends StatelessWidget {
  final String title;
  final String body;
  final Widget action;
  final AppColorScheme scheme;

  const _Message({
    required this.title,
    required this.body,
    required this.action,
    required this.scheme,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.space5),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: AppTypography.typeTitle.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.space2),
            Text(
              body,
              textAlign: TextAlign.center,
              style: AppTypography.typeBody.copyWith(
                color: scheme.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.space5),
            action,
          ],
        ),
      ),
    );
  }
}
