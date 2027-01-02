part of 'progress_page.dart';

/// One day from the practice calendar (FT-060): how many activities were
/// done, the time together, then what was completed and what wasn't. Only
/// reads: a day without a plan stays that way.
class PracticeDayPage extends ConsumerStatefulWidget {
  final DateTime day;

  const PracticeDayPage({super.key, required this.day});

  @override
  ConsumerState<PracticeDayPage> createState() => _PracticeDayPageState();
}

class _PracticeDayPageState extends ConsumerState<PracticeDayPage> {
  bool _childFailed = false;

  late final _day = DateUtils.dateOnly(widget.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(childNotifierProvider) == null) _loadChild();
    });
  }

  Future<void> _loadChild() async {
    setState(() => _childFailed = false);
    try {
      await NavigationService.loadActiveChildIfAny(ref);
    } catch (e) {
      debugPrint('Loading the child failed: $e');
      if (mounted) setState(() => _childFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final child = ref.watch(childNotifierProvider);
    final now = DateTime.now();
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 8,
        20,
        MediaQuery.paddingOf(context).bottom + AppSpacing.space6,
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: AppBackButton(
            onPressed: () => context.canPop()
                ? context.pop()
                : context.go(AppRoutes.progress),
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            DateFormat(
              _day.year == now.year ? 'EEEE, d MMMM' : 'EEEE, d MMMM y',
            ).format(_day),
            style: AppTypography.typeTitle.copyWith(color: scheme.textPrimary),
          ),
        ),
        const SizedBox(height: 18),
        if (child != null)
          ..._content(child, DateUtils.isSameDay(_day, now))
        else if (_childFailed)
          _LoadFailed(
            title: "Couldn't load this day",
            busy: false,
            onRetry: _loadChild,
          )
        else
          const AppSkeleton(height: 96),
      ],
    );
    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: StatusBarBacking(
          child: child == null
              ? list
              : RefreshIndicator(
                  color: scheme.primary,
                  onRefresh: () => _refresh(child.id),
                  child: list,
                ),
        ),
      ),
    );
  }

  ({String childId, DateTime from, DateTime to}) _range(String childId) =>
      (childId: childId, from: _day, to: _addDays(_day, 1));

  Future<void> _refresh(String childId) async {
    ref.invalidate(dashboardDayProvider((childId: childId, day: _day)));
    await ref
        .refresh(practiceRangeProvider(_range(childId)).future)
        .then((_) {}, onError: (Object _) {});
  }

  List<Widget> _content(ChildModel child, bool isToday) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final finished = ref.watch(practiceRangeProvider(_range(child.id)));
    final planKey = (childId: child.id, day: _day);
    final plan = ref.watch(dashboardDayProvider(planKey));
    final done = finished.valueOrNull;
    final left = plan.valueOrNull?.today.where((a) => !a.done).toList();

    if (done == null) {
      return [
        if (finished.hasError && !finished.isLoading)
          _LoadFailed(
            title: "Couldn't load this day",
            busy: false,
            onRetry: () => _refresh(child.id),
          )
        else ...const [
          AppSkeleton(height: 96),
          SizedBox(height: 26),
          AppSkeleton(height: 200),
        ],
      ];
    }
    final note = AppTypography.typeBody.copyWith(color: scheme.textSecondary);
    return [
      _DayTotals(count: done.length, minutes: _minutesTogether(done)),
      const SizedBox(height: 26),
      const _SectionTitle('Completed'),
      if (done.isEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Text(
            isToday ? 'Nothing completed yet.' : 'Nothing completed this day.',
            style: note,
          ),
        )
      else
        _HistoryList(
          entries: done,
          timeOnly: true,
          onOpen: (e) => _openEntry(context, e, child.name),
        ),
      const SizedBox(height: 26),
      if (left == null && plan.hasError && !plan.isLoading)
        Center(
          child: TextButton(
            onPressed: () => ref.invalidate(dashboardDayProvider(planKey)),
            child: Text(
              "Couldn't load what wasn't done. Try again",
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.primary),
            ),
          ),
        )
      else if (left == null)
        const AppSkeleton(height: 120)
      else if (left.isNotEmpty) ...[
        _SectionTitle(isToday ? 'Not done yet' : 'Not done'),
        _PickList(picks: left, isToday: isToday),
      ],
    ];
  }
}

/// The day's two numbers side by side; stacked at large text.
class _DayTotals extends ConsumerWidget {
  final int count;
  final int minutes;

  const _DayTotals({required this.count, required this.minutes});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    Widget total(String value, String label) => MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: AppTypography.typeFeature.copyWith(
                color: scheme.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AppTypography.typeCaption.copyWith(
                fontSize: 14,
                color: scheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
    final done = total(
      '$count',
      count == 1 ? 'activity done' : 'activities done',
    );
    final time = total('$minutes min', 'together');
    return Container(
      decoration: _whiteCard(scheme),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                done,
                Divider(height: 1, color: scheme.border),
                time,
              ],
            )
          : IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(child: done),
                  VerticalDivider(width: 1, color: scheme.border),
                  Expanded(child: time),
                ],
              ),
            ),
    );
  }
}

class _PickList extends ConsumerWidget {
  final List<DashboardActivity> picks;
  final bool isToday;

  const _PickList({required this.picks, required this.isToday});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _whiteCard(scheme),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final (i, p) in picks.indexed) ...[
              if (i > 0) Divider(height: 1, color: scheme.border),
              _row(context, scheme, p),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    AppColorScheme scheme,
    DashboardActivity pick,
  ) {
    final area = ResultsSections.nameOf(pick.domainCode);
    return Semantics(
      button: true,
      label: '${pick.title}, $area, ${pick.durationMinutes} minutes',
      excludeSemantics: true,
      child: InkWell(
        // An old pick done now counts for today, so it isn't linked.
        onTap: () => context.push(
          isToday
              ? AppRoutes.activity(
                  pick.activityId,
                  todaysPick: pick.isTodaysPick,
                  recommendationId: pick.recommendationId,
                )
              : AppRoutes.activity(pick.activityId),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14).copyWith(left: 16),
          child: Row(
            children: [
              Icon(
                domainIcon(pick.domainCode),
                size: 22,
                color: scheme.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pick.title,
                      style: AppTypography.typeLabel.copyWith(
                        color: scheme.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$area, ${pick.durationMinutes} min',
                      style: AppTypography.typeCaption.copyWith(
                        color: scheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(AppIcons.caretRight, size: 16, color: scheme.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
