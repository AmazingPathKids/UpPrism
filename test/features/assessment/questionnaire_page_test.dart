// FT-025: answer selection and saving as the parent taps.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:upprism/core/network/connectivity.dart';
import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/features/assessment/data/assessment_repository.dart';
import 'package:upprism/features/assessment/data/eligible_questions.dart';
import 'package:upprism/features/assessment/data/questionnaire_draft_store.dart';
import 'package:upprism/features/assessment/presentation/pages/questionnaire_page.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/onboarding/domain/models/child_model.dart';
import 'package:upprism/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:upprism/core/theme/app_icons.dart';
import 'package:upprism/core/widgets/brand/brand_lockup.dart';
import 'package:upprism/core/widgets/buttons/app_back_button.dart';

import '../auth/fake_auth_gateway.dart';
import '../../helpers/a11y.dart';

class _Saved {
  final String assessmentId;
  final String questionId;
  final int score;
  _Saved(this.assessmentId, this.questionId, this.score);
  @override
  String toString() => '$questionId=$score';
}

class _FakeAssessments implements AssessmentRepository {
  @override
  Future<List<String>> savePriorities({
    required String assessmentId,
    required List<String> domains,
  }) async => domains;

  final saved = <_Saved>[];
  Map<String, int> server = {};
  bool offline = false;

  @override
  Future<StartedAssessment> start(String childId) => throw UnimplementedError();

  @override
  Future<DateTime> saveResponse({
    required String assessmentId,
    required String questionId,
    required int score,
  }) async {
    if (offline) throw Exception('offline');
    saved.add(_Saved(assessmentId, questionId, score));
    return DateTime(2026);
  }

  @override
  Future<Map<String, int>> responses(String assessmentId) async => server;

  final submitted = <String>[];
  bool submitFails = false;

  /// Holds submit open until completed, to see the preparing screen.
  Completer<void>? submitGate;

  @override
  Future<SubmittedAssessment> submit({
    required String assessmentId,
    required String questionBankVersionId,
    required String scoringVersionId,
    required Map<String, int> answers,
  }) async {
    await submitGate?.future;
    if (submitFails) throw Exception('rejected');
    final sorted = answers.entries.map((e) => '${e.key}=${e.value}').toList()
      ..sort();
    submitted.add(
      '$assessmentId $questionBankVersionId $scoringVersionId '
      '${sorted.join(',')}',
    );
    return SubmittedAssessment(
      id: assessmentId,
      status: 'submitted',
      submittedAt: DateTime(2026),
    );
  }

  final scored = <String>[];
  bool scoreFails = false;

  @override
  Future<List<DomainResult>> score(String assessmentId) async {
    scored.add(assessmentId);
    if (scoreFails) throw Exception('offline');
    return [];
  }

  /// The eight results with the server's suggestion (FT-033).
  int resultsRead = 0;

  @override
  Future<AssessmentResults?> latestResults() async {
    resultsRead++;
    const codes = [
      'fine_motor',
      'gross_motor',
      'daily_living',
      'sensory',
      'attention_play',
      'cognitive',
      'social_emotional',
      'communication',
    ];
    return AssessmentResults(
      assessmentId: 'draft-1',
      childId: 'child-1',
      childName: 'Maya',
      submittedAt: DateTime(2026),
      domains: [
        for (var i = 0; i < codes.length; i++)
          DomainResult(
            domainCode: codes[i],
            rawScore: i.toDouble(),
            maxScore: 10,
            percentage: i * 10,
            displayLevel: 'Building',
            explanation: '',
            section: i < 3 ? 'focus' : 'still_building',
            focusRank: i < 3 ? i + 1 : null,
          ),
      ],
    );
  }
}

class _FakeBank implements QuestionBankRepository {
  final List<Map<String, dynamic>>? rows;
  _FakeBank([this.rows]);

  @override
  Future<EligibleQuestionSet> eligibleQuestions(
    String childId, {
    String? assessmentId,
  }) async => EligibleQuestionSet.fromRows(
    rows ??
        [
          for (final (i, key) in ['fm1', 'fm2'].indexed)
            {
              'question_bank_version_id': 'v2',
              'age_months': 30,
              'question_id': 'id-$key',
              'question_key': key,
              'domain_code': 'fine_motor',
              'domain_position': 1,
              'slot_key': 'fm.$i',
              'fallback_level': 0,
              'sort_order': i + 1,
              'prompt': 'Does {name} stack blocks $i?',
              'helper_text': 'Like a small tower.',
              'fallback_question_id': null,
              'fallback_trigger_score': null,
              'answer_options': [
                {'score': 0, 'label': 'Not yet'},
                {'score': 1, 'label': 'Sometimes'},
                {'score': 2, 'label': 'Consistently'},
              ],
            },
        ],
  );
}

void main() {
  late _FakeAssessments assessments;

  Future<void> open(
    WidgetTester tester, {
    Map<String, int> server = const {},
    bool offline = false,
    List<Map<String, dynamic>>? rows,
    String? parentName = 'Priya',
    Stream<bool>? online,
  }) async {
    SharedPreferences.setMockInitialValues({
      'assessmentIntroStarted:child-1': true,
    });
    assessments = _FakeAssessments()
      ..server = server
      ..offline = offline;
    final container = ProviderContainer(
      overrides: [
        assessmentRepositoryProvider.overrideWithValue(assessments),
        questionBankRepositoryProvider.overrideWithValue(_FakeBank(rows)),
        authGatewayProvider.overrideWithValue(
          FakeAuthGateway()..firstName = parentName,
        ),
        if (online != null) onlineProvider.overrideWith((ref) => online),
      ],
    );
    addTearDown(container.dispose);
    final now = DateTime.now();
    container
        .read(childNotifierProvider.notifier)
        .setChild(
          ChildModel(
            id: 'child-1',
            parentId: 'parent-1',
            name: 'Maya',
            dateOfBirth: DateTime(now.year - 2, now.month - 6, 1),
            gender: 'girl',
            ageGroup: '2-3',
            createdAt: now,
            updatedAt: now,
          ),
        );
    container.read(activeAssessmentProvider.notifier).state = StartedAssessment(
      id: 'draft-1',
      questionBankVersionId: 'v2',
      scoringVersionId: 'scoring-v1',
      childAgeMonths: 30,
      startedAt: now,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          // The system sheet on Android is a material_ui one.
          localizationsDelegates: ui_kit.GlobalMaterialLocalizations.delegates,
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const QuestionnairePage()),
              GoRoute(
                path: AppRoutes.onboardingPriorities,
                builder: (_, _) => const Text('Results screen'),
              ),
              GoRoute(
                path: AppRoutes.signIn,
                builder: (_, _) => const Text('Sign in screen'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('FT-059 a11y probe', (tester) async {
    mockDeviceStorage();
    await open(tester);
    await tester.pumpAndSettle();
    await expectAccessible(tester);
  });
  testWidgets('"Not sure which to pick?" explains the answers', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('Not sure which to pick?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not sure which to pick?'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Think about the last few weeks'),
      findsOneWidget,
    );
    expect(find.textContaining('Consistently: '), findsOneWidget);
  });

  testWidgets('Next with no answer says why and moves nowhere', (tester) async {
    await open(tester);
    expect(find.text('Does Maya stack blocks 0?'), findsOneWidget);
    expect(find.text('Pick an answer to continue'), findsNothing);

    await tester.tap(find.text('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('Pick an answer to continue'), findsOneWidget);
    expect(find.text('Question 1 of 2'), findsOneWidget);

    await tester.tap(find.text('Sometimes'));
    await tester.pumpAndSettle();
    expect(find.text('Pick an answer to continue'), findsNothing);
  });

  testWidgets('each tap saves; one answer selected at a time', (tester) async {
    await open(tester);

    await tester.tap(find.text('Sometimes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Consistently'));
    await tester.pumpAndSettle();

    expect(assessments.saved.map((s) => '$s'), ['id-fm1=1', 'id-fm1=2']);
    expect(assessments.saved.every((s) => s.assessmentId == 'draft-1'), isTrue);
    final selected = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.selected == true)
        .toList();
    expect(selected, hasLength(1));
    expect(selected.single.properties.label, startsWith('Consistently'));

    await tester.tap(find.text('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('Question 2 of 2'), findsOneWidget);
  });
  testWidgets('resumes at the first question the server has no answer for', (
    tester,
  ) async {
    await open(tester, server: {'id-fm1': 2});
    await tester.tap(find.text('Continue questionnaire'));
    await tester.pumpAndSettle();
    expect(find.text('Question 2 of 2'), findsOneWidget);
    await tester.tap(find.byIcon(AppIcons.arrowLeft));
    await tester.pumpAndSettle();
    expect(find.text('Question 1 of 2'), findsOneWidget);
    final selected = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.selected == true);
    expect(selected.single.properties.label, startsWith('Consistently'));
  });

  testWidgets('the X takes a break, and Resume goes back', (tester) async {
    await open(tester);
    await tester.tap(find.text('Sometimes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.x));
    await tester.pumpAndSettle();
    expect(find.text('Taking a break'), findsOneWidget);
    expect(find.textContaining('Pick up at question 1'), findsOneWidget);

    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('Taking a break'), findsNothing);
    expect(find.text('Question 1 of 2'), findsOneWidget);
  });

  testWidgets('signing out from the break screen keeps the answers', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Sometimes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.x));
    await tester.pumpAndSettle();
    expect(find.text('Sign in screen'), findsNothing);

    await tester.tap(find.text('Save and sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in screen'), findsOneWidget);
    expect(assessments.saved.join(','), 'id-fm1=1');

    // Signing back in opens Welcome back with that answer.
    await tester.pumpWidget(const SizedBox());
    await open(tester, server: {'id-fm1': 1});
    expect(find.text('Continue questionnaire'), findsOneWidget);
    expect(find.text('1 of 2 answered'), findsOneWidget);
    expect(find.byType(BrandLockup), findsOneWidget);
  });

  testWidgets('Saved only after the server confirms; Retry when it fails', (
    tester,
  ) async {
    await open(tester, offline: true);
    expect(find.text('Saved'), findsNothing);

    await tester.tap(find.text('Sometimes'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(assessments.saved, isEmpty);

    // Moving on is never blocked by a failed save.
    await tester.tap(find.text('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('Question 2 of 2'), findsOneWidget);

    assessments.offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(assessments.saved.map((s) => '$s'), ['id-fm1=1']);
    // In the top right corner, level with the X.
    expect(
      tester.getCenter(find.text('Saved')).dy,
      moreOrLessEquals(
        tester.getCenter(find.byIcon(AppIcons.x)).dy,
        epsilon: 2,
      ),
    );
  });
  testWidgets('offline keeps answers on the phone and sends on reconnect', (
    tester,
  ) async {
    final online = StreamController<bool>.broadcast();
    addTearDown(online.close);
    await open(tester, offline: true, online: online.stream);
    online.add(false);
    await tester.pump();

    await tester.tap(find.text('Sometimes'));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Answers kept on this phone'), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
    expect(assessments.saved, isEmpty);

    assessments.offline = false;
    online.add(true);
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(assessments.saved.map((s) => '$s'), ['id-fm1=1']);
    // In the top right corner, level with the X.
    expect(
      tester.getCenter(find.text('Saved')).dy,
      moreOrLessEquals(
        tester.getCenter(find.byIcon(AppIcons.x)).dy,
        epsilon: 2,
      ),
    );
  });

  test('sign-out cleanup drops every draft and nothing else', () async {
    SharedPreferences.setMockInitialValues({
      'questionnaireFlow:a': '{}',
      'questionnaireFlow:b': '{}',
      'themeMode': 'dark',
    });
    await QuestionnaireDraftStore.clearAll();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'themeMode'});
  });
  Map<String, dynamic> row(
    String key,
    String domain,
    int position, {
    int level = 0,
    String? fallback,
  }) => {
    'question_bank_version_id': 'v2',
    'age_months': 30,
    'question_id': 'id-$key',
    'question_key': key,
    'domain_code': domain,
    'domain_position': position,
    'slot_key': '$domain.1',
    'fallback_level': level,
    'sort_order': 1,
    'prompt': 'Does {name} $key?',
    'helper_text': null,
    'fallback_question_id': fallback == null ? null : 'id-$fallback',
    'fallback_trigger_score': fallback == null ? null : 0,
    'answer_options': [
      {'score': 0, 'label': 'Not yet'},
      {'score': 1, 'label': 'Sometimes'},
      {'score': 2, 'label': 'Consistently'},
    ],
  };

  final chain = [
    row('share', 'social_emotional', 7),
    row('phrases', 'communication', 8, fallback: 'words'),
    row('words', 'communication', 8, level: 1),
  ];

  testWidgets('explains simpler steps before Communication', (tester) async {
    await open(tester, rows: chain);
    await tester.tap(find.text('Consistently'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next domain'));
    await tester.pumpAndSettle();

    expect(
      find.text('Communication works a little differently'),
      findsOneWidget,
    );
    expect(find.textContaining('find where Maya is'), findsOneWidget);
    // The system glass button steps aside while the page is blurred.
    AppBackButton x() => tester.widget<AppBackButton>(
      find.ancestor(
        of: find.byIcon(AppIcons.x),
        matching: find.byType(AppBackButton),
      ),
    );
    expect(x().underBlur, isTrue);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(x().underBlur, isFalse);

    expect(find.text('Communication works a little differently'), findsNothing);
    expect(find.text('Does Maya phrases?'), findsOneWidget);
    expect(find.text("You haven't heard this yet"), findsOneWidget);
  });

  testWidgets('Take a break before Communication opens the break screen', (
    tester,
  ) async {
    await open(tester, rows: chain);
    await tester.tap(find.text('Consistently'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next domain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a break'));
    await tester.pumpAndSettle();
    expect(find.text('Taking a break'), findsOneWidget);
    expect(find.text('Sign in screen'), findsNothing);
  });

  testWidgets('a simpler step keeps the earlier answer locked below', (
    tester,
  ) async {
    await open(tester, rows: chain, server: {'id-share': 2});
    await tester.tap(find.text('Continue questionnaire'));
    await tester.pumpAndSettle();
    expect(find.text('Does Maya phrases?'), findsOneWidget);
    await tester.tap(find.text('Not yet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next question'));
    await tester.pumpAndSettle();

    expect(find.text('Does Maya words?'), findsOneWidget);
    expect(
      find.textContaining('Question 2 of 2, simpler step', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Earlier step'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Earlier step, locked. Does Maya phrases? Answered Not yet.',
      ),
      findsOneWidget,
    );
  });

  group('Welcome back (FT-067)', () {
    testWidgets(
      'greets a returning parent with progress and the next question',
      (tester) async {
        await open(tester, server: {'id-fm1': 2});
        expect(find.text('Welcome back, Priya'), findsOneWidget);
        expect(
          find.text("Maya's questionnaire is saved right where you left it."),
          findsOneWidget,
        );
        expect(find.text('1 of 2 answered'), findsOneWidget);
        expect(
          find.textContaining('Next up: ', findRichText: true),
          findsOneWidget,
        );
        expect(find.textContaining('Her plan and dashboard'), findsOneWidget);

        await tester.tap(find.text('Continue questionnaire'));
        await tester.pumpAndSettle();
        expect(find.text('Welcome back, Priya'), findsNothing);
        expect(find.text('Question 2 of 2'), findsOneWidget);
      },
    );

    testWidgets('a simpler step answered still counts one question', (
      tester,
    ) async {
      await open(tester, rows: chain, server: {'id-share': 2, 'id-phrases': 0});
      expect(find.text('1 of 2 answered'), findsOneWidget);
      expect(find.text('Does Maya words?'), findsOneWidget);
    });

    testWidgets('no name on the account: plain greeting', (tester) async {
      await open(tester, server: {'id-fm1': 2}, parentName: null);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('not shown on a fresh check-in', (tester) async {
      await open(tester);
      expect(find.textContaining('Welcome back'), findsNothing);
      expect(find.text('Question 1 of 2'), findsOneWidget);
    });
  });

  group('Questionnaire complete (FT-028)', () {
    Future<void> answerAll(WidgetTester tester) async {
      await tester.tap(find.text('Consistently'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sometimes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
    }

    testWidgets('the last answer opens it with each domain counted', (
      tester,
    ) async {
      await open(tester);
      await answerAll(tester);

      expect(find.text('Questionnaire complete'), findsOneWidget);
      expect(
        find.text(
          'Thank you. You answered all 2 questions about Maya '
          'across the 1 domain.',
        ),
        findsOneWidget,
      );
      expect(find.text('Fine Motor'), findsOneWidget);
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.textContaining('these answers are locked'), findsOneWidget);
      expect(find.text("See Maya's results"), findsOneWidget);
      expect(find.text('Review answers'), findsOneWidget);
    });

    testWidgets('a domain opens at its first question and leads back', (
      tester,
    ) async {
      await open(tester);
      await answerAll(tester);

      await tester.tap(find.text('Fine Motor'));
      await tester.pumpAndSettle();
      expect(find.text('Question 1 of 2'), findsOneWidget);
      await tester.tap(find.text('Not yet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Question 2 of 2'), findsOneWidget);

      await tester.tap(find.text('Back to summary'));
      await tester.pumpAndSettle();
      expect(find.text('Questionnaire complete'), findsOneWidget);
      expect(assessments.saved.map((s) => '$s'), [
        'id-fm1=2',
        'id-fm2=1',
        'id-fm1=0',
      ]);
    });

    testWidgets('review carries on through the later domains', (tester) async {
      await open(tester, rows: chain, server: {'id-share': 2, 'id-phrases': 2});
      await tester.tap(find.text('Review answers'));
      await tester.pumpAndSettle();
      expect(find.text('Social & Emotional'), findsOneWidget);
      // Not back to the summary after the first domain.
      expect(find.text('Back to summary'), findsNothing);
      await tester.tap(find.text('Next domain'));
      await tester.pumpAndSettle();
      expect(find.text('Does Maya phrases?'), findsOneWidget);
      expect(find.text('Back to summary'), findsOneWidget);

      // Close mid-review goes back to the summary too.
      await tester.tap(find.bySemanticsLabel('Back to summary').first);
      await tester.pumpAndSettle();
      expect(find.text('Questionnaire complete'), findsOneWidget);
    });

    testWidgets('simpler steps count in the summary', (tester) async {
      await open(
        tester,
        rows: chain,
        server: {'id-share': 2, 'id-phrases': 0, 'id-words': 1},
      );
      expect(find.text('Questionnaire complete'), findsOneWidget);
      expect(
        find.textContaining('You answered all 3 questions'),
        findsOneWidget,
      );
      expect(find.text('2 of 2'), findsOneWidget); // Communication
      expect(find.text('1 of 1'), findsOneWidget); // Social & Emotional
    });

    testWidgets('changing an answer to Not yet asks the simpler step first', (
      tester,
    ) async {
      await open(tester, rows: chain, server: {'id-share': 2, 'id-phrases': 2});
      expect(find.text('Questionnaire complete'), findsOneWidget);
      await tester.tap(find.text('Communication'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not yet'));
      await tester.pumpAndSettle();
      expect(find.text('Back to summary'), findsNothing);
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
      expect(find.text('Does Maya words?'), findsOneWidget);
      expect(
        find.text('Communication works a little differently'),
        findsNothing,
      );
    });

    testWidgets('opening a finished check-in shows it, not Welcome back', (
      tester,
    ) async {
      await open(tester, server: {'id-fm1': 2, 'id-fm2': 2});
      expect(find.textContaining('Welcome back'), findsNothing);
      expect(find.text('Questionnaire complete'), findsOneWidget);
      await tester.tap(find.text('Review answers'));
      await tester.pumpAndSettle();
      expect(find.text('Question 1 of 2'), findsOneWidget);
    });

    testWidgets('See results sends, scores, checks the suggestion, opens '
        'the results', (tester) async {
      await open(tester, server: {'id-fm1': 2, 'id-fm2': 1});
      final gate = assessments.submitGate = Completer<void>();
      await tester.tap(find.text("See Maya's results"));
      await tester.pump();
      await tester.pump();
      // The results layout with shimmer rows while it works (deck).
      expect(find.text("Maya's results"), findsOneWidget);
      expect(find.text("Saving Maya's answers"), findsOneWidget);
      // Tapping around while it runs starts nothing new.
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(assessments.submitted, [
        'draft-1 v2 scoring-v1 id-fm1=2,id-fm2=1',
      ]);
      expect(assessments.scored, ['draft-1']);
      expect(assessments.resultsRead, 1);
      expect(find.text('Results screen'), findsOneWidget);
    });

    testWidgets('a failed step can be retried from where it stopped, once', (
      tester,
    ) async {
      await open(tester, server: {'id-fm1': 2, 'id-fm2': 1});
      assessments.scoreFails = true;
      await tester.tap(find.text("See Maya's results"));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't get the results ready"), findsOneWidget);
      expect(find.textContaining("Maya's answers are saved"), findsOneWidget);
      expect(find.text("Couldn't finish this step"), findsOneWidget);
      // Answers are locked: no way back into the questionnaire.
      expect(find.text('Questionnaire complete'), findsNothing);

      assessments.scoreFails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      // Not sent twice: retry starts at scoring.
      expect(assessments.submitted, hasLength(1));
      expect(assessments.scored, ['draft-1', 'draft-1']);
      expect(find.text('Results screen'), findsOneWidget);
    });

    testWidgets('a refused submit stays on the step with Try again', (
      tester,
    ) async {
      await open(tester, server: {'id-fm1': 2, 'id-fm2': 1});
      assessments.submitFails = true;
      await tester.tap(find.text("See Maya's results"));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't get the results ready"), findsOneWidget);
      expect(assessments.scored, isEmpty);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('no diagnostic wording while preparing', (tester) async {
      await open(tester, server: {'id-fm1': 2, 'id-fm2': 1});
      final gate = assessments.submitGate = Completer<void>();
      await tester.tap(find.text("See Maya's results"));
      await tester.pump();
      await tester.pump();
      expect(find.text("Saving Maya's answers"), findsOneWidget);
      // "not a diagnosis" is the disclaimer, so allowed.
      for (final word in [
        'detect',
        'disorder',
        r'(?<!not a )diagnos',
        'pattern',
      ]) {
        expect(
          find.textContaining(RegExp(word, caseSensitive: false)),
          findsNothing,
        );
      }
      gate.complete();
      await tester.pumpAndSettle();
    });
  });
}
