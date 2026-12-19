part of 'progress_page.dart';

// FT-051: Progress, Practice (spec 10.7.4). This week's counts and time,
// then by focus area. Counts only: nothing here says a skill improved.

const _dayLetters = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

class _PracticeWeekSection extends ConsumerWidget {
  final String childId;

  const _PracticeWeekSection({required this.childId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final week = ref.watch(practiceWeekProvider(childId));
    final w = week.valueOrNull;
    if (w == null) {
      if (!week.hasError) {
        return const Padding(
          padding: EdgeInsets.only(bottom: 26),
          child: _WeekSkeleton(),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(practiceWeekProvider(childId)),
            child: Text(
              "Couldn't load this week. Try again",
              style: TextStyle(color: scheme.primary),
            ),
          ),
        ),
      );
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayIndex = today.difference(w.monday).inDays;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('This week'),
        _WeekCard(week: w, todayIndex: todayIndex),
        if (w.focusAreas.isNotEmpty) ...[
          const SizedBox(height: 26),
          const _SectionTitle('By focus area'),
          _FocusAreaCounts(areas: w.focusAreas),
        ],
        const SizedBox(height: 26),
      ],
    );
  }
}

class _WeekCard extends ConsumerWidget {
  final PracticeWeek week;
  final int todayIndex;

  const _WeekCard({required this.week, required this.todayIndex});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final count = week.completed == 1
        ? '1 activity'
        : '${week.completed} activities';
    final together = '${week.minutes} min together';
    final most = week.days.fold<int>(0, (a, b) => b > a ? b : a);
    return Semantics(
      container: true,
      label:
          '$count this week, $together. '
          '${[for (var i = 0; i < 7; i++)
            if (week.days[i] > 0) '${_dayNames[i]} ${week.days[i]}'].join(', ')}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
        decoration: _whiteCard(scheme),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  count,
                  style: AppTypography.typeCardTitle.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: scheme.textPrimary,
                  ),
                ),
                Text(
                  together,
                  style: AppTypography.typeCaption.copyWith(
                    fontSize: 14,
                    color: scheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) => Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: _DayBar(
                        letter: _dayLetters[i],
                        count: week.days[i],
                        share: most == 0 ? 0 : week.days[i] / most * t,
                        isToday: i == todayIndex,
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

const _dayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

class _DayBar extends ConsumerWidget {
  final String letter;
  final int count;

  /// 0 to 1 of the tallest bar's height.
  final double share;
  final bool isToday;

  const _DayBar({
    required this.letter,
    required this.count,
    required this.share,
    required this.isToday,
  });

  static const _tallest = 64.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final label = AppTypography.typeCaptionStrong.copyWith(
      color: scheme.primaryStrong,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 20,
          child: count > 0 ? Text('$count', style: label) : null,
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: _tallest,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 22,
              height: count > 0 ? (_tallest * share).clamp(10, _tallest) : 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: count > 0
                    ? null
                    : scheme.primary.withValues(
                        alpha: scheme.isDark ? 0.18 : 0.1,
                      ),
                gradient: count > 0
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: scheme.isDark
                            ? [scheme.primary, scheme.primaryStrong]
                            : [scheme.raisedTop, scheme.raisedBottom],
                      )
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          letter,
          maxLines: 1,
          overflow: TextOverflow.visible,
          softWrap: false,
          style: AppTypography.typeCaption.copyWith(
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
            color: isToday ? scheme.textPrimary : scheme.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _FocusAreaCounts extends ConsumerWidget {
  final List<(String, int)> areas;

  const _FocusAreaCounts({required this.areas});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final divider = scheme.divider;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _whiteCard(scheme),
      child: Column(
        children: [
          for (var i = 0; i < areas.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: divider),
            _FocusAreaRow(code: areas[i].$1, count: areas[i].$2),
          ],
        ],
      ),
    );
  }
}

class _FocusAreaRow extends ConsumerWidget {
  final String code;
  final int count;

  const _FocusAreaRow({required this.code, required this.count});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = ResultsSections.nameOf(code);
    final value = count == 0 ? 'Not yet' : '$count this week';
    final dot = Icon(domainIcon(code), size: 20, color: scheme.textSecondary);
    final nameText = Text(
      name,
      style: AppTypography.typeLabel.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: scheme.textPrimary,
      ),
    );
    final valueText = Text(
      value,
      style: AppTypography.typeLabel.copyWith(
        fontWeight: count == 0 ? FontWeight.w400 : FontWeight.w600,
        color: count == 0 ? scheme.textSecondary : scheme.textPrimary,
      ),
    );
    // Large text: the count goes under the name.
    final stacked = MediaQuery.textScalerOf(context).scale(15) > 22;
    return Semantics(
      label: '$name, $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: stacked
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      top:
                          (MediaQuery.textScalerOf(context).scale(15) * 1.3 -
                              20) /
                          2,
                    ),
                    child: dot,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nameText,
                        const SizedBox(height: 2),
                        valueText,
                      ],
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  dot,
                  const SizedBox(width: 12),
                  Expanded(child: nameText),
                  const SizedBox(width: 12),
                  valueText,
                ],
              ),
      ),
    );
  }
}
