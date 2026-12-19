part of 'progress_page.dart';

// FT-050: Progress, Development (spec 10.7.6/10.7.7). Questionnaires and
// where the child is now, from stored results only. Practice never feeds
// this view.

const _ordinals = ['First', 'Second', 'Third', 'Fourth', 'Fifth', 'Sixth'];

String _ordinal(int n) => n >= 1 && n <= _ordinals.length
    ? '${_ordinals[n - 1]} questionnaire'
    : 'Questionnaire $n';

/// "Communication", "Communication and Cognitive", "A, B and C".
String _areas(List<String> codes) {
  final names = [for (final c in codes) ResultsSections.nameOf(c)];
  if (names.length < 2) return names.join();
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// "Strongest in A, B and C. Focusing on X, Y and Z."
String _summary(QuestionnaireRecord r) => [
  if (r.strongest.isNotEmpty) 'Strongest in ${_areas(r.strongest)}.',
  if (r.focus.isNotEmpty) 'Focusing on ${_areas(r.focus)}.',
].join(' ');

String _longDate(DateTime t) => DateFormat('d MMMM y').format(t.toLocal());

String _possessive(String gender) => switch (gender) {
  'girl' => 'her',
  'boy' => 'his',
  _ => 'their',
};

class _Development extends ConsumerWidget {
  final ChildModel child;

  const _Development({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(assessmentHistoryProvider(child.id));
    final loaded = history.valueOrNull;
    if (loaded == null) {
      if (history.hasError) {
        return _LoadFailed(
          title: "Couldn't load the questionnaires",
          busy: history.isLoading,
          onRetry: () => ref.invalidate(assessmentHistoryProvider(child.id)),
        );
      }
      return const _DevelopmentSkeleton();
    }
    final latest = loaded.latest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Questionnaires'),
        if (loaded.scored.isEmpty)
          const _PlainCard(
            text:
                'No questionnaires yet. Results show here once one is '
                'finished.',
          ),
        for (final r in loaded.scored) ...[
          _QuestionnaireCard(
            record: r,
            onTap: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    QuestionnaireRecordPage(child: child, record: r),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (loaded.unfinished.isNotEmpty) ...[
          const SizedBox(height: 14),
          const _SectionTitle('Not finished'),
          for (final u in loaded.unfinished) ...[
            _UnfinishedCard(entry: u),
            const SizedBox(height: 12),
          ],
        ],
        if (latest != null) ...[
          const SizedBox(height: 14),
          _SectionTitle('Where ${child.name} is now'),
          _LevelList(domains: latest.domains),
          _SummaryCard(childId: child.id),
        ],
        const SizedBox(height: 26),
        _CheckInAgain(child: child, history: loaded),
      ],
    );
  }
}

/// What the latest questionnaire means, in words (SCRUM-124). Shows
/// nothing while it loads, when there's nothing to summarise yet or when
/// the server can't be reached: the levels above stand on their own.
class _SummaryCard extends ConsumerWidget {
  final String childId;

  const _SummaryCard({required this.childId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final summary = ref.watch(aiSummaryProvider(childId)).valueOrNull;
    if (summary == null) return const SizedBox.shrink();
    final body = AppTypography.typeBody.copyWith(color: scheme.textBody);
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle('What this means'),
          Container(
            key: const ValueKey('development-summary'),
            padding: const EdgeInsets.all(AppSpacing.space5),
            decoration: _whiteCard(scheme),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(summary.summary, style: body),
                for (final f in summary.focusAreas) ...[
                  const SizedBox(height: AppSpacing.space3),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${ResultsSections.nameOf(f.key)}. ',
                          style: AppTypography.typeBodyStrong.copyWith(
                            color: scheme.textPrimary,
                          ),
                        ),
                        TextSpan(text: f.text),
                      ],
                    ),
                    style: body,
                  ),
                ],
                if (summary.disclaimer.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.space4),
                  Text(
                    summary.disclaimer,
                    style: AppTypography.typeCaption.copyWith(
                      color: scheme.textSecondary,
                    ),
                  ),
                ],
                if (!summary.written && summary.retryable)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () =>
                          ref.invalidate(aiSummaryProvider(childId)),
                      child: const Text('Try again'),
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

/// Take the questionnaire again (FT-052): any time, never blocked by dates.
/// An unfinished one is picked up instead of starting another.
class _CheckInAgain extends ConsumerWidget {
  final ChildModel child;
  final AssessmentHistory history;

  const _CheckInAgain({required this.child, required this.history});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final draft = history.unfinished
        .where((u) => u.status == 'in_progress')
        .isNotEmpty;
    final note = draft
        ? 'Your answers so far are kept.'
        : history.scored.length < 2
        ? 'Any time. Changes show once there are two to compare.'
        : 'Any time.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: scheme.primary.withValues(alpha: scheme.isDark ? 0.14 : 0.08),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () async {
              if (!draft && await _confirm(context, child) != true) return;
              if (context.mounted) context.go(AppRoutes.checkIn);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      AppIcons.arrowClockwise,
                      size: 18,
                      color: scheme.primaryStrong,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        draft
                            ? 'Continue the questionnaire'
                            : 'Take the questionnaire again',
                        textAlign: TextAlign.center,
                        style: AppTypography.typeBodyStrong.copyWith(
                          fontSize: 16,
                          color: scheme.primaryStrong,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          note,
          textAlign: TextAlign.center,
          style: AppTypography.typeCaption.copyWith(
            color: scheme.textSecondary,
          ),
        ),
      ],
    );
  }

  static Future<bool?> _confirm(BuildContext context, ChildModel child) {
    final they = switch (child.gender) {
      'girl' => ('her', 'she'),
      'boy' => ('his', 'he'),
      _ => ('their', 'they'),
    };
    return showAppBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (context) =>
          _AgainSheet(name: child.name, possessive: they.$1, subject: they.$2),
    );
  }
}

class _AgainSheet extends ConsumerWidget {
  final String name;
  final String possessive;
  final String subject;

  const _AgainSheet({
    required this.name,
    required this.possessive,
    required this.subject,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Take the questionnaire again',
                style: AppTypography.typeSection.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'The questions follow $name\'s age today, so some may be new '
              'or a step harder than last time. That\'s expected as '
              '$subject grows.',
              style: AppTypography.typeBody.copyWith(
                color: scheme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Earlier results stay as they were. You can stop part way and '
              'pick up later.',
              style: AppTypography.typeBody.copyWith(
                color: scheme.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            AppButton.primary(
              label: 'Start',
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                'Not now',
                style: AppTypography.typeBodyStrong.copyWith(
                  color: scheme.primaryStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuestionnaireCard extends ConsumerWidget {
  final QuestionnaireRecord record;
  final VoidCallback onTap;

  const _QuestionnaireCard({required this.record, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final summary = _summary(record);
    return Semantics(
      button: true,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: _whiteCard(scheme),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _ordinal(record.number),
                          style: AppTypography.typeCaptionStrong.copyWith(
                            fontSize: 14,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      Icon(
                        AppIcons.caretRight,
                        size: 20,
                        color: scheme.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _longDate(record.completedAt),
                    style: AppTypography.typeCardTitle.copyWith(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: scheme.textPrimary,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      summary,
                      style: AppTypography.typeBody.copyWith(
                        fontSize: 14.5,
                        height: 21 / 14.5,
                        color: scheme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Started but not scored: kept apart from the history.
class _UnfinishedCard extends ConsumerWidget {
  final UnfinishedQuestionnaire entry;

  const _UnfinishedCard({required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final answered = entry.answered == 1
        ? '1 question answered'
        : '${entry.answered} questions answered';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: scheme.isDark
            ? scheme.surface.withValues(alpha: 0.6)
            : Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: scheme.hairline),
      ),
      child: Row(
        children: [
          Icon(AppIcons.hourglass, size: 22, color: scheme.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Started ${_longDate(entry.startedAt)}',
                  style: AppTypography.typeLabel.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: scheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.status == 'submitted'
                      ? 'Submitted. Results show here once they are ready.'
                      : "$answered. It's added here once it's finished.",
                  style: AppTypography.typeCaption.copyWith(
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

/// Every area with its stage dots, lowest first.
class _LevelList extends ConsumerWidget {
  final List<DomainResult> domains;
  final ValueChanged<DomainResult>? onTap;

  const _LevelList({required this.domains, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final divider = scheme.divider;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _whiteCard(scheme),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (var i = 0; i < domains.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: divider),
              _LevelRow(
                result: domains[i],
                onTap: onTap == null ? null : () => onTap!(domains[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LevelRow extends ConsumerWidget {
  final DomainResult result;
  final VoidCallback? onTap;

  const _LevelRow({required this.result, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = ResultsSections.nameOf(result.domainCode);
    final level = result.displayLevel;
    final filled = switch (level) {
      'Consistent' => 3,
      'Building' => 2,
      _ => 1,
    };
    final nameText = Text(
      name,
      style: AppTypography.typeLabel.copyWith(
        fontSize: 15,
        color: scheme.textPrimary,
      ),
    );
    final stage = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < filled ? scheme.primary : null,
              border: i < filled
                  ? null
                  : Border.all(
                      color: scheme.primary.withValues(alpha: 0.5),
                      width: 1,
                    ),
            ),
          ),
        const SizedBox(width: 6),
        Text(
          level,
          softWrap: false,
          style: AppTypography.typeCaptionStrong.copyWith(
            color: scheme.primaryStrong,
          ),
        ),
      ],
    );
    // Large text: the stage goes under the name so no word breaks.
    final stacked = MediaQuery.textScalerOf(context).scale(15) > 22;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [nameText, const SizedBox(height: 4), stage],
                  )
                : nameText,
          ),
          if (!stacked) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 112),
              child: stage,
            ),
          ],
          if (onTap != null)
            Icon(AppIcons.caretRight, size: 18, color: scheme.textSecondary),
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label: '$name, $level',
      excludeSemantics: true,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

class _PlainCard extends ConsumerWidget {
  final String text;

  const _PlainCard({required this.text});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.space5),
      decoration: _whiteCard(scheme),
      child: Text(
        text,
        style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
      ),
    );
  }
}

/// One past questionnaire, as it was scored: the stored level for every
/// area and the versions it used. An area opens what was seen in it.
class QuestionnaireRecordPage extends ConsumerWidget {
  final ChildModel child;
  final QuestionnaireRecord record;

  const QuestionnaireRecordPage({
    super.key,
    required this.child,
    required this.record,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final summary = _summary(record);
    final results = AssessmentResults(
      assessmentId: record.assessmentId,
      childId: child.id,
      childName: child.name,
      childGender: ChildGender.fromValue(child.gender),
      submittedAt: record.submittedAt,
      domains: record.domains,
    );
    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: StatusBarBacking(
          child: SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                MediaQuery.paddingOf(context).bottom + 32,
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: AppBackButton(
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _ordinal(record.number),
                  style: AppTypography.typeCaptionStrong.copyWith(
                    fontSize: 14,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Semantics(
                  header: true,
                  child: Text(
                    _longDate(record.completedAt),
                    style: AppTypography.typeDisplay.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    summary,
                    style: AppTypography.typeBody.copyWith(
                      color: scheme.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 26),
                _SectionTitle('What you saw then'),
                _LevelList(
                  domains: record.domains,
                  onTap: (d) {
                    final rank = record.focus.indexOf(d.domainCode);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DomainDetailPage(
                          results: results,
                          result: d,
                          focusArea: rank < 0 ? null : rank + 1,
                        ),
                      ),
                    );
                  },
                ),
                if (GuidanceRules.forResults(results) case final guidance?) ...[
                  const SizedBox(height: 16),
                  GuidanceNote(guidance: guidance),
                ],
                const SizedBox(height: 16),
                Text(
                  'Results as they were on the day, from question set '
                  '${record.questionBankVersion} and scoring '
                  '${record.scoringVersion}.',
                  textAlign: TextAlign.center,
                  style: AppTypography.typeCaption.copyWith(
                    color: scheme.textSecondary,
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
