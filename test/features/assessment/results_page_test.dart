// FT-031: results and focus areas in one screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:go_router/go_router.dart';

import 'package:upprism/core/router/app_routes.dart';

import 'package:upprism/features/activities/data/activity_repository.dart';
import 'package:upprism/features/assessment/data/assessment_repository.dart';
import 'package:upprism/features/assessment/domain/results_sections.dart';
import 'package:upprism/features/assessment/presentation/pages/results_page.dart';

import '../../helpers/a11y.dart';

/// Stage from the v2 bands: 0-40 Emerging, 41-70 Building, 71+ Consistent.
/// [section] and [rank] are what suggest_priorities would return.
DomainResult _r(
  String code,
  double pct, [
  String section = 'still_building',
  int? rank,
]) => DomainResult(
  domainCode: code,
  rawScore: pct / 10,
  maxScore: 10,
  percentage: pct,
  displayLevel: pct <= 40
      ? 'Emerging'
      : pct <= 70
      ? 'Building'
      : 'Consistent',
  explanation: 'Some of these skills are showing up.',
  section: section,
  focusRank: rank,
);

// Emerging: communication 20, cognitive 30, daily living 40.
// Building: attention 50, fine motor 60. Consistent: social, sensory, gross.
final _mixed = [
  _r('gross_motor', 100, 'strengths'),
  _r('fine_motor', 60),
  _r('daily_living', 40, 'focus', 3),
  _r('sensory', 90, 'strengths'),
  _r('attention_play', 50),
  _r('cognitive', 30, 'focus', 2),
  _r('social_emotional', 80, 'strengths'),
  _r('communication', 20, 'focus', 1),
];

const _all = [
  'communication',
  'cognitive',
  'sensory',
  'fine_motor',
  'gross_motor',
  'daily_living',
  'attention_play',
  'social_emotional',
];

List<String> _codes(List<DomainResult> rs) => [
  for (final r in rs) r.domainCode,
];

class _FakeResults implements AssessmentRepository {
  List<DomainResult>? domains;
  final saves = <(String, List<String>)>[];
  bool saveFails = false;

  @override
  Future<List<String>> savePriorities({
    required String assessmentId,
    required List<String> domains,
  }) async {
    saves.add((assessmentId, domains));
    if (saveFails) throw Exception('offline');
    return domains;
  }

  bool fails = false;
  int loads = 0;

  @override
  Future<AssessmentResults?> latestResults() async {
    loads++;
    if (fails) throw Exception('offline');
    final d = domains;
    if (d == null) return null;
    return AssessmentResults(
      assessmentId: 'a-1',
      childId: 'c-1',
      childName: 'Maya',
      submittedAt: DateTime(2026, 12, 3, 12),
      domains: d,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Today's activities for the Choosing activities step.
class _FakePlan implements ActivityRepository {
  @override
  Future<int> completedThisWeek(String childId, String activityId) async =>
      throw UnimplementedError();

  @override
  Future<ActivityFeedback> saveFeedback(
    String sessionId, {
    String? difficulty,
    String? engagement,
  }) async => throw UnimplementedError();

  @override
  Future<ActivityCompletion> completeSession(
    String sessionId, {
    int? activeSeconds,
  }) async => throw UnimplementedError();

  @override
  Future<ActivitySession> startSession(
    String childId,
    String activityId, {
    String? recommendationId,
  }) async => throw UnimplementedError();

  @override
  Future<Activity?> byId(String id) async => null;

  final asked = <String>[];
  bool fails = false;

  @override
  Future<List<RecommendedActivity>> todaysPlan(
    String childId, {
    DateTime? day,
  }) async {
    asked.add(childId);
    if (fails) throw Exception('offline');
    return const [];
  }

  @override
  Future<List<Activity>> published() async => const [];
}

void main() {
  group('ResultsSections', () {
    test('lays out the server suggestion, focus in its rank order', () {
      final s = ResultsSections.suggested(_mixed);
      expect(_codes(s.focus), ['communication', 'cognitive', 'daily_living']);
      expect(_codes(s.stillBuilding), ['attention_play', 'fine_motor']);
      expect(_codes(s.strengths), [
        'social_emotional',
        'sensory',
        'gross_motor',
      ]);
      expect(s.canBuildPlan, isTrue);
    });

    test('follows the server even where a Consistent domain is in focus', () {
      final s = ResultsSections.suggested([
        _r('communication', 60, 'focus', 1),
        _r('sensory', 80, 'focus', 3),
        _r('daily_living', 75, 'focus', 2),
        for (final c in _all.where(
          (c) => !['communication', 'sensory', 'daily_living'].contains(c),
        ))
          _r(c, 100, 'strengths'),
      ]);
      expect(_codes(s.focus), ['communication', 'daily_living', 'sensory']);
      expect(s.stillBuilding, isEmpty);
      expect(s.strengths, hasLength(5));
    });

    test('results without a suggestion are refused, not guessed', () {
      final unplaced = [
        for (final r in _mixed)
          DomainResult(
            domainCode: r.domainCode,
            rawScore: r.rawScore,
            maxScore: r.maxScore,
            percentage: r.percentage,
            displayLevel: r.displayLevel,
            explanation: r.explanation,
          ),
      ];
      expect(() => ResultsSections.suggested(unplaced), throwsStateError);
      // Only two focus areas is not a suggestion either.
      final short = [..._mixed]..[2] = _r('daily_living', 40, 'still_building');
      expect(() => ResultsSections.suggested(short), throwsStateError);
    });

    test('swap trades a focus area with a still-building domain only', () {
      final s = ResultsSections.suggested(_mixed);
      final swapped = s.swap(2, 'fine_motor');
      expect(_codes(swapped.focus), [
        'communication',
        'cognitive',
        'fine_motor',
      ]);
      expect(_codes(swapped.stillBuilding), ['daily_living', 'attention_play']);
      // Strengths never move in.
      expect(identical(s.swap(0, 'sensory'), s), isTrue);
    });
  });

  group('ResultsPage', () {
    late _FakeResults repo;
    late _FakePlan plan;

    Future<ProviderContainer> open(WidgetTester tester) async {
      final container = ProviderContainer(
        overrides: [
          assessmentRepositoryProvider.overrideWithValue(repo),
          activityRepositoryProvider.overrideWithValue(plan),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            localizationsDelegates:
                ui_kit.GlobalMaterialLocalizations.delegates,
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, __) => const ResultsPage()),
                GoRoute(
                  path: AppRoutes.home,
                  builder: (_, __) => const Text('Home'),
                ),
              ],
            ),
          ),
        ),
      );
      return container;
    }

    setUp(() {
      repo = _FakeResults()..domains = _mixed;
      plan = _FakePlan();
    });

    testWidgets('FT-059 a11y probe', (tester) async {
      mockDeviceStorage();
      await open(tester);
      await tester.pumpAndSettle();
      await expectAccessible(tester);
    });
    testWidgets('shows the three sections in plain language', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.text("Maya's results"), findsOneWidget);
      expect(find.text('Questionnaire, 3 December 2026'), findsOneWidget);
      expect(find.text('Domains to focus on'), findsOneWidget);
      expect(find.text('3 of 3'), findsOneWidget);
      expect(find.text('Still building'), findsOneWidget);
      expect(find.text('Strengths'), findsOneWidget);
      expect(
        find.text(
          "A snapshot of what you've seen at home, not a "
          'diagnosis.',
        ),
        findsOneWidget,
      );
      expect(find.text('Communication'), findsOneWidget);
      // Nothing has failed yet, so no error under the list.
      expect(find.textContaining("Couldn't"), findsNothing);
    });

    testWidgets('several Emerging areas show the professional note', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      final note = find.byKey(
        const ValueKey('guidance-results.talk_to_professional'),
      );
      await tester.scrollUntilVisible(note, 200);
      expect(note, findsOneWidget);
      expect(find.textContaining("Maya's doctor"), findsOneWidget);
    });

    testWidgets('one Emerging area shows no professional note', (tester) async {
      repo.domains = [
        for (final r in _mixed)
          r.domainCode == 'cognitive' || r.domainCode == 'daily_living'
              ? _r(r.domainCode, 60, r.section!, r.focusRank)
              : r,
      ];
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('another professional'), findsNothing);
    });

    testWidgets('a failed load retries without resubmitting', (tester) async {
      repo.fails = true;
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load the results"), findsOneWidget);
      repo.fails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repo.loads, 2);
      expect(find.text("Maya's results"), findsOneWidget);
    });

    testWidgets(
      'dragging a still-building domain onto a focus area swaps them',
      (tester) async {
        tester.view.physicalSize = const Size(1206, 2622);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final container = await open(tester);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
        final from = tester.getCenter(find.text('Fine Motor'));
        final to = tester.getCenter(find.text('Daily Living'));
        final gesture = await tester.startGesture(from);
        await tester.pump(const Duration(milliseconds: 400));
        for (var i = 1; i <= 10; i++) {
          await gesture.moveTo(Offset.lerp(from, to, i / 10)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        // The faded original and the dragged copy.
        expect(find.text('Fine Motor'), findsNWidgets(2));
        expect(tester.getCenter(find.text('Daily Living')), to);
        await gesture.up();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Build the plan'));
        await tester.pumpAndSettle();
        expect(container.read(chosenFocusAreasProvider), [
          'communication',
          'cognitive',
          'fine_motor',
        ]);
      },
    );

    testWidgets('Build the plan saves the three focus areas, then home', (
      tester,
    ) async {
      final container = await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Build the plan'));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(1));
      expect(repo.saves.single.$1, 'a-1');
      expect(repo.saves.single.$2, [
        'communication',
        'cognitive',
        'daily_living',
      ]);
      expect(container.read(chosenFocusAreasProvider), [
        'communication',
        'cognitive',
        'daily_living',
      ]);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a failed save shows the plan error; Try again resumes', (
      tester,
    ) async {
      repo.saveFails = true;
      final container = await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Build the plan'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't build the plan"), findsOneWidget);
      expect(find.textContaining("Maya's results are saved."), findsOneWidget);
      expect(find.text("Couldn't finish this step"), findsOneWidget);
      expect(plan.asked, isEmpty);
      expect(find.text('Home'), findsNothing);
      expect(container.read(chosenFocusAreasProvider), isNull);

      repo.saveFails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(2));
      expect(plan.asked, ['c-1']);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a failed activity step keeps the saved focus areas', (
      tester,
    ) async {
      plan.fails = true;
      await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Build the plan'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't build the plan"), findsOneWidget);
      expect(
        find.textContaining("Maya's results and focus areas are saved."),
        findsOneWidget,
      );
      expect(find.text('All 8 domains scored'), findsOneWidget);

      await tester.tap(find.text('Get help'));
      await tester.pumpAndSettle();
      expect(find.text('Having trouble?'), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();

      plan.fails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(1), reason: 'saved once, not again');
      expect(plan.asked, ['c-1', 'c-1']);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('Building the plan shows the steps, no diagnosis wording', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Build the plan'));
      await tester.pump();
      await tester.pump();
      expect(find.text("Building Maya's plan"), findsOneWidget);
      expect(find.text('Choosing activities'), findsOneWidget);
      expect(
        find.textContaining('Communication, Cognitive and Daily Living'),
        findsWidgets,
      );
      expect(
        find.textContaining(RegExp('diagnos|disorder', caseSensitive: false)),
        findsNothing,
      );
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });
  });
}
