import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/feedback/offline_banner.dart';
import '../../../../core/widgets/navigation/app_bottom_nav.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/cards/raised_surface.dart';
import '../../../../core/widgets/layout/status_bar_backing.dart';
import '../../../assessment/domain/questionnaire_flow.dart';
import '../../../assessment/domain/results_sections.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../dashboard/data/dashboard_repository.dart';
import '../../../dashboard/presentation/pages/dashboard_page.dart'
    show domainIcon;
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../data/activity_repository.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/widgets/feedback/app_skeleton.dart';

/// What the library is narrowed to. Defaults: every area, any length, the
/// child's age.
@immutable
class ActivityFilters {
  final String query;

  /// Domain code, or null for All.
  final String? domain;

  /// Longest activity to show, or null for any length.
  final int? maxMinutes;

  /// Off by default: only activities whose age window holds the child.
  final bool allAges;

  /// easy, moderate or challenging; null for any.
  final String? difficulty;

  const ActivityFilters({
    this.query = '',
    this.domain,
    this.maxMinutes,
    this.allAges = false,
    this.difficulty,
  });

  /// Area, time, difficulty or age differ from the defaults (the filter
  /// button's dot).
  bool get sheetActive =>
      domain != null || maxMinutes != null || allAges || difficulty != null;

  bool get isDefault => query.trim().isEmpty && !sheetActive;

  ActivityFilters copyWith({
    String? query,
    String? Function()? domain,
    int? Function()? maxMinutes,
    bool? allAges,
    String? Function()? difficulty,
  }) => ActivityFilters(
    query: query ?? this.query,
    domain: domain != null ? domain() : this.domain,
    maxMinutes: maxMinutes != null ? maxMinutes() : this.maxMinutes,
    allAges: allAges ?? this.allAges,
    difficulty: difficulty != null ? difficulty() : this.difficulty,
  );

  /// Applies every filter. [childMonths] null skips the age check.
  List<Activity> apply(List<Activity> all, int? childMonths) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    return [
      for (final a in all)
        if ((domain == null || a.domainCode == domain) &&
            (maxMinutes == null || a.durationMinutes <= maxMinutes!) &&
            (difficulty == null || a.difficulty == difficulty) &&
            (allAges ||
                childMonths == null ||
                (a.ageMinMonths <= childMonths &&
                    childMonths <= a.ageMaxMonths)) &&
            _matches(a, words))
          a,
    ];
  }

  static bool _matches(Activity a, List<String> words) {
    if (words.isEmpty) return true;
    final text = [
      a.title,
      a.targetSkill,
      ResultsSections.nameOf(a.domainCode),
      ...a.materials,
    ].join(' ').toLowerCase();
    return words.every(text.contains);
  }
}

/// Activities tab (FT-062): the published library, searchable and
/// filtered by area, time and age. Opening a card shows the activity; it
/// never starts a session.
class ActivitiesPage extends ConsumerStatefulWidget {
  const ActivitiesPage({super.key});

  @override
  ConsumerState<ActivitiesPage> createState() => _ActivitiesPageState();
}

class _ActivitiesPageState extends ConsumerState<ActivitiesPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  var _filters = const ActivityFilters();

  /// The panel's search row, measured to know when it reaches the top.
  final _rowKey = GlobalKey();

  /// How far the pinned bar has morphed, 0 to 1; -1 while it isn't pinned.
  final _pin = ValueNotifier<double>(-1);
  var _pinned = false;

  /// Scroll distance over which the filter button merges into the field.
  static const _morph = 56.0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    _pin.dispose();
    super.dispose();
  }

  /// Top of the panel's search row within the scrolled content, measured
  /// after layout. Null until the first frame.
  double? _rowTop;

  void _measureRow() {
    final box = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize || !_scroll.hasClients) {
      return;
    }
    _rowTop = box.localToGlobal(Offset.zero).dy + _scroll.offset;
    _onScroll();
  }

  /// The listener runs before layout, so this works from the offset alone.
  void _onScroll() {
    final rowTop = _rowTop;
    if (rowTop == null || !_scroll.hasClients) return;
    final past =
        _scroll.offset - (rowTop - MediaQuery.paddingOf(context).top - 8);
    var t = past < 0 ? -1.0 : (past / _morph).clamp(0.0, 1.0);
    if (t > 0 && MediaQuery.disableAnimationsOf(context)) t = 1;
    _pin.value = t;
    final pinned = t >= 0;
    if (pinned != _pinned) setState(() => _pinned = pinned);
  }

  /// From a section's count on All: picks that area and goes back to the top
  /// so the chip and the full list are in view.
  void _showDomain(String code) {
    _set(_filters.copyWith(domain: () => code));
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  void _set(ActivityFilters f) => setState(() => _filters = f);

  void _clearAll() {
    _search.clear();
    _set(const ActivityFilters());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final child = ref.watch(childNotifierProvider);
    final library = ref.watch(publishedActivitiesProvider);
    final months = child?.ageInMonths;
    final doneToday = <String>{
      if (child != null)
        for (final a
            in ref.watch(dashboardHomeProvider(child.id)).valueOrNull?.today ??
                const <DashboardActivity>[])
          if (a.done) a.activityId,
    };

    final List<Widget> content;
    if (library.hasValue) {
      final shown = _filters.apply(library.value!, months);
      content = shown.isEmpty
          ? [_NoResults(query: _filters.query.trim(), onClear: _clearAll)]
          : _sections(shown, doneToday);
    } else if (library.hasError) {
      content = [
        _LoadFailed(onRetry: () => ref.invalidate(publishedActivitiesProvider)),
      ];
    } else {
      content = const [_LibrarySkeleton()];
    }

    // The row moves when text size or the panel's lines change.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureRow();
    });
    void openFilters() =>
        _openSheet(child?.name, library.valueOrNull ?? const <Activity>[]);
    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: Stack(
          children: [
            StatusBarBacking(
              child: GestureDetector(
                onTap: () => FocusScope.of(context).unfocus(),
                behavior: HitTestBehavior.translucent,
                excludeFromSemantics: true,
                child: ListView(
                  controller: _scroll,
                  padding: EdgeInsets.only(
                    bottom: AppBottomNav.contentPadding(context),
                  ),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    _Panel(
                      context: _contextLine(months),
                      search: _search,
                      filters: _filters,
                      rowKey: _rowKey,
                      hideSearch: _pinned,
                      onQuery: (q) => _set(_filters.copyWith(query: q)),
                      onDomain: (d) => _set(_filters.copyWith(domain: () => d)),
                      onFilters: openFilters,
                    ),
                    ...content,
                  ],
                ),
              ),
            ),
            if (_pinned)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _PinnedSearch(
                  progress: _pin,
                  search: _search,
                  active: _filters.sheetActive,
                  onQuery: (q) => _set(_filters.copyWith(query: q)),
                  onFilters: openFilters,
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _contextLine(int? months) {
    if (_filters.allAges || months == null) return 'All ages';
    final y = months ~/ 12;
    return 'Picked for ages $y to ${y + 1}';
  }

  /// One section per area, in questionnaire order. On All each area shows
  /// its first two and the count opens the rest.
  List<Widget> _sections(List<Activity> shown, Set<String> doneToday) => [
    for (final d in QuestionnaireFlow.domains)
      if (shown.any((a) => a.domainCode == d.code))
        _Section(
          title: d.name,
          activities: [
            for (final a in shown)
              if (a.domainCode == d.code) a,
          ],
          doneToday: doneToday,
          limit: _filters.domain == null ? 2 : null,
          onSeeAll: _filters.domain == null ? () => _showDomain(d.code) : null,
        ),
  ];

  Future<void> _openSheet(String? childName, List<Activity> library) async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      // Above the floating tab bar.
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FilterSheet(
        filters: _filters,
        childName: childName,
        levels: [
          for (final l in const ['easy', 'moderate', 'challenging'])
            if (library.any((a) => a.difficulty == l)) l,
        ],
        onChanged: _set,
      ),
    );
  }
}

/// Soft top panel: context line, title, search with the filter button, and
/// the area chips.
class _Panel extends ConsumerWidget {
  final String context;
  final TextEditingController search;
  final ActivityFilters filters;
  final ValueChanged<String> onQuery;
  final ValueChanged<String?> onDomain;
  final VoidCallback onFilters;
  final Key rowKey;

  /// The pinned bar has taken over the search row.
  final bool hideSearch;

  const _Panel({
    required this.context,
    required this.search,
    required this.filters,
    required this.rowKey,
    required this.hideSearch,
    required this.onQuery,
    required this.onDomain,
    required this.onFilters,
  });

  @override
  Widget build(BuildContext ctx, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final top = MediaQuery.paddingOf(ctx).top;
    return Container(
      padding: EdgeInsets.fromLTRB(0, top + 8, 0, 0),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OfflineHeaderBanner(),
                Text(
                  context,
                  style: AppTypography.typeLabel.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Semantics(
                  container: true,
                  header: true,
                  child: Text(
                    'Activities',
                    style: AppTypography.typeDisplay.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space4),
                Opacity(
                  key: rowKey,
                  opacity: hideSearch ? 0 : 1,
                  child: IgnorePointer(
                    ignoring: hideSearch,
                    child: ExcludeSemantics(
                      excluding: hideSearch,
                      child: _SearchRow(
                        search: search,
                        active: filters.sheetActive,
                        onQuery: onQuery,
                        onFilters: onFilters,
                        merge: 0,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Clipped to the panel, with room above and below for the chip
          // shadow, and faded at the sides so a cut-off chip doesn't end
          // on a hard edge.
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => const LinearGradient(
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0, 0.04, 0.9, 1],
            ).createShader(rect),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Bottom room for the selected chip's shadow (6 down, 14 blur).
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
              child: Row(
                children: [
                  _Chip(
                    label: 'All',
                    selected: filters.domain == null,
                    onTap: () => onDomain(null),
                  ),
                  for (final d in QuestionnaireFlow.domains) ...[
                    const SizedBox(width: AppSpacing.space2),
                    _Chip(
                      label: d.name,
                      selected: filters.domain == d.code,
                      onTap: () => onDomain(d.code),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends ConsumerStatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  /// Room kept at the right for the merged filter button.
  final double trailingInset;

  const _SearchField({
    required this.controller,
    required this.onChanged,
    this.trailingInset = 0,
  });

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    widget.controller.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final focused = _focus.hasFocus;
    final text = AppTypography.typeBody.copyWith(fontSize: 15);
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: EdgeInsets.only(left: 16, right: 16 + widget.trailingInset),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(
          alpha: focused ? 1 : (scheme.isDark ? 0.9 : 0.9),
        ),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: focused ? scheme.primary : scheme.hairline),
        boxShadow: [
          if (focused)
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.12),
              spreadRadius: 4,
            )
          else if (!scheme.isDark)
            ...AppShadows.elev1,
        ],
      ),
      child: Row(
        children: [
          Icon(AppIcons.magnifyingGlass, size: 20, color: scheme.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              onChanged: widget.onChanged,
              textInputAction: TextInputAction.search,
              style: text.copyWith(color: scheme.textPrimary),
              cursorColor: scheme.primary,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Search activities',
                hintStyle: text.copyWith(color: scheme.disabledText),
              ),
            ),
          ),
          if (widget.controller.text.isNotEmpty)
            Semantics(
              button: true,
              label: 'Clear search',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  widget.controller.clear();
                  widget.onChanged('');
                },
                // 22 circle, 48 hit area.
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(21, 13, 5, 13),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.border,
                    ),
                    child: Icon(
                      AppIcons.x,
                      size: 14,
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Search field and filter button. [merge] 0 has them side by side; at 1
/// the field fills the row and the button sits inside its right end.
class _SearchRow extends StatelessWidget {
  final TextEditingController search;
  final bool active;
  final ValueChanged<String> onQuery;
  final VoidCallback onFilters;
  final double merge;

  const _SearchRow({
    required this.search,
    required this.active,
    required this.onQuery,
    required this.onFilters,
    required this.merge,
  });

  @override
  Widget build(BuildContext context) {
    double lerp(double a, double b) => a + (b - a) * merge;
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        Padding(
          padding: EdgeInsets.only(right: lerp(52 + AppSpacing.space2, 0)),
          child: Semantics(
            container: true,
            child: _SearchField(
              controller: search,
              onChanged: onQuery,
              trailingInset: lerp(0, 44),
            ),
          ),
        ),
        Positioned(
          right: lerp(0, 2),
          top: 0,
          bottom: 0,
          child: Center(
            child: _FilterButton(
              active: active,
              onTap: onFilters,
              size: lerp(52, 48),
              fill: 1 - merge,
            ),
          ),
        ),
      ],
    );
  }
}

/// Search pinned to the top once the panel's row scrolls up to it. The
/// filter button merges into the field as [progress] goes from 0 to 1.
class _PinnedSearch extends ConsumerWidget {
  final ValueNotifier<double> progress;
  final TextEditingController search;
  final bool active;
  final ValueChanged<String> onQuery;
  final VoidCallback onFilters;

  const _PinnedSearch({
    required this.progress,
    required this.search,
    required this.active,
    required this.onQuery,
    required this.onFilters,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final top = MediaQuery.paddingOf(context).top;
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, t, _) {
        final merge = t.clamp(0.0, 1.0);
        final row = Padding(
          padding: EdgeInsets.fromLTRB(20, top + 8, 20, 12),
          child: _SearchRow(
            search: search,
            active: active,
            onQuery: onQuery,
            onFilters: onFilters,
            merge: merge,
          ),
        );
        // Backing in the status bar strip's colour that fades in with the
        // merge; a hairline once it's fully over the content.
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: Opacity(
                  opacity: merge,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: scheme.hairline, width: 0.5),
                      ),
                    ),
                    // Same solid colour as the status bar strip.
                    child: ColoredBox(color: scheme.surfaceSoft),
                  ),
                ),
              ),
            ),
            row,
          ],
        );
      },
    );
  }
}

/// Opens the filters. A dot shows when any is changed.
class _FilterButton extends ConsumerWidget {
  final bool active;
  final VoidCallback onTap;

  /// 52 on its own, 48 once merged into the search field.
  final double size;

  /// How much of the round backing shows, 1 on its own, 0 merged.
  final double fill;

  const _FilterButton({
    required this.active,
    required this.onTap,
    this.size = 52,
    this.fill = 1,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final edge = scheme.hairline;
    return Semantics(
      container: true,
      button: true,
      label: active ? 'Filters, on' : 'Filters',
      excludeSemantics: true,
      child: Material(
        color: scheme.surface.withValues(alpha: 0.9 * fill),
        shape: CircleBorder(
          side: BorderSide(color: edge.withValues(alpha: edge.a * fill)),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  AppIcons.slidersHorizontal,
                  size: 20,
                  color: scheme.textPrimary,
                ),
                if (active)
                  Positioned(
                    top: size / 4,
                    right: size / 4,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primary,
                        border: Border.all(color: scheme.surface, width: 1.5),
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

/// Filter chip: 40 tall pill; selected is the raised finish.
class _Chip extends ConsumerWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final style = AppTypography.typeLabel.copyWith(
      fontWeight: FontWeight.w600,
      color: selected ? scheme.onPrimary : scheme.textPrimary,
    );
    final body = Container(
      // 38 tall to look at; the padding below takes the tap area to 48.
      // Grows with the label at large text sizes.
      constraints: const BoxConstraints(minHeight: 38),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      // Sized to the label, also inside a Wrap.
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text(label, style: style)],
      ),
    );
    final radius = BorderRadius.circular(AppRadius.pill);
    final chip = selected
        ? RaisedSurface(
            borderRadius: radius,
            shadows: AppShadows.raisedSm(scheme),
            borderColor: Colors.white.withValues(alpha: 0.08),
            child: InkWell(borderRadius: radius, onTap: onTap, child: body),
          )
        : Material(
            color: scheme.surface.withValues(alpha: 0.85),
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: scheme.hairline),
            ),
            child: InkWell(borderRadius: radius, onTap: onTap, child: body),
          );
    // Taps on the 5pt above and below the chip still count, so the tap
    // area stays 48 tall. The semantics node is the chip itself.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: chip,
        ),
      ),
    );
  }
}

class _Section extends ConsumerWidget {
  final String title;
  final List<Activity> activities;
  final Set<String> doneToday;

  /// Cards to show; null shows them all.
  final int? limit;

  /// Set on All: the count becomes a button that picks this area.
  final VoidCallback? onSeeAll;

  const _Section({
    required this.title,
    required this.activities,
    required this.doneToday,
    this.limit,
    this.onSeeAll,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final total = activities.length;
    final countText = total == 1 ? '1 activity' : '$total activities';
    final count = Text(
      countText,
      style: AppTypography.typeCaption.copyWith(color: scheme.textSecondary),
    );
    final n = limit == null || total < limit! ? total : limit!;
    // The count button is 48 tall to tap; take the extra back from the
    // gaps around the header so the cards sit where the spec puts them.
    final stack = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    // Large text makes the header taller than 48 anyway.
    final slack = onSeeAll == null || stack ? 0.0 : 11.0;
    Widget card(Activity a) =>
        _LibraryCard(activity: a, done: doneToday.contains(a.id));
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 24 - slack, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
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
              if (onSeeAll == null)
                count
              else
                Semantics(
                  button: true,
                  label: 'See all $countText in $title',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: onSeeAll,
                    borderRadius: BorderRadius.circular(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Center(widthFactor: 1, child: count),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: AppSpacing.space3 - slack),
          if (stack)
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.space3),
              IntrinsicHeight(child: card(activities[i])),
            ]
          else
            for (var i = 0; i < n; i += 2) ...[
              if (i > 0) const SizedBox(height: AppSpacing.space3),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: card(activities[i])),
                    const SizedBox(width: AppSpacing.space3),
                    Expanded(
                      child: i + 1 < n
                          ? card(activities[i + 1])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

/// Library loading: three areas, each a header and a row of two cards
/// shaped like [_LibraryCard].
class _LibrarySkeleton extends StatelessWidget {
  const _LibrarySkeleton();

  @override
  Widget build(BuildContext context) {
    Widget card(double title) => Expanded(
      child: AppSkeletonCard(
        minHeight: 165,
        padding: const EdgeInsets.fromLTRB(16, 16, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                AppSkeleton(width: 64, height: 10),
                Spacer(),
                AppSkeleton.circle(size: 20),
              ],
            ),
            const SizedBox(height: 26),
            AppSkeleton(width: title, height: 16),
            const SizedBox(height: 30),
            const AppSkeleton(width: 56, height: 12),
          ],
        ),
      ),
    );
    return Semantics(
      label: 'Loading activities',
      child: Column(
        children: [
          for (final t in const [
            (120.0, 100.0, 80.0),
            (130.0, 70.0, 110.0),
            (110.0, 90.0, 96.0),
          ])
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      AppSkeleton(
                        width: t.$1,
                        height: 20,
                        borderRadius: AppRadius.smRadius,
                      ),
                      const Spacer(),
                      const AppSkeleton(width: 76, height: 12),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      card(t.$2),
                      const SizedBox(width: AppSpacing.space3),
                      card(t.$3),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _difficulty(String d) => switch (d) {
  'easy' => 'Easy',
  'moderate' => 'Moderate',
  'challenging' => 'Challenging',
  _ => '',
};

/// Library card: difficulty in the area colour, area icon, title, then
/// time. Done today it takes the raised finish.
class _LibraryCard extends ConsumerWidget {
  final Activity activity;
  final bool done;

  const _LibraryCard({required this.activity, required this.done});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final level = _difficulty(activity.difficulty);
    final radius = BorderRadius.circular(AppRadius.xl);
    final body = Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: () => context.push(AppRoutes.activity(activity.id)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 165),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        level,
                        style: AppTypography.typeMicro.copyWith(
                          color: done ? scheme.onPrimary : scheme.textSecondary,
                        ),
                      ),
                    ),
                    Icon(
                      domainIcon(activity.domainCode),
                      size: 20,
                      color: done ? scheme.onPrimary : scheme.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.space5),
                Text(
                  activity.title,
                  style: AppTypography.typeCardTitle.copyWith(
                    color: done ? scheme.onPrimary : scheme.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.space3),
                Divider(
                  height: 1,
                  color: done
                      ? scheme.onPrimary.withValues(alpha: 0.3)
                      : scheme.hairline,
                ),
                const SizedBox(height: AppSpacing.space3),
                if (done)
                  Row(
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x1F000000),
                              blurRadius: 4,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          AppIcons.check,
                          size: 12,
                          color: scheme.isDark
                              ? scheme.background
                              : scheme.raisedBottom,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Done today',
                        style: AppTypography.typeCaptionStrong.copyWith(
                          color: scheme.onPrimary,
                        ),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Icon(
                        AppIcons.clock,
                        size: 15,
                        color: scheme.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${activity.durationMinutes} min',
                          style: AppTypography.typeCaption.copyWith(
                            fontWeight: FontWeight.w400,
                            color: scheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
    final card = Semantics(
      button: true,
      label:
          '${ResultsSections.nameOf(activity.domainCode)}: ${activity.title}, '
          '$level, ${done ? 'done today' : '${activity.durationMinutes} minutes'}',
      excludeSemantics: true,
      child: body,
    );
    if (done) {
      return RaisedSurface(
        borderRadius: radius,
        shadows: AppShadows.raisedLg(scheme),
        borderColor: Colors.white.withValues(alpha: 0.08),
        child: card,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: radius,
        border: Border.all(color: scheme.hairline),
        boxShadow: scheme.isDark ? null : AppShadows.elev1,
      ),
      child: card,
    );
  }
}

/// Nothing matches: says what was searched and clears everything.
class _NoResults extends ConsumerWidget {
  final String query;
  final VoidCallback onClear;

  const _NoResults({required this.query, required this.onClear});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 28, 30, 0),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  stops: const [0, 0.68],
                  colors: [
                    scheme.glow.withValues(alpha: scheme.isDark ? 0.18 : 0.4),
                    scheme.glow.withValues(alpha: 0),
                  ],
                ),
              ),
              child: Icon(
                AppIcons.cloud,
                size: 84,
                color: scheme.primary.withValues(alpha: 0.7),
              ),
            ),
          ),
          Text(
            query.isEmpty
                ? 'Nothing matches these filters'
                : 'Nothing for "$query" yet',
            textAlign: TextAlign.center,
            style: AppTypography.typeFeature.copyWith(
              fontSize: 22,
              height: 28 / 22,
              letterSpacing: 0,
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            query.isEmpty
                ? 'Try another area, a longer time or all ages.'
                : 'Try another word, or pick a different area.',
            textAlign: TextAlign.center,
            style: AppTypography.typeBody.copyWith(color: scheme.textBody),
          ),
          const SizedBox(height: 20),
          AppButton.secondary(
            label: query.isEmpty ? 'Reset filters' : 'Clear search',
            expand: false,
            onPressed: onClear,
          ),
        ],
      ),
    );
  }
}

class _LoadFailed extends ConsumerWidget {
  final VoidCallback onRetry;

  const _LoadFailed({required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 48, 30, 0),
      child: Column(
        children: [
          Text(
            "Couldn't load activities",
            textAlign: TextAlign.center,
            style: AppTypography.typeSection.copyWith(
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            'Check your connection and try again.',
            textAlign: TextAlign.center,
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          const SizedBox(height: 20),
          AppButton.secondary(
            label: 'Try again',
            expand: false,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// Area, time, difficulty and age, applied as you tap. Reset puts them
/// back.
class _FilterSheet extends ConsumerStatefulWidget {
  final ActivityFilters filters;
  final String? childName;

  /// Difficulty levels the library has, easiest first.
  final List<String> levels;
  final ValueChanged<ActivityFilters> onChanged;

  const _FilterSheet({
    required this.filters,
    required this.childName,
    required this.levels,
    required this.onChanged,
  });

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late var _f = widget.filters;

  void _set(ActivityFilters f) {
    setState(() => _f = f);
    widget.onChanged(f);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = widget.childName;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.space3),
      child: Text(
        t,
        style: AppTypography.typeLabel.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.textSecondary,
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: scheme.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(top: 12),
      // Padding inside the scroll view so chip shadows aren't clipped.
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: scheme.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Filters',
                    style: AppTypography.typeSection.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _f.sheetActive
                      ? () => _set(
                          _f.copyWith(
                            domain: () => null,
                            maxMinutes: () => null,
                            allAges: false,
                            difficulty: () => null,
                          ),
                        )
                      : null,
                  child: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.space4),
            label('Area'),
            Wrap(
              spacing: AppSpacing.space2,
              runSpacing: AppSpacing.space2,
              children: [
                _Chip(
                  label: 'All',
                  selected: _f.domain == null,
                  onTap: () => _set(_f.copyWith(domain: () => null)),
                ),
                for (final d in QuestionnaireFlow.domains)
                  _Chip(
                    label: d.name,
                    selected: _f.domain == d.code,
                    onTap: () => _set(_f.copyWith(domain: () => d.code)),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            label('Time'),
            Wrap(
              spacing: AppSpacing.space2,
              runSpacing: AppSpacing.space2,
              children: [
                for (final m in const [null, 5, 10, 15])
                  _Chip(
                    label: m == null ? 'Any length' : 'Up to $m min',
                    selected: _f.maxMinutes == m,
                    onTap: () => _set(_f.copyWith(maxMinutes: () => m)),
                  ),
              ],
            ),
            if (widget.levels.length > 1) ...[
              const SizedBox(height: 20),
              label('Difficulty'),
              Wrap(
                spacing: AppSpacing.space2,
                runSpacing: AppSpacing.space2,
                children: [
                  for (final l in [null, ...widget.levels])
                    _Chip(
                      label: l == null ? 'Any' : _difficulty(l),
                      selected: _f.difficulty == l,
                      onTap: () => _set(_f.copyWith(difficulty: () => l)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            label('Ages'),
            Wrap(
              spacing: AppSpacing.space2,
              runSpacing: AppSpacing.space2,
              children: [
                _Chip(
                  label: name == null ? "Your child's age" : "$name's age",
                  selected: !_f.allAges,
                  onTap: () => _set(_f.copyWith(allAges: false)),
                ),
                _Chip(
                  label: 'All ages',
                  selected: _f.allAges,
                  onTap: () => _set(_f.copyWith(allAges: true)),
                ),
              ],
            ),
            const SizedBox(height: 28),
            AppButton.primary(
              label: 'Done',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
