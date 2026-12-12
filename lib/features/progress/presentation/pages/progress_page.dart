import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/services/navigation_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/layout/status_bar_backing.dart';
import '../../../../core/widgets/overlays/app_bottom_sheet.dart';
import '../../../assessment/domain/results_sections.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../dashboard/data/dashboard_repository.dart';
import '../../../dashboard/presentation/pages/dashboard_page.dart'
    show domainIcon;
import '../../../onboarding/data/child_repository.dart';
import '../../../onboarding/domain/models/child_model.dart';
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../data/activity_history_repository.dart';

/// Progress tab (V2 deck slide 8, spec 10.7.4/10.7.5). Practice lists the
/// activities finished with the child, newest first, a page at a time
/// (FT-049). It shows effort only, never developmental change.
class ProgressPage extends ConsumerStatefulWidget {
  const ProgressPage({super.key});

  static const pageSize = 20;

  @override
  ConsumerState<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends ConsumerState<ProgressPage> {
  var _practice = true;

  final _entries = <HistoryEntry>[];
  String? _childId;
  bool _loading = false;
  bool _failed = false;
  bool _moreFailed = false;
  bool _end = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    // setState isn't allowed until the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final child = ref.read(childNotifierProvider);
      if (child == null) {
        _loadChild();
      } else if (_childId == null) {
        _reload(child.id);
      }
    });
  }

  Future<void> _loadChild() async {
    setState(() => _failed = false);
    try {
      await NavigationService.loadActiveChildIfAny(ref);
    } catch (e) {
      debugPrint('Loading the child failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Starts again from the newest entry.
  Future<void> _reload(String childId) async {
    final gen = ++_generation;
    setState(() {
      _childId = childId;
      _loading = true;
      _failed = false;
      _moreFailed = false;
    });
    try {
      final page = await ref
          .read(activityHistoryRepositoryProvider)
          .page(childId, limit: ProgressPage.pageSize);
      if (!mounted || gen != _generation) return;
      setState(() {
        _entries
          ..clear()
          ..addAll(page);
        _end = page.length < ProgressPage.pageSize;
      });
    } catch (e) {
      debugPrint('Loading history failed: $e');
      if (mounted && gen == _generation) setState(() => _failed = true);
    }
    if (mounted && gen == _generation) setState(() => _loading = false);
  }

  Future<void> _more() async {
    final childId = _childId;
    if (childId == null || _loading || _end || _entries.isEmpty) return;
    final gen = _generation;
    setState(() {
      _loading = true;
      _moreFailed = false;
    });
    try {
      final page = await ref
          .read(activityHistoryRepositoryProvider)
          .page(childId, after: _entries.last, limit: ProgressPage.pageSize);
      if (!mounted || gen != _generation) return;
      setState(() {
        _entries.addAll(page);
        _end = page.length < ProgressPage.pageSize;
      });
    } catch (e) {
      debugPrint('Loading more history failed: $e');
      if (mounted && gen == _generation) setState(() => _moreFailed = true);
    }
    if (mounted && gen == _generation) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final child = ref.watch(childNotifierProvider);

    ref.listen<ChildModel?>(childNotifierProvider, (_, next) {
      if (next != null && next.id != _childId) _reload(next.id);
    });
    if (child != null) {
      // A finish elsewhere bumps home's total; pick it up here too.
      ref.listen<int?>(
        dashboardHomeProvider(child.id)
            .select((v) => v.valueOrNull?.completedTotal),
        (prev, next) {
          if (prev != null && next != null && next != prev) _reload(child.id);
        },
      );
    }

    final List<Widget> content;
    if (!_practice) {
      content = const [_DevelopmentSoon()];
    } else if (_entries.isNotEmpty) {
      content = [
        const _SectionTitle('Recent'),
        _HistoryList(entries: _entries, onOpen: _open),
        if (_moreFailed)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.space3),
            child: Center(
              child: TextButton(
                onPressed: _more,
                child: const Text("Couldn't load more. Try again"),
              ),
            ),
          )
        else if (!_end)
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.space4),
            child: Center(child: CircularProgressIndicator()),
          ),
      ];
    } else if (_failed) {
      content = [
        _LoadFailed(
          busy: _loading,
          onRetry: () => child == null ? _loadChild() : _reload(child.id),
        ),
      ];
    } else if (_loading || child == null || _childId != child.id) {
      content = const [
        Padding(
          padding: EdgeInsets.only(top: 80),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else {
      content = [
        _NoPractice(
          name: child.name,
          onSeePick: () => context.go(AppRoutes.home),
        ),
      ];
    }

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final list = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (_practice &&
            !_moreFailed &&
            n.metrics.extentAfter < 400 &&
            n.metrics.axis == Axis.vertical) {
          _more();
        }
        return false;
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: bottomInset + 112),
        children: [
          _Panel(
            child: child,
            practice: _practice,
            onPractice: (v) => setState(() => _practice = v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: content,
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: StatusBarBacking(
          child: child == null
              ? list
              : RefreshIndicator(
                  color: scheme.primary,
                  onRefresh: () => _reload(child.id),
                  child: list,
                ),
        ),
      ),
    );
  }

  void _open(HistoryEntry entry) {
    final name = ref.read(childNotifierProvider)?.name;
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (sheet) => _EntryDetail(
        entry: entry,
        childName: name,
        onSeeActivity: () {
          Navigator.of(sheet).pop();
          // The detail screen only opens a session if Start is tapped.
          context.push(AppRoutes.activity(entry.activityId));
        },
      ),
    );
  }
}

// ─── Labels ───────────────────────────────────────────────────────────────

const _difficultyLabels = {
  'too_easy': 'Too easy',
  'just_right': 'Just right',
  'too_difficult': 'Too hard',
};

const _engagementLabels = {
  'low': 'Not really',
  'moderate': 'A bit',
  'high': 'Loved it',
};

/// "Just right · Loved it", or null when neither question was answered.
String? _feedbackLine(HistoryEntry e) {
  final parts = [
    if (_difficultyLabels[e.difficulty] case final d?) d,
    if (_engagementLabels[e.engagement] case final g?) g,
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String _minutes(Duration d) {
  final m = (d.inSeconds / 60).round();
  return '${m < 1 ? 1 : m} min';
}

/// Today, Yesterday, "Wednesday, 10 December", or with the year when it
/// isn't this year.
String _day(DateTime t, DateTime now) {
  final d = DateUtils.dateOnly(t.toLocal());
  final today = DateUtils.dateOnly(now);
  final days = today.difference(d).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (d.year != today.year) return DateFormat('d MMMM y').format(d);
  return DateFormat('EEEE, d MMMM').format(d);
}

Color _domainColor(BuildContext context, AppColorScheme scheme, String code) =>
    AppColors.domainColorFor(
      ResultsSections.nameOf(code),
      isDark: Theme.of(context).brightness == Brightness.dark,
    ) ??
    scheme.primary;

BoxDecoration _whiteCard(AppColorScheme scheme) => BoxDecoration(
  color: scheme.surface,
  borderRadius: BorderRadius.circular(AppRadius.xl),
  border: Border.all(
    color: scheme.isDark ? scheme.border : const Color(0xFFE1EEEA),
  ),
  boxShadow: scheme.isDark ? null : AppShadows.elev1,
);

// ─── Panel ────────────────────────────────────────────────────────────────

/// Soft top panel: child and age, title, Practice/Development and the
/// effort-not-change caption.
class _Panel extends ConsumerWidget {
  final ChildModel? child;
  final bool practice;
  final ValueChanged<bool> onPractice;

  const _Panel({
    required this.child,
    required this.practice,
    required this.onPractice,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final top = MediaQuery.paddingOf(context).top;
    final c = child;
    final age = c == null ? null : ChildAge.of(c.dateOfBirth, DateTime.now());
    final name = c?.name ?? 'your child';
    return Container(
      margin: const EdgeInsets.only(bottom: 26),
      padding: EdgeInsets.fromLTRB(20, top + 8, 20, 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: scheme.isDark
              ? const [Color(0xFF162829), Color(0xFF1B3031)]
              : const [Color(0xFFE5F4F0), Color(0xFFD9EFE8)],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(34)),
        boxShadow: scheme.isDark ? null : AppShadows.elev3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c != null)
            Text(
              age == null ? c.name : '${c.name} · ${age.label}',
              style: AppTypography.typeLabel.copyWith(
                color: scheme.textSecondary,
              ),
            ),
          const SizedBox(height: 2),
          Semantics(
            header: true,
            child: Text(
              'Progress',
              style: AppTypography.typeDisplay.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          _Segmented(practice: practice, onChanged: onPractice),
          const SizedBox(height: 14),
          Text(
            practice
                ? 'Time you spend practising with $name. This shows effort, '
                      'not developmental change.'
                : 'How $name is doing in each area, from your check-ins.',
            style: AppTypography.typeCaption.copyWith(
              fontSize: 14,
              height: 20 / 14,
              color: scheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Segmented extends ConsumerWidget {
  final bool practice;
  final ValueChanged<bool> onChanged;

  const _Segmented({required this.practice, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    Widget segment(String label, bool value) {
      final selected = practice == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            onTap: () => onChanged(value),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              decoration: BoxDecoration(
                color: selected
                    ? (scheme.isDark ? scheme.surface : Colors.white)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                boxShadow: selected && !scheme.isDark ? AppShadows.elev2 : null,
              ),
              // One line: a long label shrinks rather than breaking.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: AppTypography.typeBodyStrong.copyWith(
                    fontSize: 15,
                    color: selected ? scheme.textPrimary : scheme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        children: [segment('Practice', true), segment('Development', false)],
      ),
    );
  }
}

// ─── Practice ─────────────────────────────────────────────────────────────

class _SectionTitle extends ConsumerWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 12),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: AppTypography.typeSection.copyWith(color: scheme.textPrimary),
        ),
      ),
    );
  }
}

class _HistoryList extends ConsumerWidget {
  final List<HistoryEntry> entries;
  final ValueChanged<HistoryEntry> onOpen;

  const _HistoryList({required this.entries, required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final now = DateTime.now();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _whiteCard(scheme),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) Divider(height: 1, color: scheme.border),
              _HistoryRow(
                entry: entries[i],
                now: now,
                onTap: () => onOpen(entries[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends ConsumerWidget {
  final HistoryEntry entry;
  final DateTime now;
  final VoidCallback onTap;

  const _HistoryRow({
    required this.entry,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final color = _domainColor(context, scheme, entry.domainCode);
    final feedback = _feedbackLine(entry);
    final area = ResultsSections.nameOf(entry.domainCode);
    final day = _day(entry.completedAt, now);
    final mins = _minutes(entry.duration);
    return Semantics(
      button: true,
      label:
          '${entry.title}, $area, $day, $mins'
          '${feedback == null ? '' : ', $feedback'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(domainIcon(entry.domainCode), color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: AppTypography.typeLabel.copyWith(
                        color: scheme.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$area · $day',
                      style: AppTypography.typeCaption.copyWith(
                        color: scheme.textSecondary,
                      ),
                    ),
                    if (feedback != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        feedback,
                        style: AppTypography.typeCaption.copyWith(
                          color: scheme.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                mins,
                style: AppTypography.typeCaption.copyWith(
                  color: scheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One finished activity: when, how long and the answers. Nothing here
/// starts a session.
class _EntryDetail extends ConsumerWidget {
  final HistoryEntry entry;
  final String? childName;
  final VoidCallback onSeeActivity;

  const _EntryDetail({
    required this.entry,
    required this.childName,
    required this.onSeeActivity,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final color = _domainColor(context, scheme, entry.domainCode);
    final local = entry.completedAt.toLocal();
    final when =
        '${_day(entry.completedAt, DateTime.now())} at '
        '${DateFormat.jm().format(local)}';
    Widget fact(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: scheme.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$label  ',
                    style: TextStyle(color: scheme.textSecondary),
                  ),
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      color: scheme.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              style: AppTypography.typeBody,
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ResultsSections.nameOf(entry.domainCode),
            style: AppTypography.typeCaptionStrong.copyWith(color: color),
          ),
          const SizedBox(height: 4),
          Text(
            entry.title,
            style: AppTypography.typeCardTitle.copyWith(
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          fact(Icons.event_outlined, 'Finished', when),
          fact(
            Icons.schedule_rounded,
            'Time together',
            _minutes(entry.duration),
          ),
          fact(
            Icons.tune_rounded,
            'How it felt',
            _difficultyLabels[entry.difficulty] ?? 'Not answered',
          ),
          fact(
            Icons.favorite_border_rounded,
            'How into it',
            _engagementLabels[entry.engagement] ?? 'Not answered',
          ),
          const SizedBox(height: 24),
          AppButton.secondary(label: 'See activity', onPressed: onSeeActivity),
        ],
      ),
    );
  }
}

/// Nothing finished yet (spec 10.7.5): seedling, one line and a way back to
/// today's pick.
class _NoPractice extends ConsumerWidget {
  final String name;
  final VoidCallback onSeePick;

  const _NoPractice({required this.name, required this.onSeePick});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 25),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    scheme.primary.withValues(alpha: 0.16),
                    scheme.primary.withValues(alpha: 0),
                  ],
                ),
              ),
              child: Icon(Icons.spa_rounded, size: 92, color: scheme.primary),
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(
              'No practice yet',
              textAlign: TextAlign.center,
              style: AppTypography.typeCardTitle.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              "When you finish an activity with $name, it'll show up here.",
              textAlign: TextAlign.center,
              style: AppTypography.typeBody.copyWith(
                color: scheme.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          _OutlinedPill(label: "See today's pick", onPressed: onSeePick),
        ],
      ),
    );
  }
}

class _OutlinedPill extends ConsumerWidget {
  final String label;
  final VoidCallback onPressed;

  const _OutlinedPill({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Material(
      color: scheme.isDark
          ? scheme.surface
          : Colors.white.withValues(alpha: 0.88),
      shape: StadiumBorder(
        side: BorderSide(
          color: scheme.isDark ? scheme.border : const Color(0xFFD1E4DE),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: AppTypography.typeBodyStrong.copyWith(
                      fontSize: 15.5,
                      color: scheme.primaryStrong,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: scheme.primaryStrong,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadFailed extends ConsumerWidget {
  final bool busy;
  final VoidCallback onRetry;

  const _LoadFailed({required this.busy, required this.onRetry});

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
            "Couldn't load your activities",
            style: AppTypography.typeCardTitle.copyWith(
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          Text(
            'Check your connection and try again.',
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

// ─── Development ──────────────────────────────────────────────────────────

/// Placeholder until check-in history lands (FT-050/FT-051).
class _DevelopmentSoon extends ConsumerWidget {
  const _DevelopmentSoon();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.space5),
      decoration: _whiteCard(scheme),
      child: Text(
        'Your check-in results will show here soon.',
        style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
      ),
    );
  }
}
