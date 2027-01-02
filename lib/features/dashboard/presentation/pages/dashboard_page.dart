import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/widgets/navigation/app_bottom_nav.dart';
import '../../../../core/widgets/navigation/nav_tint.dart';
import '../../../../core/network/connectivity.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/services/navigation_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/feedback/app_skeleton.dart';
import '../../../../core/widgets/feedback/offline_banner.dart';
import '../../../../core/widgets/layout/status_bar_backing.dart';
import '../../../assessment/domain/results_sections.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../../core/widgets/cards/done_list.dart';
import '../../../../core/widgets/cards/raised_surface.dart';
import '../../../../core/widgets/cards/liquid_glass_card.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../data/dashboard_repository.dart';
import '../../../../core/theme/app_icons.dart';

/// The parent's first name for the greeting, empty when unknown.
final parentFirstNameProvider = Provider<String>((ref) {
  final full =
      ref.watch(authProvider).user?.userMetadata?['full_name'] as String?;
  return full?.trim().split(RegExp(r'\s+')).first ?? '';
});

/// Home (FT-041): what to do with the child today. Focus areas, the week,
/// Today's pick and the rest of today's activities, then what was done
/// recently. Pull down to refresh; it re-reads today's plan, it never
/// makes a second one.
class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  bool _loadingChild = false;
  bool _childFailed = false;

  /// The past day open from the week strip; null for today.
  DateTime? _day;

  @override
  void initState() {
    super.initState();
    if (ref.read(childNotifierProvider) == null) _loadChild();
  }

  Future<void> _loadChild() async {
    setState(() {
      _loadingChild = true;
      _childFailed = false;
    });
    try {
      await NavigationService.loadActiveChildIfAny(ref);
    } catch (e) {
      debugPrint('Loading the child failed: $e');
      if (mounted) setState(() => _childFailed = true);
    }
    if (mounted) setState(() => _loadingChild = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final child = ref.watch(childNotifierProvider);
    final Widget body;
    if (child == null) {
      body = _childFailed || !_loadingChild
          ? SafeArea(child: _HomeError(onRetry: _loadChild))
          : const SafeArea(child: _HomeLoading());
    } else {
      final home = ref.watch(dashboardHomeProvider(child.id));
      Future<void> refresh() => ref
          .refresh(dashboardHomeProvider(child.id).future)
          .then((_) {}, onError: (Object _) {}); // shown as the banner
      // Back online: refresh what was loaded while offline.
      ref.listen(onlineProvider, (was, now) {
        if (was?.valueOrNull == false && now.valueOrNull == true) refresh();
      });
      // Something was just finished: show it on today.
      ref.listen(dashboardHomeProvider(child.id), (was, now) {
        final before = was?.valueOrNull?.completedTotal;
        final after = now.valueOrNull?.completedTotal;
        if (_day != null && before != null && after != null && after > before) {
          setState(() => _day = null);
        }
      });
      final online = ref.isOnline;
      final loaded = home.valueOrNull;
      // A day that has left the strip (a new week) falls back to today.
      final day =
          loaded != null &&
              loaded.week.any(
                (w) =>
                    DateUtils.isSameDay(w.$1, _day) &&
                    w.$1.isBefore(DateUtils.dateOnly(loaded.day)),
              )
          ? _day
          : null;
      body = loaded != null
          ? _Home(
              home: loaded,
              day: day,
              onSelectDay: (d) => setState(
                () => _day = DateUtils.isSameDay(d, loaded.day) ? null : d,
              ),
              offline: home.hasError || !online,
              connected: online,
              refreshing: home.isRefreshing,
              onRefresh: refresh,
            )
          : home.hasError
          ? SafeArea(child: _HomeError(onRetry: refresh))
          : const SafeArea(child: _HomeLoading());
    }
    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(child: StatusBarBacking(child: body)),
    );
  }
}

class _Home extends ConsumerWidget {
  final DashboardHome home;

  /// The past day being looked at; null for today.
  final DateTime? day;
  final ValueChanged<DateTime> onSelectDay;
  final bool offline;
  final bool connected;
  final bool refreshing;
  final Future<void> Function() onRefresh;

  const _Home({
    required this.home,
    required this.day,
    required this.onSelectDay,
    required this.offline,
    this.connected = true,
    required this.refreshing,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final first = ref.watch(parentFirstNameProvider);
    final now = DateTime.now();
    final greeting = now.hour < 12
        ? 'Good morning'
        : now.hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    final pick = home.todaysPick;
    final others = [
      for (final a in home.today)
        if (!a.isTodaysPick) a,
    ];
    final today = DateUtils.dateOnly(home.day);
    final earlier = [
      for (final r in home.recent)
        if (DateUtils.dateOnly(r.completedAt.toLocal()).isBefore(today)) r,
    ];
    final selected = day;
    final pastDay = selected == null
        ? null
        : dashboardDayProvider((childId: home.childId, day: selected));
    final past = pastDay == null ? null : ref.watch(pastDay);
    Future<void> refreshAll() => Future.wait([
      onRefresh(),
      if (pastDay != null)
        ref.refresh(pastDay.future).then((_) {}, onError: (Object _) {}),
    ]);

    return RefreshIndicator(
      color: scheme.primary,
      onRefresh: refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Clears the floating tab bar.
        padding: EdgeInsets.only(bottom: AppBottomNav.contentPadding(context)),
        children: [
          // Soft top panel from the top through Today's pick.
          Container(
            // The greeting sits where the other tabs' titles do.
            padding: EdgeInsets.fromLTRB(
              AppSpacing.space5,
              MediaQuery.paddingOf(context).top + AppSpacing.space6,
              AppSpacing.space5,
              22,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: scheme.panelColors,
              ),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(34),
              ),
              boxShadow: scheme.isDark ? null : AppShadows.elev3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (offline) ...[
                  OfflineBanner(
                    onRetry: onRefresh,
                    busy: refreshing,
                    connected: connected,
                  ),
                  const SizedBox(height: AppSpacing.space4),
                ],
                Semantics(
                  header: true,
                  child: Text(
                    first.isEmpty ? greeting : '$greeting, $first',
                    style: AppTypography.typeTitle.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space6),
                const _SectionTitle(title: 'Focus areas', action: 'Change'),
                const SizedBox(height: AppSpacing.space3),
                // Fixed-width columns: cap text growth so words don't
                // break mid-way at the largest sizes.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: _FocusAreas(focus: home.focusAreas),
                ),
                const SizedBox(height: 18),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: _WeekStrip(
                    week: home.week,
                    today: today,
                    selected: selected ?? today,
                    onSelect: onSelectDay,
                  ),
                ),
                const SizedBox(height: 22),
                // Today's pick block: a faint teal rule above, no card.
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: scheme.hairline)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: selected != null
                        ? _PastDaySummary(day: selected, home: past)
                        : pick == null
                        ? _NoPlan(onRetry: onRefresh, busy: refreshing)
                        : _TodaysPick(activity: pick),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.space5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (past != null)
                  _PastDay(home: past, onRetry: refreshAll)
                else ...[
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.space6),
                    _SectionTitle(
                      title: 'Also for today',
                      trailing:
                          '${home.doneToday} of ${home.today.length} done',
                    ),
                    const SizedBox(height: 9),
                    _ActivityGrid(activities: others),
                  ],
                  if (earlier.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.space5),
                    const _SectionTitle(title: 'Recently done'),
                    const SizedBox(height: AppSpacing.space2),
                    _DoneActivities(done: earlier, today: today),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon per domain, as in the deck's focus area tiles.
IconData domainIcon(String code) => switch (code) {
  'fine_motor' => AppIcons.handPalm,
  'gross_motor' => AppIcons.personSimpleRun,
  'daily_living' => AppIcons.forkKnife,
  'sensory' => AppIcons.handPointing,
  'attention_play' => AppIcons.puzzlePiece,
  'cognitive' => AppIcons.lightbulb,
  'social_emotional' => AppIcons.heart,
  'communication' => AppIcons.chatCircle,
  _ => AppIcons.circle,
};

class _SectionTitle extends ConsumerWidget {
  final String title;
  final String? trailing;

  /// Link on the right, e.g. Change. Shown disabled until it has a flow.
  final String? action;

  const _SectionTitle({required this.title, this.trailing, this.action});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: AppTypography.typeSection.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
        ),
        if (action != null)
          Semantics(
            button: true,
            enabled: false,
            label: '$action, coming soon',
            excludeSemantics: true,
            child: Text(
              action!,
              style: AppTypography.typeLabel.copyWith(
                color: scheme.primary.withValues(alpha: 0.5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (trailing != null)
          Text(
            trailing!,
            style: AppTypography.typeCaption.copyWith(
              color: scheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}

class _FocusAreas extends ConsumerWidget {
  final List<DashboardFocus> focus;

  const _FocusAreas({required this.focus});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return LiquidGlassCard(
      radius: AppRadius.xl,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < focus.length; i++) ...[
              if (i > 0) VerticalDivider(width: 1, color: scheme.hairline),
              Expanded(child: _FocusTile(focus: focus[i])),
            ],
          ],
        ),
      ),
    );
  }
}

class _FocusTile extends ConsumerWidget {
  final DashboardFocus focus;

  const _FocusTile({required this.focus});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    // Full ink: the muted tone is too faint over the glass.
    final color = scheme.textPrimary;
    final name = ResultsSections.nameOf(focus.domainCode);
    final level = focus.displayLevel;
    return Semantics(
      label:
          'Focus area ${focus.rank}: $name'
          '${level == null ? '' : ', $level'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.space2,
          vertical: AppSpacing.space4,
        ),
        child: Column(
          children: [
            Icon(
              domainIcon(focus.domainCode),
              color: scheme.textPrimary,
              size: 26,
            ),
            const SizedBox(height: AppSpacing.space2),
            Text(
              name,
              textAlign: TextAlign.center,
              style: AppTypography.typeCardLabel.copyWith(color: color),
            ),
            if (level != null) ...[
              const SizedBox(height: AppSpacing.space1),
              _LevelDots(level: level),
            ],
          ],
        ),
      ),
    );
  }
}

class _LevelDots extends ConsumerWidget {
  final String level;

  const _LevelDots({required this.level});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final color = scheme.isDark ? scheme.textPrimary : scheme.primaryStrong;
    final filled = switch (level) {
      'Consistent' => 3,
      'Building' => 2,
      _ => 1,
    };
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.space1,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < filled ? color : null,
                  border: i < filled
                      ? null
                      : Border.all(color: color, width: 1),
                ),
              ),
          ],
        ),
        Text(level, style: AppTypography.typeMicro.copyWith(color: color)),
      ],
    );
  }
}

class _WeekStrip extends ConsumerWidget {
  final List<(DateTime, int)> week;
  final DateTime today;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  const _WeekStrip({
    required this.week,
    required this.today,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Row(
      children: [
        for (final (day, done) in week)
          Expanded(
            child: Builder(
              builder: (context) {
                final isToday = DateUtils.isSameDay(day, today);
                final future = day.isAfter(today);
                final open = DateUtils.isSameDay(day, selected);
                final text = future ? scheme.disabledText : scheme.textPrimary;
                return Semantics(
                  button: true,
                  enabled: !future,
                  selected: open,
                  onTap: future ? null : () => onSelect(day),
                  label:
                      '${DateFormat('EEEE d').format(day)}'
                      '${isToday ? ', today' : ''}'
                      '${done > 0 ? ', $done done' : ''}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: future ? null : () => onSelect(day),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      constraints: const BoxConstraints(minHeight: 70),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: AppSpacing.space2,
                      ),
                      decoration: BoxDecoration(
                        color: open ? scheme.surface : null,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        // Dark has no shadow to lift the open day, so outline it.
                        border: open && !scheme.isDark
                            ? null
                            : Border.all(
                                color: open ? scheme.primary : scheme.hairline,
                              ),
                        boxShadow: open && !scheme.isDark
                            ? AppShadows.elev2
                            : null,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat('E').format(day).substring(0, 2),
                            style: AppTypography.typeCaption.copyWith(
                              color: isToday ? scheme.primary : text,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${day.day}',
                            style: AppTypography.typeNumeral.copyWith(
                              color: text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// A past day's date and how much was done, in Today's pick's place.
class _PastDaySummary extends ConsumerWidget {
  final DateTime day;
  final AsyncValue<DashboardHome>? home;

  const _PastDaySummary({required this.day, required this.home});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final loaded = home?.valueOrNull;
    final done = loaded == null
        ? null
        : loaded.doneToday + loaded.alsoDone.length;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              DateFormat('EEEE, d MMMM').format(day),
              style: AppTypography.typeFeature.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.space1),
          Text(
            switch (done) {
              null => home?.hasError ?? false ? '' : 'Loading',
              0 => 'No activities done',
              1 => '1 activity done',
              _ => '$done activities done',
            },
            style: AppTypography.typeLabel.copyWith(
              color: scheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// What was picked for a past day, and anything else finished then.
class _PastDay extends ConsumerWidget {
  final AsyncValue<DashboardHome> home;
  final Future<void> Function() onRetry;

  const _PastDay({required this.home, required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = home.valueOrNull;
    if (loaded == null && home.hasError && !home.isLoading) {
      return _PastDayNote(
        title: "Couldn't load this day",
        body: 'Check your connection and try again.',
        onRetry: onRetry,
      );
    }
    if (loaded == null) {
      return const Padding(
        padding: EdgeInsets.only(top: AppSpacing.space6),
        child: AppSkeleton(height: 120),
      );
    }
    if (loaded.today.isEmpty && loaded.alsoDone.isEmpty) {
      return const _PastDayNote(
        title: 'Nothing here for this day',
        body: 'No activities were picked or done.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loaded.today.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.space6),
          _SectionTitle(
            title: 'Picked for this day',
            trailing: '${loaded.doneToday} of ${loaded.today.length} done',
          ),
          const SizedBox(height: 9),
          _ActivityGrid(activities: loaded.today, past: true),
        ],
        if (loaded.alsoDone.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.space6),
          _SectionTitle(
            title: loaded.today.isEmpty ? 'Done this day' : 'Also done',
          ),
          const SizedBox(height: AppSpacing.space2),
          _DoneActivities(done: loaded.alsoDone),
        ],
      ],
    );
  }
}

class _PastDayNote extends ConsumerWidget {
  final String title;
  final String body;
  final Future<void> Function()? onRetry;

  const _PastDayNote({required this.title, required this.body, this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.space6),
      padding: const EdgeInsets.all(AppSpacing.space5),
      decoration: _whiteCard(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AppTypography.typeCardTitle.copyWith(
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            body,
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: AppSpacing.space4),
            AppButton.secondary(label: 'Try again', onPressed: onRetry),
          ],
        ],
      ),
    );
  }
}

class _TodaysPick extends ConsumerWidget {
  final DashboardActivity activity;

  const _TodaysPick({required this.activity});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final domain = ResultsSections.nameOf(activity.domainCode);
    final color = scheme.textSecondary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Today's pick",
                style: AppTypography.typeLabel.copyWith(
                  color: scheme.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.space1),
              Text(
                activity.title,
                style: AppTypography.typeFeature.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.space1),
              Text(
                domain,
                style: AppTypography.typeLabel.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.space4),
              if (activity.done)
                Row(
                  children: [
                    Icon(
                      AppIcons.checkCircleFill,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: AppSpacing.space2),
                    Text(
                      'Done today',
                      style: AppTypography.typeLabel.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                )
              else
                _StartPill(
                  minutes: activity.durationMinutes,
                  onTap: () => context.push(
                    AppRoutes.activity(
                      activity.activityId,
                      todaysPick: true,
                      recommendationId: activity.recommendationId,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Today's pick Start: a 40pt raised pill sized to its label.
class _StartPill extends ConsumerWidget {
  final int minutes;
  final VoidCallback onTap;

  const _StartPill({required this.minutes, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final on = scheme.onPrimary;
    return Semantics(
      button: true,
      label: 'Start, $minutes minutes',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RaisedSurface(
            shadows: AppShadows.raisedMd(scheme),
            child: Material(
              color: Colors.transparent,
              borderRadius: AppRadius.pillRadius,
              child: InkWell(
                borderRadius: AppRadius.pillRadius,
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 16, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.playFill, size: 20, color: on),
                        const SizedBox(width: AppSpacing.space2),
                        Flexible(
                          child: Text(
                            'Start',
                            style: AppTypography.typeLabel.copyWith(
                              color: on,
                              fontWeight: FontWeight.w600,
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
          const SizedBox(width: AppSpacing.space3),
          Text(
            '$minutes min',
            style: AppTypography.typeLabel.copyWith(
              color: scheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Opaque white card with a soft ink shadow (elev-1), for content on the
/// plain background below the panel.
BoxDecoration _whiteCard(AppColorScheme scheme) => BoxDecoration(
  color: scheme.surface,
  borderRadius: BorderRadius.circular(AppRadius.xl),
  border: Border.all(color: scheme.hairline),
  boxShadow: scheme.isDark ? null : AppShadows.elev1,
);

class _ActivityGrid extends StatelessWidget {
  final List<DashboardActivity> activities;
  final bool past;

  const _ActivityGrid({required this.activities, this.past = false});

  @override
  Widget build(BuildContext context) {
    // At large text two columns are too narrow and titles break mid-word,
    // so the cards stack one per row.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < activities.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.space3),
            // Bounded height for the Spacer inside the card.
            IntrinsicHeight(
              child: _ActivityCard(activity: activities[i], past: past),
            ),
          ],
        ],
      );
    }
    // Two per row; both cards in a row take the taller one's height.
    return Column(
      children: [
        for (var i = 0; i < activities.length; i += 2) ...[
          if (i > 0) const SizedBox(height: AppSpacing.space3),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _ActivityCard(activity: activities[i], past: past),
                ),
                const SizedBox(width: AppSpacing.space3),
                Expanded(
                  child: i + 1 < activities.length
                      ? _ActivityCard(activity: activities[i + 1], past: past)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ActivityCard extends ConsumerWidget {
  final DashboardActivity activity;

  /// From a past day: doing it now counts for today, so it isn't linked to
  /// that day's pick.
  final bool past;

  const _ActivityCard({required this.activity, this.past = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final done = activity.done;
    final color = done ? scheme.onPrimary : scheme.textSecondary;
    final text = done ? scheme.onPrimary : scheme.textPrimary;
    final sub = done ? scheme.onPrimary : scheme.textSecondary;
    final domain = ResultsSections.nameOf(activity.domainCode);
    final card = Semantics(
      button: true,
      label:
          '$domain: ${activity.title}, '
          '${done ? 'done' : '${activity.durationMinutes} minutes'}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          onTap: () => context.push(
            AppRoutes.activity(
              activity.activityId,
              recommendationId: past ? null : activity.recommendationId,
            ),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        domain,
                        style: AppTypography.typeCaption.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(domainIcon(activity.domainCode), size: 20, color: sub),
                  ],
                ),
                const SizedBox(height: AppSpacing.space2),
                Text(
                  activity.title,
                  style: AppTypography.typeCardTitle.copyWith(color: text),
                ),
                // Keeps the duration row on the bottom edge when the
                // card is stretched to match its neighbour.
                const Spacer(),
                const SizedBox(height: AppSpacing.space3),
                Divider(
                  height: 1,
                  color: done ? sub.withValues(alpha: 0.3) : scheme.hairline,
                ),
                const SizedBox(height: AppSpacing.space2),
                Row(
                  children: [
                    Icon(
                      done ? AppIcons.checkCircleFill : AppIcons.clock,
                      size: 16,
                      color: sub,
                    ),
                    const SizedBox(width: AppSpacing.space1),
                    Text(
                      done ? 'Done' : '${activity.durationMinutes} min',
                      style: AppTypography.typeCaption.copyWith(color: sub),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (done) {
      // Green card: the glass tab bar turns its selected tab white over it.
      return NavTintSurface(
        child: RaisedSurface(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          shadows: AppShadows.raisedLg(scheme),
          borderColor: Colors.white.withValues(alpha: 0.08),
          child: card,
        ),
      );
    }
    return DecoratedBox(decoration: _whiteCard(scheme), child: card);
  }
}

/// Finished activities, with the day when that isn't obvious.
class _DoneActivities extends StatelessWidget {
  final List<DashboardCompletion> done;

  /// Set to show the day each was done.
  final DateTime? today;

  const _DoneActivities({required this.done, this.today});

  @override
  Widget build(BuildContext context) {
    return DoneList(rows: [for (final d in done) _row(d)]);
  }

  DoneListRow _row(DashboardCompletion d) {
    final area = ResultsSections.nameOf(d.domainCode);
    final day = DateUtils.dateOnly(d.completedAt.toLocal());
    String? when(String format) => today == null
        ? null
        : today!.difference(day).inDays == 1
        ? 'Yesterday'
        : DateFormat(format).format(day);
    final spoken = when('EEEE, d MMMM');
    return DoneListRow(
      icon: domainIcon(d.domainCode),
      title: d.title,
      area: area,
      when: when('EEE d MMM'),
      semanticLabel:
          '${d.title}, $area, done${spoken == null ? '' : ' $spoken'}',
    );
  }
}

class _NoPlan extends ConsumerWidget {
  final Future<void> Function() onRetry;
  final bool busy;

  const _NoPlan({required this.onRetry, required this.busy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.space5),
      decoration: _whiteCard(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "Today's activities aren't ready yet",
            style: AppTypography.typeCardTitle.copyWith(
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            'Pull down or tap Try again in a moment.',
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          const SizedBox(height: AppSpacing.space4),
          AppButton.secondary(
            label: 'Try again',
            isLoading: busy,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

class _HomeLoading extends StatelessWidget {
  const _HomeLoading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading today',
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.space5),
        children: const [
          AppSkeleton(width: 140, height: 14),
          SizedBox(height: AppSpacing.space2),
          AppSkeleton(width: 220, height: 28),
          SizedBox(height: AppSpacing.space5),
          AppSkeleton(height: 120),
          SizedBox(height: AppSpacing.space4),
          AppSkeleton(height: 64),
          SizedBox(height: AppSpacing.space5),
          AppSkeleton(height: 160),
          SizedBox(height: AppSpacing.space5),
          AppSkeleton(height: 120),
        ],
      ),
    );
  }
}

class _HomeError extends ConsumerWidget {
  final Future<void> Function() onRetry;

  const _HomeError({required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.space5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              "Couldn't load today",
              textAlign: TextAlign.center,
              style: AppTypography.typeTitle.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            'Check your connection and try again.',
            textAlign: TextAlign.center,
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          const SizedBox(height: AppSpacing.space5),
          AppButton.primary(label: 'Try again', onPressed: onRetry),
        ],
      ),
    );
  }
}
