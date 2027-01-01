part of 'progress_page.dart';

// FT-060: This week opens up into a month. Closed, it's the week's bar
// graph; open, the whole month with each day's count under it. Tapping a
// day opens PracticeDayPage.

const _dayLetters = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

/// [n] days after [d]; safe when the clocks change.
DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

DateTime _mondayOf(DateTime d) => _addDays(d, 1 - d.weekday);

class _PracticeCalendar extends ConsumerStatefulWidget {
  final ChildModel child;

  const _PracticeCalendar({super.key, required this.child});

  @override
  ConsumerState<_PracticeCalendar> createState() => _PracticeCalendarState();
}

class _PracticeCalendarState extends ConsumerState<_PracticeCalendar>
    with SingleTickerProviderStateMixin {
  bool _open = false;

  /// 0 is the week, 1 the month. The week's own row stays while the bars
  /// shrink and the other weeks unfold around it.
  late final _unfold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  late final _eased = CurvedAnimation(
    parent: _unfold,
    curve: Curves.easeInOutCubic,
  );

  @override
  void dispose() {
    _eased.dispose();
    _unfold.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (AppMotion.isReduced(context)) {
      _unfold.value = _open ? 1 : 0;
    } else if (_open) {
      _unfold.forward();
    } else {
      _unfold.reverse();
    }
  }

  /// A day in the week or month on show; null is today.
  DateTime? _anchor;

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final today = DateUtils.dateOnly(DateTime.now());
    final created = DateUtils.dateOnly(widget.child.createdAt.toLocal());
    final first = created.isAfter(today) ? today : created;
    final anchor = _anchor ?? today;
    final month = DateTime(anchor.year, anchor.month);

    // Always the whole month on show, so opening it has nothing to load.
    final from = _mondayOf(month);
    final weeks =
        ((month.weekday -
                    1 +
                    DateUtils.getDaysInMonth(month.year, month.month)) /
                7)
            .ceil();
    final key = (
      childId: widget.child.id,
      from: from,
      to: _addDays(from, weeks * 7),
    );
    final monday = _mondayOf(anchor);
    final range = ref.watch(practiceRangeProvider(key));
    final entries = range.valueOrNull;

    final counts = <DateTime, int>{};
    for (final e in entries ?? const <HistoryEntry>[]) {
      final d = DateUtils.dateOnly(e.completedAt.toLocal());
      counts[d] = (counts[d] ?? 0) + 1;
    }
    final sunday = _addDays(monday, 6);
    bool onShow(DateTime d) => _open
        ? DateUtils.isSameMonth(d, month)
        : !d.isBefore(monday) && !d.isAfter(sunday);
    final shown = [
      for (final e in entries ?? const <HistoryEntry>[])
        if (onShow(DateUtils.dateOnly(e.completedAt.toLocal()))) e,
    ];

    final current = _open
        ? DateUtils.isSameMonth(month, today)
        : monday == _mondayOf(today);
    final canBack = (_open ? month : monday).isAfter(first);

    void show(DateTime day) => setState(() {
      _anchor = !day.isBefore(today)
          ? null
          : day.isBefore(first)
          ? first
          : day;
    });
    void move(int by) {
      if (!_open) return show(_addDays(anchor, 7 * by));
      final to = DateTime(month.year, month.month + by);
      show(DateUtils.isSameMonth(to, today) ? today : to);
    }

    final back = canBack ? () => move(-1) : null;
    final next = current ? null : () => move(1);
    final unit = _open ? 'month' : 'week';
    void Function()? tap(DateTime d) => d.isAfter(today) || d.isBefore(first)
        ? null
        : () => context.push(AppRoutes.practiceDay(d));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle('${current ? 'This' : 'Past'} $unit', fade: true),
        GestureDetector(
          // Swipe across, as well as the arrows.
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v > 250) back?.call();
            if (v < -250) next?.call();
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
            decoration: _whiteCard(scheme),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _MonthToggle(
                          month: month,
                          open: _open,
                          onTap: _toggle,
                        ),
                      ),
                      _Arrow(
                        icon: AppIcons.caretLeft,
                        tip: 'Previous $unit',
                        onTap: back,
                      ),
                      _Arrow(
                        icon: AppIcons.caretRight,
                        tip: 'Next $unit',
                        onTap: next,
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                    child: entries == null && range.hasError && !range.isLoading
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () =>
                                  ref.invalidate(practiceRangeProvider(key)),
                              child: Text(
                                "Couldn't load this $unit. Try again",
                                style: TextStyle(color: scheme.primary),
                              ),
                            ),
                          )
                        : _Totals(entries: entries == null ? null : shown),
                  ),
                  _UnfoldingDays(
                    unfold: _eased,
                    from: from,
                    weeks: weeks,
                    monday: monday,
                    month: month,
                    today: today,
                    counts: counts,
                    tap: tap,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "January 2027" with a caret: opens the month, closes back to the week.
class _MonthToggle extends ConsumerWidget {
  final DateTime month;
  final bool open;
  final VoidCallback onTap;

  const _MonthToggle({
    required this.month,
    required this.open,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = DateFormat('MMMM y').format(month);
    return Semantics(
      button: true,
      expanded: open,
      onTap: onTap,
      label: '$name, ${open ? 'show one week' : 'show the whole month'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    style: AppTypography.typeCardTitle.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: AppMotion.isReduced(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 350),
                  curve: Curves.easeInOutCubic,
                  child: Icon(
                    AppIcons.caretDown,
                    size: 16,
                    color: scheme.primary,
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

class _Arrow extends ConsumerWidget {
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;

  const _Arrow({required this.icon, required this.tip, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return IconButton(
      onPressed: onTap,
      tooltip: tip,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(
        icon,
        size: 18,
        color: onTap == null ? scheme.disabledText : scheme.primary,
      ),
    );
  }
}

/// "3 activities" and "25 min together" for the week or month on show.
class _Totals extends ConsumerWidget {
  /// Null while loading.
  final List<HistoryEntry>? entries;

  const _Totals({required this.entries});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final e = entries;
    return Semantics(
      liveRegion: true,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          _FadingText(
            e == null
                ? ' '
                : e.length == 1
                ? '1 activity'
                : '${e.length} activities',
            style: AppTypography.typeCardTitle.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: scheme.textPrimary,
            ),
          ),
          if (e != null)
            _FadingText(
              '${_minutesTogether(e)} min together',
              style: AppTypography.typeCaption.copyWith(
                fontSize: 14,
                color: scheme.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded up, so a short activity still shows a minute.
int _minutesTogether(List<HistoryEntry> entries) =>
    (entries.fold<int>(0, (sum, e) => sum + e.duration.inSeconds) / 60).ceil();

String _dayLabel(DateTime day, int count, bool isToday) =>
    '${DateFormat('EEEE d MMMM').format(day)}'
    '${isToday ? ', today' : ''}'
    '${count > 0 ? ', $count done' : ''}';

class _WeekdayLetter extends ConsumerWidget {
  final String letter;
  final bool strong;

  const _WeekdayLetter({required this.letter, this.strong = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Text(
      letter,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      textAlign: TextAlign.center,
      style: AppTypography.typeCaption.copyWith(
        fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
        color: strong ? scheme.textPrimary : scheme.textSecondary,
      ),
    );
  }
}

/// The date in a circle, filled for today.
class _DateCircle extends ConsumerWidget {
  final DateTime day;
  final bool isToday;

  /// 1 greys out a day from the month before or after.
  final double muted;
  final bool enabled;

  const _DateCircle({
    required this.day,
    required this.isToday,
    required this.enabled,
    this.muted = 0,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      width: 36,
      height: 36,
      padding: const EdgeInsets.all(4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isToday ? scheme.primary : null,
      ),
      // Large text grows up to the circle.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${day.day}',
          style: AppTypography.typeLabel.copyWith(
            fontSize: 16,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w600,
            color: isToday
                ? scheme.onPrimary
                : !enabled
                ? scheme.disabledText
                : Color.lerp(scheme.textPrimary, scheme.textSecondary, muted),
          ),
        ),
      ),
    );
  }
}

/// Text that cross-fades when it changes.
class _FadingText extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _FadingText(this.text, {required this.style});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppMotion.standardOrNone(context),
    layoutBuilder: (current, previous) => Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [...previous, if (current != null) current],
    ),
    child: Text(text, key: ValueKey(text), style: style),
  );
}

/// The days under the totals. [unfold] at 0 shows one week, its bars over
/// the weekdays and dates; at 1 the whole month with counts under the days.
/// One layout for both, so everything moves instead of swapping.
class _UnfoldingDays extends StatelessWidget {
  final Animation<double> unfold;

  /// The Monday the month's first row starts on, and its number of rows.
  final DateTime from;
  final int weeks;

  /// The week shown when closed.
  final DateTime monday;
  final DateTime month;
  final DateTime today;
  final Map<DateTime, int> counts;
  final VoidCallback? Function(DateTime day) tap;

  const _UnfoldingDays({
    required this.unfold,
    required this.from,
    required this.weeks,
    required this.monday,
    required this.month,
    required this.today,
    required this.counts,
    required this.tap,
  });

  @override
  Widget build(BuildContext context) {
    final bars = _WeekBars(monday: monday, counts: counts, tap: tap);
    final todayShown =
        monday == _mondayOf(today) || DateUtils.isSameMonth(month, today);
    final letters = ExcludeSemantics(
      child: Row(
        children: [
          for (final (i, l) in _dayLetters.indexed)
            Expanded(
              child: _WeekdayLetter(
                letter: l,
                strong: todayShown && i == today.weekday - 1,
              ),
            ),
        ],
      ),
    );
    // Months have four to six rows; the last ones slide in and out too.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: weeks.toDouble()),
      duration: AppMotion.sheetOrNone(context),
      curve: AppMotion.sheetCurve,
      builder: (context, rows, _) => AnimatedBuilder(
        animation: unfold,
        builder: (context, _) {
          final t = unfold.value;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Reveal(
                share: 1 - t,
                alignment: Alignment.bottomCenter,
                child: bars,
              ),
              letters,
              SizedBox(
                height: 2 + 12 * t,
                child: Center(
                  child: Opacity(opacity: t, child: const _HairLine()),
                ),
              ),
              for (var r = 0; r < rows.ceil(); r++)
                _week(context, _addDays(from, r * 7), t, rows - r),
            ],
          );
        },
      ),
    );
  }

  Widget _week(BuildContext context, DateTime start, double t, double left) {
    final closed = start == monday;
    // Nothing hidden is left for taps or screen readers.
    if (!closed && t == 0) return const SizedBox.shrink();
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < 7; c++)
          Expanded(
            child: Builder(
              builder: (context) {
                final day = _addDays(start, c);
                return _CalendarDay(
                  day: day,
                  count: counts[day] ?? 0,
                  isToday: day == today,
                  outside: day.month != month.month,
                  unfold: closed ? t : 1,
                  onTap: tap(day),
                );
              },
            ),
          ),
      ],
    );
    return closed ? row : _Reveal(share: t * left.clamp(0.0, 1.0), child: row);
  }
}

class _HairLine extends ConsumerWidget {
  const _HairLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Divider(height: 1, color: ref.watch(activeColorSchemeProvider).border);
}

/// [share] of the child's height, fading with it. Gone at 0.
class _Reveal extends StatelessWidget {
  final double share;
  final Alignment alignment;
  final Widget child;

  const _Reveal({
    required this.share,
    required this.child,
    this.alignment = Alignment.topCenter,
  });

  @override
  Widget build(BuildContext context) => share <= 0
      ? const SizedBox.shrink()
      : ClipRect(
          child: Align(
            alignment: alignment,
            heightFactor: share,
            // Mostly faded by the time it gets thin.
            child: Opacity(
              opacity: ((share - 0.25) / 0.75).clamp(0.0, 1.0),
              child: child,
            ),
          ),
        );
}

/// One date. In the open month its count is under it.
class _CalendarDay extends ConsumerWidget {
  final DateTime day;
  final int count;
  final bool isToday;

  /// Belongs to the month before or after.
  final bool outside;
  final double unfold;
  final VoidCallback? onTap;

  const _CalendarDay({
    required this.day,
    required this.count,
    required this.isToday,
    required this.outside,
    required this.unfold,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final line = MediaQuery.textScalerOf(context).scale(13) * 18 / 13;
    return Semantics(
      button: true,
      enabled: onTap != null,
      onTap: onTap,
      label: _dayLabel(day, count, isToday),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            _DateCircle(
              day: day,
              isToday: isToday,
              muted: outside ? unfold : 0,
              enabled: onTap != null,
            ),
            // At least 12, which makes the closed day 48 tall to tap.
            SizedBox(
              height: 12 + (line - 6) * unfold,
              child: count == 0 || unfold == 0
                  ? null
                  : Opacity(
                      opacity: unfold,
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        maxHeight: double.infinity,
                        child: Text(
                          '$count',
                          maxLines: 1,
                          style: AppTypography.typeCaptionStrong.copyWith(
                            fontWeight: FontWeight.w700,
                            color: outside
                                ? scheme.textSecondary
                                : scheme.primaryStrong,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The closed week's bar graph. Screen readers get the counts from the
/// dates below it.
class _WeekBars extends StatelessWidget {
  final DateTime monday;
  final Map<DateTime, int> counts;
  final VoidCallback? Function(DateTime day) tap;

  const _WeekBars({
    required this.monday,
    required this.counts,
    required this.tap,
  });

  static const _tallest = 64.0;

  @override
  Widget build(BuildContext context) {
    final days = [for (var i = 0; i < 7; i++) _addDays(monday, i)];
    final most = days.fold<int>(0, (m, d) => math.max(m, counts[d] ?? 0));
    final line = MediaQuery.textScalerOf(context).scale(13) * 18 / 13;
    final reduced = AppMotion.isReduced(context);
    return ExcludeSemantics(
      // An empty week needs no room for bars.
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: most == 0 ? 22 : line + 4 + _tallest + 10),
        duration: AppMotion.sheetOrNone(context),
        curve: AppMotion.sheetCurve,
        builder: (context, height, child) => SizedBox(
          height: height,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.bottomCenter,
              maxHeight: double.infinity,
              child: child,
            ),
          ),
        ),
        child: TweenAnimationBuilder<double>(
          // Grows again for another week, or once the counts are in.
          key: ValueKey((monday, most)),
          tween: Tween(begin: reduced ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in days)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: tap(d),
                    child: _DayBar(
                      count: counts[d] ?? 0,
                      share: most == 0 ? 0 : (counts[d] ?? 0) / most * t,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayBar extends ConsumerWidget {
  final int count;

  /// 0 to 1 of the tallest bar's height.
  final double share;

  const _DayBar({required this.count, required this.share});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    const tallest = _WeekBars._tallest;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The count sits on its bar.
          if (count > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '$count',
                maxLines: 1,
                style: AppTypography.typeCaptionStrong.copyWith(
                  color: scheme.primaryStrong,
                ),
              ),
            ),
          Container(
            width: 22,
            height: count > 0 ? (tallest * share).clamp(10, tallest) : 8,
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
        ],
      ),
    );
  }
}
