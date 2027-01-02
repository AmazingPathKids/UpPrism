part of 'progress_page.dart';

// FT-051: Progress, Practice (spec 10.7.4). Counts and time, then by focus
// area. Counts only: nothing here says a skill improved.

class _PracticeWeekSection extends ConsumerWidget {
  final ChildModel child;

  const _PracticeWeekSection({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final week = ref.watch(practiceWeekProvider(child.id));
    final areas = week.valueOrNull?.focusAreas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PracticeCalendar(key: ValueKey(child.id), child: child),
        const SizedBox(height: 26),
        if (areas == null && week.hasError) ...[
          Center(
            child: TextButton(
              onPressed: () => ref.invalidate(practiceWeekProvider(child.id)),
              child: Text(
                "Couldn't load your focus areas. Try again",
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.primary),
              ),
            ),
          ),
          const SizedBox(height: 26),
        ] else if (areas == null) ...[
          const _TitleBone(width: 140),
          _listCardBone(3, dot: true),
          const SizedBox(height: 26),
        ] else if (areas.isNotEmpty) ...[
          const _SectionTitle('Focus areas this week'),
          _FocusAreaCounts(areas: areas),
          const SizedBox(height: 26),
        ],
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
