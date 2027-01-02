import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../progress/data/assessment_history_repository.dart';
import '../../../../core/network/connectivity.dart';
import '../../../../core/network/error_catalogue.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/services/navigation_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/brand/brand_lockup.dart';
import '../../../../core/widgets/overlays/app_bottom_sheet.dart';
import '../../../../core/widgets/buttons/app_back_button.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/cards/raised_surface.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../../core/router/route_guards.dart';
import '../../../auth/data/auth_gateway.dart';
import '../../../onboarding/data/child_repository.dart';
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../data/assessment_repository.dart';
import '../../data/questionnaire_draft_store.dart';
import '../../data/eligible_questions.dart';
import '../../domain/questionnaire_flow.dart';
import '../../domain/results_sections.dart';
import '../providers/questionnaire_provider.dart';
import '../widgets/preparing_results.dart';
import '../widgets/assessment_intro_sheet.dart';
import '../widgets/communication_alert.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/widgets/feedback/app_skeleton.dart';

/// The questionnaire, one question per screen (FT-024, Frontend Spec v3
/// Questionnaire, V2 deck slide 3 "Question 1").
class QuestionnairePage extends ConsumerStatefulWidget {
  /// A check-in after the first (FT-052): no intro sheet, Close goes back
  /// to Progress, and the results open outside onboarding.
  final bool repeat;

  const QuestionnairePage({super.key, this.repeat = false});

  @override
  ConsumerState<QuestionnairePage> createState() => _QuestionnairePageState();
}

class _QuestionnairePageState extends ConsumerState<QuestionnairePage>
    with WidgetsBindingObserver {
  QuestionnaireFlow? _flow;
  String? _childId;
  String? _assessmentId;
  bool _failed = false;

  /// Set when Next is tapped with no answer; cleared by an answer.
  bool _nudge = false;

  /// Answers the server hasn't confirmed yet, sent one at a time in the
  /// order they were given (FT-026).
  Map<String, int> _pending = {};
  bool _flushing = false;
  _SaveState _saveState = _SaveState.none;
  bool _finishing = false;

  /// After See results (FT-039): the step being prepared, or null before.
  /// Once set the answers are locked and the questionnaire is gone.
  PrepStep? _prep;
  bool _prepFailed = false;

  /// Coming back to a check-in with answers already in: Welcome back
  /// (FT-067) before the question. Continue drops it.
  bool _welcome = false;

  /// Every question answered: the Questionnaire complete screen (FT-028)
  /// instead of a question.
  bool _complete = false;

  /// Opened a domain from Questionnaire complete: the domain's last
  /// question leads back there.
  bool _reviewing = false;

  /// Taking a break: the question is covered until Resume.
  bool _paused = false;

  /// The Communication popup is over the page.
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back in the app: try anything that didn't save while away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _flush();
  }

  Future<void> _start() async {
    if (!await _maybeShowIntroSheet()) return;
    await _load();
  }

  /// "Before you start" (FT-021) until the parent taps Start for this
  /// child. Not now signs out; signing in again comes back here. False
  /// when the page is leaving.
  Future<bool> _maybeShowIntroSheet() async {
    // After a restored session the child may not be loaded yet.
    if (ref.read(childNotifierProvider) == null) {
      await NavigationService.loadActiveChildIfAny(ref);
    }
    if (!mounted) return false;
    final child = ref.read(childNotifierProvider);
    if (child == null) {
      setState(() => _failed = true);
      return false;
    }
    if (widget.repeat) {
      // A new check-in, or the unfinished one: never the scored one.
      ref.read(activeAssessmentProvider.notifier).state = null;
      await beginCheckIn(ref, child.id);
      return mounted;
    }
    if (await AssessmentIntroSeen.get(child.id)) {
      // Start was tapped before: pick up that check-in.
      if (ref.read(activeAssessmentProvider) == null) {
        await beginCheckIn(ref, child.id);
      }
      return mounted;
    }
    if (!mounted) return false;
    final choice = await showAssessmentIntroSheet(
      context,
      childName: child.name,
      gender: ChildGender.fromValue(child.gender),
    );
    if (!mounted) return false;
    switch (choice) {
      case AssessmentIntroChoice.start:
        await AssessmentIntroSeen.set(child.id);
        await beginCheckIn(ref, child.id);
      case AssessmentIntroChoice.notNow:
        // Back a step to the child's profile, not out of the app.
        context.go(AppRoutes.onboardingChildProfile);
        return false;
      case null:
        break;
    }
    return mounted;
  }

  Future<void> _load() async {
    final child = ref.read(childNotifierProvider);
    if (child == null) return;
    setState(() => _failed = false);
    try {
      final assessmentId = ref.read(activeAssessmentProvider)?.id;
      final set = await ref
          .read(questionBankRepositoryProvider)
          .eligibleQuestions(child.id, assessmentId: assessmentId);
      // The server's answers are the record; without a connection the
      // device copy carries on and catches up later.
      var server = <String, int>{};
      if (assessmentId != null) {
        try {
          server = await ref
              .read(assessmentRepositoryProvider)
              .responses(assessmentId);
        } catch (e) {
          debugPrint('Loading saved answers failed: $e');
        }
      }
      final local = await QuestionnaireDraftStore.read(child.id);
      final resumed = QuestionnaireFlow.resume(
        set,
        server: server,
        local: local != null && local['assessment'] == assessmentId
            ? local
            : null,
      );
      if (!mounted) return;
      setState(() {
        _childId = child.id;
        _assessmentId = assessmentId;
        _flow = resumed.flow;
        _pending = resumed.pending;
        _complete = resumed.flow.isComplete;
        _welcome = resumed.flow.answeredCount > 0 && !_complete;
      });
      await _save();
      _flush();
    } catch (e) {
      debugPrint('Loading the questionnaire failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save() async {
    final flow = _flow;
    final childId = _childId;
    if (flow == null || childId == null) return;
    await QuestionnaireDraftStore.write(childId, {
      ...flow.toJson(),
      'assessment': _assessmentId,
      'pending': _pending,
    });
  }

  void _answer(int score) {
    final flow = _flow!;
    final questionId = flow.question.id;
    setState(() {
      flow.answer(score);
      _pending[questionId] = score;
      // Deeper steps this answer made unreachable aren't sent; the server
      // drops its copies when this one saves.
      _pending.removeWhere((id, _) => !flow.answers.containsKey(id));
      _nudge = false;
    });
    _save();
    _flush();
  }

  /// Sends unconfirmed answers, oldest first, without holding up Next
  /// (FT-025/FT-026). A failure keeps them on the device and shows Not
  /// saved; the next answer, Retry or coming back to the app tries again.
  Future<void> _flush() async {
    final assessmentId = _assessmentId;
    if (_flushing || assessmentId == null || _pending.isEmpty) return;
    _flushing = true;
    if (mounted) setState(() => _saveState = _SaveState.saving);
    final repo = ref.read(assessmentRepositoryProvider);
    var failed = false;
    try {
      while (_pending.isNotEmpty) {
        final MapEntry(key: id, value: score) = _pending.entries.first;
        try {
          await repo.saveResponse(
            assessmentId: assessmentId,
            questionId: id,
            score: score,
          );
        } catch (e) {
          debugPrint('Saving the answer failed: $e');
          failed = true;
          break;
        }
        // Changed again while sending: leave the newer score queued.
        if (_pending[id] == score) _pending.remove(id);
      }
    } finally {
      _flushing = false;
    }
    await _save();
    if (!mounted) return;
    setState(
      () => _saveState = failed
          ? _SaveState.failed
          : (_pending.isEmpty ? _SaveState.saved : _SaveState.saving),
    );
    // Answers given during a successful run go out now.
    if (!failed && _pending.isNotEmpty) _flush();
  }

  void _blockedNext() {
    HapticFeedback.selectionClick();
    setState(() => _nudge = true);
  }

  Future<void> _next() async {
    final flow = _flow!;
    if (_saveState == _SaveState.failed) _flush();
    if (flow.isLastQuestion) {
      _showComplete();
      return;
    }
    if (!_reviewing && flow.nextEntersCommunication) {
      final name = ref.read(childNotifierProvider)?.name.trim();
      setState(() => _covered = true);
      final choice = await showCommunicationAlert(
        context,
        childName: name == null || name.isEmpty ? 'your child' : name,
        onClosed: () {
          if (mounted) setState(() => _covered = false);
        },
      );
      if (!mounted) return;
      if (choice == CommunicationAlertChoice.takeBreak) return _pause();
      if (choice != CommunicationAlertChoice.proceed) return;
    }
    setState(flow.next);
    _save();
  }

  void _back() {
    setState(_flow!.back);
    _save();
  }

  /// The X: a break first, so one tap never signs anyone out.
  Future<void> _pause() async {
    await _save();
    if (mounted) setState(() => _paused = true);
  }

  /// Leaving: the answers are already kept, so it's always safe. The
  /// app has nowhere else to go until the first check-in is done, so this
  /// signs out like Not now, and signing in again resumes here.
  Future<void> _close() async {
    if (widget.repeat) return _leave();
    await _save();
    await _flush();
    if (_pending.isNotEmpty && mounted) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Some answers aren\'t saved yet'),
          content: const Text(
            'Check your connection and try again. If you leave now, your '
            'last answers won\'t be kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Leave anyway'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
      if (leave != true) {
        _flush();
        return;
      }
    }
    await _signOut();
  }

  /// Repeat check-in: answers are kept, so just go back to Progress, where
  /// it shows as not finished.
  Future<void> _leave() async {
    await _save();
    await _flush();
    if (_pending.isNotEmpty && mounted) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Some answers aren\'t saved yet'),
          content: const Text(
            'Check your connection and try again. If you leave now, your '
            'last answers won\'t be kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Leave anyway'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
      if (leave != true) {
        _flush();
        return;
      }
    }
    ref.read(activeAssessmentProvider.notifier).state = null;
    ref.invalidate(assessmentHistoryProvider);
    ref.read(progressOpensDevelopmentProvider.notifier).state = true;
    if (mounted) context.go(AppRoutes.progress);
  }

  Future<void> _signOut() async {
    await ref.read(authGatewayProvider).signOut();
    if (mounted) context.go(AppRoutes.signIn);
  }

  /// After the last question: Questionnaire complete, or the first gap.
  Future<void> _showComplete() async {
    final flow = _flow!;
    final missing = flow.firstIncompleteSlot;
    if (missing != null) {
      setState(() => flow.goToSlot(missing));
      await _save();
      return;
    }
    setState(() {
      _reviewing = false;
      _complete = true;
    });
  }

  /// Leaves review for the summary, when every question is still answered.
  void _backToSummary() {
    setState(() {
      _reviewing = false;
      _complete = true;
    });
    _save();
  }

  /// Opens domain [index] at its first question to check or change answers.
  /// Next carries on through the later domains; the last one, or Close,
  /// returns to the summary.
  void _review(int index) {
    final flow = _flow!;
    // Review answers asks for domain 0; a bank without it starts at the
    // first question instead.
    final slot = flow.firstSlotOfDomain(index) ?? (index == 0 ? 0 : null);
    if (slot == null) return;
    setState(() {
      flow.goToSlot(slot, firstStep: true);
      _complete = false;
      _reviewing = true;
    });
    _save();
  }

  Future<void> _finish() async {
    final flow = _flow!;
    final missing = flow.firstIncompleteSlot;
    if (missing != null) {
      // Never finish with a gap: take the parent to the first one.
      setState(() => flow.goToSlot(missing));
      await _save();
      return;
    }
    // Every answer must be on the server before the results step.
    await _flush();
    if (_pending.isNotEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Some answers aren\'t saved yet. Check your connection and '
              'try again.',
            ),
          ),
        );
      }
      return;
    }
    await _prepare();
  }

  /// Sends, scores and gets the suggestion (FT-039), then opens the
  /// results. Runs once at a time; Try again picks up from the failed step.
  /// Every step is safe to repeat on the server.
  Future<void> _prepare() async {
    if (_finishing) return;
    final flow = _flow!;
    final started = ref.read(activeAssessmentProvider);
    final assessmentId = _assessmentId;
    final repo = ref.read(assessmentRepositoryProvider);
    setState(() {
      _finishing = true;
      _prepFailed = false;
      _prep ??= PrepStep.send;
    });
    try {
      if (_prep == PrepStep.send) {
        if (started == null || assessmentId == null) {
          throw StateError('No check-in to submit');
        }
        // The server checks the check-in is complete and locks it (FT-029).
        await repo.submit(
          assessmentId: assessmentId,
          questionBankVersionId: flow.set.bankVersionId,
          scoringVersionId: started.scoringVersionId,
          answers: flow.answers,
        );
        if (!mounted) return;
        setState(() => _prep = PrepStep.score);
      }
      if (_prep == PrepStep.score) {
        // Scoring sets completed_at, which the onboarding guard waits for.
        await repo.score(assessmentId!);
        if (!mounted) return;
        setState(() => _prep = PrepStep.suggest);
      }
      // The results screen needs all eight results and the server's three
      // suggested focus areas (FT-033); check they're there before going.
      final results = await repo.latestResults();
      if (results == null || results.domains.length != 8) {
        throw StateError('Results are not ready');
      }
      ResultsSections.suggested(results.domains);
      final userId = ref.read(authGatewayProvider).currentUserId;
      if (userId != null) {
        ref.read(onboardingCompleteCacheProvider.notifier).invalidate(userId);
      }
      if (!mounted) return;
      ref.read(questionnaireNotifierProvider.notifier).resetQuestionnaire();
      context.go(
        widget.repeat
            ? AppRoutes.checkInResults
            : AppRoutes.onboardingPriorities,
      );
    } catch (e) {
      debugPrint('Preparing the results failed at $_prep: $e');
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _prepFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Back online: send what was kept on the device (Q-02).
    ref.listen(onlineProvider, (was, now) {
      if (was?.valueOrNull == false && now.valueOrNull == true) _flush();
    });
    final scheme = ref.watch(activeColorSchemeProvider);
    final flow = _flow;
    final child = ref.watch(childNotifierProvider);
    return Scaffold(
      backgroundColor: scheme.background,
      body: AuthBackground(
        child: SafeArea(
          child: _prep != null
              ? PopScope(
                  // Answers are locked; there's nothing to go back to.
                  canPop: false,
                  child: PreparingResults(
                    childName: child?.name,
                    step: _prep!,
                    failed: _prepFailed,
                    onRetry: _prepare,
                  ),
                )
              : flow != null && _welcome
              ? _WelcomeBack(
                  flow: flow,
                  parentName: ref
                      .read(authGatewayProvider)
                      .currentUserFirstName,
                  childName: child?.name,
                  gender: ChildGender.fromValue(child?.gender),
                  onContinue: () => setState(() => _welcome = false),
                  onNotNow: _close,
                  repeat: widget.repeat,
                )
              : flow != null && _paused
              ? _Paused(
                  flow: flow,
                  childName: child?.name,
                  onResume: () => setState(() => _paused = false),
                  onLeave: _close,
                  repeat: widget.repeat,
                )
              : flow != null && _complete
              ? _QuestionnaireComplete(
                  flow: flow,
                  childName: child?.name,
                  finishing: _finishing,
                  onReview: _review,
                  onSeeResults: _finish,
                )
              : flow != null
              ? _QuestionScreen(
                  flow: flow,
                  childName: child?.name,
                  childAge: child == null
                      ? null
                      : ChildAge.of(child.dateOfBirth, DateTime.now()),
                  gender: ChildGender.fromValue(child?.gender),
                  finishing: _finishing,
                  reviewing: _reviewing,
                  covered: _covered,
                  onClose: _reviewing && flow.isComplete
                      ? _backToSummary
                      : _pause,
                  onAnswer: _answer,
                  onBack: _back,
                  onNext: _next,
                  nudge: _nudge,
                  onBlockedNext: _blockedNext,
                  saveState: _saveState,
                  onRetrySave: _flush,
                )
              : _failed
              ? _LoadFailed(
                  onRetry: _load,
                  onClose: widget.repeat ? _leave : _signOut,
                )
              : const _QuestionSkeleton(),
        ),
      ),
    );
  }
}

class _LoadFailed extends ConsumerWidget {
  final VoidCallback onRetry;
  final VoidCallback onClose;
  const _LoadFailed({required this.onRetry, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.space5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "We couldn't load this question. Please try again.",
            textAlign: TextAlign.center,
            style: AppTypography.typeBody.copyWith(color: scheme.textPrimary),
          ),
          const SizedBox(height: AppSpacing.space4),
          AppButton.primary(label: 'Try again', onPressed: onRetry),
          const SizedBox(height: AppSpacing.space2),
          AppButton.tertiary(
            label: 'Sign out',
            expand: true,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _QuestionScreen extends ConsumerWidget {
  final QuestionnaireFlow flow;
  final String? childName;
  final ChildAge? childAge;
  final ChildGender? gender;
  final bool finishing;
  final bool reviewing;
  final bool covered;
  final VoidCallback onClose;
  final ValueChanged<int> onAnswer;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final bool nudge;
  final _SaveState saveState;
  final VoidCallback onRetrySave;
  final VoidCallback onBlockedNext;

  const _QuestionScreen({
    required this.flow,
    required this.childName,
    required this.childAge,
    required this.gender,
    required this.finishing,
    this.reviewing = false,
    this.covered = false,
    required this.onClose,
    required this.onAnswer,
    required this.onBack,
    required this.onNext,
    required this.nudge,
    required this.saveState,
    required this.onRetrySave,
    required this.onBlockedNext,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final caption = AppTypography.typeCaption.copyWith(
      color: scheme.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final progressLine = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Question ${flow.questionNumber} of ${flow.total}'),
          if (flow.isSimplerStep)
            TextSpan(
              text: ', simpler step',
              style: TextStyle(color: scheme.primary),
            ),
        ],
      ),
      style: caption,
    );
    final minutes = flow.minutesLeft;
    final nextLabel = reviewing && flow.isLastQuestion
        ? 'Back to summary'
        : flow.isLastQuestion
        ? 'Finish'
        : flow.isLastInDomain
        ? 'Next domain'
        : 'Next question';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: X, domain, save status, 8 segments, question count,
        // time left.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space4,
            AppSpacing.space2,
            AppSpacing.space4,
            0,
          ),
          child: Row(
            children: [
              SizedBox(
                width: _headerSide,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AppBackButton(
                    onPressed: finishing ? null : onClose,
                    icon: AppIcons.x,
                    underBlur: covered,
                    semanticLabel: reviewing && flow.isComplete
                        ? 'Back to summary'
                        : 'Take a break, your answers are kept',
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Column(
                    children: [
                      Text(
                        'DOMAIN ${flow.domainIndex + 1} OF '
                        '${QuestionnaireFlow.domains.length}',
                        textAlign: TextAlign.center,
                        style: AppTypography.typeOverline.copyWith(
                          color: scheme.textSecondary,
                        ),
                      ),
                      // One line at any text size: shrink rather than
                      // break the word.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          flow.domain.name,
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: AppTypography.typeCardTitle.copyWith(
                            color: scheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // As wide as the X's side, so the title stays centred.
              SizedBox(
                width: _headerSide,
                child: Padding(
                  // Lines up with the time left below.
                  padding: const EdgeInsets.only(right: AppSpacing.space1),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _SaveLabel(state: saveState, onRetry: onRetrySave),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space5,
            AppSpacing.space3,
            AppSpacing.space5,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DomainSegments(progress: flow.domainProgress),
              const SizedBox(height: AppSpacing.space2),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpacing.space3,
                children: [
                  progressLine,
                  if (saveState == _SaveState.failed && !ref.isOnline)
                    // The corner only has room for "Offline".
                    Text('Answers kept on this phone', style: caption)
                  else if (minutes > 0)
                    Text(
                      minutes == 1
                          ? 'About 1 minute left'
                          : 'About $minutes minutes left',
                      style: caption,
                    ),
                ],
              ),
            ],
          ),
        ),
        // The question scrolls; the header and the bottom bar never do,
        // so large text can't push progress or Next off screen.
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.space5,
              AppSpacing.space5,
              AppSpacing.space5,
              AppSpacing.space4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AgeLine(
                  band: _bandLabel(flow.set.ageMonths),
                  child: childName == null || childAge == null
                      ? null
                      : '$childName is ${childAge!.label}',
                ),
                const SizedBox(height: AppSpacing.space2),
                Text(
                  _fill(flow.question.prompt, childName, gender),
                  style: AppTypography.typeTitle.copyWith(
                    color: scheme.textPrimary,
                  ),
                ),
                if (flow.question.helperText case final helper?) ...[
                  const SizedBox(height: AppSpacing.space3),
                  // Helper note: a soft panel, no accent rule.
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.space4,
                      vertical: AppSpacing.space3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.textPrimary.withValues(
                        alpha: scheme.isDark ? 0.06 : 0.04,
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Text(
                      _fill(helper, childName, gender),
                      style: AppTypography.typeBody.copyWith(
                        color: scheme.textSecondary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.space5),
                for (final option in flow.set.answerOptions) ...[
                  _AnswerRow(
                    option: option,
                    description: _description(option.score),
                    selected: flow.selected == option.score,
                    onTap: finishing ? null : () => onAnswer(option.score),
                  ),
                  const SizedBox(height: AppSpacing.space3),
                ],
                if (flow.earlierSteps.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.space2),
                  Text(
                    flow.earlierSteps.length == 1
                        ? 'Earlier step'
                        : 'Earlier steps',
                    style: AppTypography.typeLabel.copyWith(
                      color: scheme.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.space2),
                  for (final step in flow.earlierSteps) ...[
                    _EarlierStep(
                      prompt: _fill(step.prompt, childName, gender),
                      answer: flow.set.answerOptions.firstWhere(
                        (o) => o.score == flow.answers[step.id],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.space3),
                  ],
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _showAnswerHelp(context, scheme),
                    icon: const Icon(AppIcons.question, size: 20),
                    label: Text(
                      'Not sure which to pick?',
                      style: AppTypography.typeLabel.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.primary,
                      minimumSize: const Size(44, 44),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (nudge && !flow.canGoNext)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.space5,
              AppSpacing.space2,
              AppSpacing.space5,
              0,
            ),
            child: Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(AppIcons.info, size: 20, color: scheme.primary),
                  const SizedBox(width: AppSpacing.space2),
                  Expanded(
                    child: Text(
                      'Pick an answer to continue',
                      style: AppTypography.typeLabel.copyWith(
                        color: scheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space4,
            AppSpacing.space2,
            AppSpacing.space5,
            AppSpacing.space3,
          ),
          child: Row(
            children: [
              AppBackButton(
                size: 52,
                onPressed: flow.canGoBack && !finishing ? onBack : null,
              ),
              const SizedBox(width: AppSpacing.space3),
              Expanded(
                // Pale until an answer is picked; a tap then says why
                // instead of doing nothing.
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: flow.canGoNext || finishing ? null : onBlockedNext,
                  // The pale button still claims taps, so let them through.
                  child: IgnorePointer(
                    ignoring: !flow.canGoNext && !finishing,
                    child: AppButton.primary(
                      label: nextLabel,
                      trailingIcon: AppIcons.arrowRight,
                      isLoading: finishing,
                      onPressed: flow.canGoNext && !finishing ? onNext : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Same width both sides so the domain stays centred.
  static const _headerSide = 80.0;

  /// "2 to 3" for the bank's age band.
  static String _bandLabel(int ageMonths) {
    final start = (ageMonths ~/ 12).clamp(1, 4);
    return '$start to ${start + 1}';
  }

  void _showAnswerHelp(BuildContext context, AppColorScheme scheme) {
    final name = childName ?? 'your child';
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Not sure which to pick?',
                style: AppTypography.typeSection.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.space2),
            Text(
              "Think about the last few weeks. Pick what you've seen $name "
              "do most often. There are no wrong answers, and you can "
              'change it later.',
              style: AppTypography.typeBody.copyWith(
                color: scheme.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.space4),
            for (final option in flow.set.answerOptions)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.space3),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${option.label}: ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: _description(option.score)),
                    ],
                  ),
                  style: AppTypography.typeBody.copyWith(
                    color: scheme.textPrimary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _description(int score) {
    final pronoun = switch (gender) {
      ChildGender.girl => 'her',
      ChildGender.boy => 'his',
      _ => 'their',
    };
    return switch (score) {
      0 =>
        flow.domain.code == 'communication'
            ? "You haven't heard this yet"
            : "You haven't seen this yet",
      1 => 'Now and then, or with a little help',
      _ => 'Most days, on $pronoun own',
    };
  }
}

/// One segment per domain; each fills as its questions are answered.
class _DomainSegments extends ConsumerWidget {
  final List<double> progress;
  const _DomainSegments({required this.progress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < progress.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: ClipRRect(
                borderRadius: AppRadius.pillRadius,
                child: SizedBox(
                  height: 4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: scheme.border),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: progress[i],
                        child: ColoredBox(color: scheme.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AnswerRow extends ConsumerWidget {
  final AnswerOption option;
  final String description;
  final bool selected;
  final VoidCallback? onTap;

  const _AnswerRow({
    required this.option,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final fg = selected ? scheme.onPrimary : scheme.textPrimary;
    final filled = switch (option.score) {
      0 => 0,
      1 => 2,
      _ => 3,
    };
    final dotFill = selected
        ? scheme.onPrimary
        : scheme.textSecondary.withValues(alpha: 0.55);
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.space4,
        vertical: AppSpacing.space4,
      ),
      child: Row(
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 11,
              height: 11,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < filled ? dotFill : null,
                border: i < filled
                    ? null
                    : Border.all(color: dotFill, width: 1.2),
              ),
            ),
          const SizedBox(width: AppSpacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  option.label,
                  style: AppTypography.typeAnswer.copyWith(color: fg),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: AppTypography.typeLabel.copyWith(
                    color: selected
                        ? scheme.onPrimary.withValues(alpha: 0.9)
                        : scheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (selected) ...[
            const SizedBox(width: AppSpacing.space2),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.onPrimary,
              ),
              child: Icon(AppIcons.check, size: 18, color: scheme.primary),
            ),
          ],
        ],
      ),
    );
    const radius = BorderRadius.all(Radius.circular(AppRadius.lg + 4));
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '${option.label}. $description',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          child: selected
              ? RaisedSurface(
                  key: const ValueKey('on'),
                  borderRadius: radius,
                  child: content,
                )
              : DecoratedBox(
                  key: const ValueKey('off'),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: radius,
                    border: Border.all(color: scheme.hairline),
                  ),
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// "For ages 2 to 3", with "Maya is 2 years, 8 months" under it.
class _AgeLine extends ConsumerWidget {
  final String band;
  final String? child;
  const _AgeLine({required this.band, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final style = AppTypography.typeLabel.copyWith(color: scheme.textSecondary);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1, right: AppSpacing.space2),
          child: Icon(AppIcons.user, size: 18, color: scheme.textSecondary),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'For ages '),
                TextSpan(
                  text: band,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: scheme.textPrimary,
                  ),
                ),
                if (child != null) TextSpan(text: '\n$child'),
              ],
            ),
            style: style,
          ),
        ),
      ],
    );
  }
}

/// The bank's prompt or helper note with the child's name and pronouns.
String _fill(String text, String? name, ChildGender? gender) =>
    fillForChild(text, name, gender);

enum _SaveState { none, saving, saved, failed }

/// Top right of the header (Frontend Spec v3): "Saved" only once the server has
/// confirmed every answer, "Not saved" with a retry when it couldn't.
/// Nothing while an answer is on its way, so it never claims too early.
class _SaveLabel extends ConsumerWidget {
  final _SaveState state;
  final VoidCallback onRetry;

  const _SaveLabel({required this.state, required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final style = AppTypography.typeCaption.copyWith(
      color: scheme.textSecondary,
    );
    Widget label(IconData icon, String text, Color color) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 4),
          Text(text, style: style.copyWith(color: color)),
        ],
      ),
    );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: switch (state) {
        _SaveState.saved => Semantics(
          key: const ValueKey('saved'),
          liveRegion: true,
          label: 'Answers saved',
          excludeSemantics: true,
          child: label(AppIcons.cloudCheck, 'Saved', scheme.textSecondary),
        ),
        _SaveState.failed when !ref.isOnline => Semantics(
          key: const ValueKey('offline'),
          liveRegion: true,
          button: true,
          label: ErrorCatalogue.q02.message,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRetry,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: 1,
                heightFactor: 1,
                child: label(
                  AppIcons.cloudSlash,
                  'Offline',
                  scheme.textSecondary,
                ),
              ),
            ),
          ),
        ),
        _SaveState.failed => Semantics(
          key: const ValueKey('failed'),
          liveRegion: true,
          button: true,
          label: 'Not saved. Tap to try again',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRetry,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: 1,
                heightFactor: 1,
                child: label(
                  AppIcons.cloudSlash,
                  'Retry',
                  AppColors.statusFor(
                    AppColors.error,
                    isDark: Theme.of(context).brightness == Brightness.dark,
                  ),
                ),
              ),
            ),
          ),
        ),
        _ => const SizedBox.shrink(key: ValueKey('none')),
      },
    );
  }
}

/// A step answered before this simpler one (FT-027): shown under the
/// answers in a dashed, locked card so the parent sees how they got here.
/// Back is the way to change it.
class _EarlierStep extends ConsumerWidget {
  final String prompt;
  final AnswerOption answer;

  const _EarlierStep({required this.prompt, required this.answer});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    // Large text: the answer goes under the question so the question
    // keeps the width it needs.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final answerChip = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          // ○○○, ●●○ or ●●●, as on the answer rows.
          '${'●' * const [0, 2, 3][answer.score]}'
          '${'○' * (3 - const [0, 2, 3][answer.score])} ',
          style: AppTypography.typeLabel.copyWith(
            color: scheme.textSecondary,
            letterSpacing: 1,
          ),
        ),
        Text(
          answer.label,
          style: AppTypography.typeLabel.copyWith(
            color: scheme.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    final question = Text(
      prompt,
      style: AppTypography.typeLabel.copyWith(color: scheme.textPrimary),
    );
    return Semantics(
      label: 'Earlier step, locked. $prompt Answered ${answer.label}.',
      excludeSemantics: true,
      child: CustomPaint(
        painter: _DashedBorder(
          color: scheme.textPrimary.withValues(
            alpha: scheme.isDark ? 0.2 : 0.16,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.space4),
          child: Row(
            children: [
              Icon(AppIcons.lock, size: 20, color: scheme.textSecondary),
              const SizedBox(width: AppSpacing.space3),
              Expanded(
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          question,
                          const SizedBox(height: AppSpacing.space2),
                          answerChip,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: question),
                          const SizedBox(width: AppSpacing.space3),
                          answerChip,
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  final Color color;
  const _DashedBorder({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(AppRadius.lg + 4),
        ),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// Taking a break mid-questionnaire: answers are already kept, so the
/// parent can resume here or leave and pick up at the same question.
class _Paused extends ConsumerWidget {
  final QuestionnaireFlow flow;
  final String? childName;
  final VoidCallback onResume;
  final VoidCallback onLeave;

  /// A check-in after the first goes back to Progress instead of signing out.
  final bool repeat;

  const _Paused({
    required this.flow,
    required this.childName,
    required this.onResume,
    required this.onLeave,
    required this.repeat,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = childName?.trim();
    final possessive = name != null && name.isNotEmpty
        ? "$name's"
        : "Your child's";
    final minutes = flow.minutesLeft;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onResume();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.space5,
                AppSpacing.space6,
                AppSpacing.space5,
                AppSpacing.space4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Icon(
                      AppIcons.pauseFill,
                      size: 40,
                      color: scheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.space5),
                  Semantics(
                    header: true,
                    child: Text(
                      'Taking a break',
                      textAlign: TextAlign.center,
                      style: AppTypography.typeTitle.copyWith(
                        color: scheme.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.space2),
                  Text(
                    '$possessive answers are saved. Pick up at question '
                    '${flow.questionNumber} whenever you\'re ready.',
                    textAlign: TextAlign.center,
                    style: AppTypography.typeBody.copyWith(
                      color: scheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.space4),
                  Text(
                    '${flow.answeredCount} of ${flow.total} answered'
                    '${minutes > 0 ? ', about $minutes min left' : ''}',
                    textAlign: TextAlign.center,
                    style: AppTypography.typeLabel.copyWith(
                      color: scheme.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.space5,
              AppSpacing.space3,
              AppSpacing.space5,
              0,
            ),
            child: AppButton.primary(
              label: 'Resume',
              trailingIcon: AppIcons.playFill,
              onPressed: onResume,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.space5,
              AppSpacing.space2,
              AppSpacing.space5,
              AppSpacing.space3,
            ),
            child: AppButton.tertiary(
              label: repeat ? 'Leave for now' : 'Save and sign out',
              expand: true,
              onPressed: onLeave,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Welcome back" (FT-067, V2 deck slide 3): shown when the app opens on a
/// check-in that already has answers. Progress counts questions, never the
/// simpler steps, and Continue lands on the saved question. Not now leaves
/// the same way as the break screen.
class _WelcomeBack extends ConsumerWidget {
  final QuestionnaireFlow flow;
  final String? parentName;
  final String? childName;
  final ChildGender? gender;
  final VoidCallback onContinue;
  final VoidCallback onNotNow;

  /// A check-in after the first: the plan and dashboard are already open.
  final bool repeat;

  const _WelcomeBack({
    required this.flow,
    required this.parentName,
    required this.childName,
    required this.gender,
    required this.onContinue,
    required this.onNotNow,
    this.repeat = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = childName?.trim();
    final hasName = name != null && name.isNotEmpty;
    final possessive = hasName ? "$name's" : "Your child's";
    final pronoun = switch (gender) {
      ChildGender.girl => 'Her',
      ChildGender.boy => 'His',
      _ => 'Their',
    };
    final minutes = flow.minutesLeft;
    final greeting = parentName == null || parentName!.isEmpty
        ? 'Welcome back'
        : 'Welcome back, $parentName';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.space5,
              AppSpacing.space6,
              AppSpacing.space5,
              AppSpacing.space4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpacing.space6),
                // Same logo as the sign-in screen.
                const Center(child: BrandLockup.compact()),
                const SizedBox(height: AppSpacing.space8),
                Semantics(
                  header: true,
                  child: Text(
                    greeting,
                    textAlign: TextAlign.center,
                    style: AppTypography.typeTitle.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space2),
                Text(
                  '$possessive questionnaire is saved right where you left it.',
                  textAlign: TextAlign.center,
                  style: AppTypography.typeBody.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.space5),
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(color: scheme.hairline),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.space4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.space3,
                          runSpacing: AppSpacing.space1,
                          children: [
                            Text(
                              '${flow.answeredCount} of ${flow.total} answered',
                              style: AppTypography.typeCardTitle.copyWith(
                                color: scheme.textPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (minutes > 0)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    AppIcons.clock,
                                    size: 16,
                                    color: scheme.textSecondary,
                                  ),
                                  const SizedBox(width: AppSpacing.space1),
                                  Text(
                                    'About $minutes min left',
                                    style: AppTypography.typeLabel.copyWith(
                                      color: scheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.space3),
                        _DomainSegments(progress: flow.domainProgress),
                        const SizedBox(height: AppSpacing.space4),
                        Divider(height: 1, color: scheme.hairline),
                        const SizedBox(height: AppSpacing.space4),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'Next up: ',
                                style: TextStyle(color: scheme.textSecondary),
                              ),
                              TextSpan(
                                text: flow.domain.name,
                                style: TextStyle(color: scheme.textPrimary),
                              ),
                            ],
                          ),
                          style: AppTypography.typeLabel.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.space1),
                        Text(
                          _fill(flow.question.prompt, childName, gender),
                          style: AppTypography.typeCardTitle.copyWith(
                            color: scheme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space4),
                Text(
                  repeat
                      ? 'Earlier results stay as they were until this one '
                            'is finished.'
                      : '$pronoun plan and dashboard open once the '
                            'questionnaire and focus areas are done.',
                  textAlign: TextAlign.center,
                  style: AppTypography.typeLabel.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space5,
            AppSpacing.space2,
            AppSpacing.space5,
            0,
          ),
          child: AppButton.primary(
            label: 'Continue questionnaire',
            trailingIcon: AppIcons.arrowRight,
            onPressed: onContinue,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space5,
            AppSpacing.space2,
            AppSpacing.space5,
            AppSpacing.space3,
          ),
          child: AppButton.tertiary(
            label: 'Not now',
            expand: true,
            onPressed: onNotNow,
          ),
        ),
      ],
    );
  }
}

/// Questionnaire complete (FT-028, V2 deck slide 4): every domain with its
/// count, each opening a review, and See results. Answers lock once the
/// results are shown.
class _QuestionnaireComplete extends ConsumerWidget {
  final QuestionnaireFlow flow;
  final String? childName;
  final bool finishing;
  final ValueChanged<int> onReview;
  final VoidCallback onSeeResults;

  const _QuestionnaireComplete({
    required this.flow,
    required this.childName,
    required this.finishing,
    required this.onReview,
    required this.onSeeResults,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final name = childName?.trim();
    final hasName = name != null && name.isNotEmpty;
    final counts = flow.domainCounts;
    final domainCount = counts.where((c) => c.total > 0).length;
    final rows = <Widget>[];
    for (var i = 0; i < counts.length; i++) {
      if (counts[i].total == 0) continue;
      if (rows.isNotEmpty) rows.add(Divider(height: 1, color: scheme.hairline));
      rows.add(
        _DomainReviewRow(
          name: QuestionnaireFlow.domains[i].name,
          done: counts[i].done,
          total: counts[i].total,
          onTap: finishing ? null : () => onReview(i),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.space5,
              AppSpacing.space4,
              AppSpacing.space5,
              AppSpacing.space3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: RaisedSurface(
                      child: Icon(
                        AppIcons.check,
                        size: 28,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space4),
                // Shrink rather than break "Questionnaire" at large text.
                Semantics(
                  header: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Questionnaire complete',
                      maxLines: 1,
                      style: AppTypography.typeTitle.copyWith(
                        color: scheme.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space2),
                Text(
                  'Thank you. You answered all ${flow.questionsAsked} questions about '
                  '${hasName ? name : 'your child'} across the '
                  '$domainCount ${domainCount == 1 ? 'domain' : 'domains'}.',
                  style: AppTypography.typeBody.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.space4),
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(color: scheme.hairline),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: rows,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.space3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        AppIcons.lock,
                        size: 18,
                        color: scheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.space2),
                    Expanded(
                      child: Text(
                        'Once you see results, these answers are locked. You '
                        'can take a new questionnaire any time.',
                        style: AppTypography.typeLabel.copyWith(
                          color: scheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space5,
            AppSpacing.space2,
            AppSpacing.space5,
            0,
          ),
          child: AppButton.primary(
            label: hasName ? "See $name's results" : 'See results',
            trailingIcon: AppIcons.arrowRight,
            isLoading: finishing,
            onPressed: flow.isComplete && !finishing ? onSeeResults : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.space5,
            AppSpacing.space2,
            AppSpacing.space5,
            AppSpacing.space3,
          ),
          child: AppButton.secondary(
            label: 'Review answers',
            onPressed: finishing ? null : () => onReview(0),
          ),
        ),
      ],
    );
  }
}

class _DomainReviewRow extends ConsumerWidget {
  final String name;
  final int done;
  final int total;
  final VoidCallback? onTap;

  const _DomainReviewRow({
    required this.name,
    required this.done,
    required this.total,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Semantics(
      button: true,
      label: '$name, $done of $total answered. Review',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.space4,
              vertical: AppSpacing.space2,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: AppTypography.typeBody.copyWith(
                      color: scheme.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.space2),
                if (done == total)
                  Icon(AppIcons.check, size: 18, color: scheme.primary),
                const SizedBox(width: AppSpacing.space1),
                Text(
                  '$done of $total',
                  style: AppTypography.typeLabel.copyWith(
                    color: scheme.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: AppSpacing.space2),
                Icon(
                  AppIcons.caretRight,
                  size: 20,
                  color: scheme.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Questionnaire loading: progress, the question, then the answer rows.
class _QuestionSkeleton extends StatelessWidget {
  const _QuestionSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading questions',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSkeleton(height: 6, borderRadius: AppRadius.pillRadius),
            const SizedBox(height: 28),
            const AppSkeleton(width: 120, height: 12),
            const SizedBox(height: 14),
            const AppSkeletonLines(lines: 2, height: 22, gap: 10),
            const SizedBox(height: 32),
            for (var i = 0; i < 4; i++) ...[
              const AppSkeleton(height: 58, borderRadius: AppRadius.lgRadius),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
