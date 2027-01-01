// FT-049: activity history on the Progress tab.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:go_router/go_router.dart';

import 'package:upprism/features/assessment/data/ai_summary_repository.dart';
import 'package:upprism/features/dashboard/data/dashboard_repository.dart';
import 'package:upprism/features/onboarding/domain/models/child_model.dart';
import 'package:upprism/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:upprism/features/assessment/presentation/pages/domain_detail_page.dart';
import 'package:upprism/features/progress/data/activity_history_repository.dart';
import 'package:upprism/features/progress/data/assessment_history_repository.dart';
import 'package:upprism/features/progress/data/practice_week_repository.dart';
import 'package:upprism/features/progress/presentation/pages/progress_page.dart';

import '../../helpers/a11y.dart';

final _now = DateTime.now();

HistoryEntry _entry(
  int i, {
  String? difficulty,
  String? engagement,
  DateTime? completedAt,
}) => HistoryEntry(
  sessionId: 's-$i',
  activityId: 'a-$i',
  title: 'Activity $i',
  domainCode: i.isEven ? 'communication' : 'cognitive',
  completedAt: completedAt ?? _now.subtract(Duration(days: i)),
  duration: Duration(minutes: 8, seconds: i),
  difficulty: difficulty,
  engagement: engagement,
);

class _History implements ActivityHistoryRepository {
  List<HistoryEntry> all = [];
  final calls = <String?>[];
  bool fails = false;

  @override
  Future<List<HistoryEntry>> page(
    String childId, {
    HistoryEntry? after,
    int limit = 20,
  }) async {
    calls.add(after?.sessionId);
    if (fails) throw Exception('offline');
    final start = after == null
        ? 0
        : all.indexWhere((e) => e.sessionId == after.sessionId) + 1;
    return all.skip(start).take(limit).toList();
  }

  bool rangeFails = false;
  int ranges = 0;

  @override
  Future<List<HistoryEntry>> between(
    String childId,
    DateTime from,
    DateTime to,
  ) async {
    ranges++;
    if (rangeFails) throw Exception('offline');
    return [
      for (final e in all)
        if (!e.completedAt.isBefore(from) && e.completedAt.isBefore(to)) e,
    ];
  }
}

final _vertical = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

const _codes = [
  'communication',
  'cognitive',
  'daily_living',
  'attention_play',
  'fine_motor',
  'sensory',
  'social_emotional',
  'gross_motor',
];

Map<String, dynamic> _record(int number, DateTime at, {String? oddLevel}) => {
  'assessment_id': 'as-$number',
  'number': number,
  'submitted_at': at.toUtc().toIso8601String(),
  'completed_at': at.toUtc().toIso8601String(),
  'question_bank_version': 'qb-$number',
  'scoring_version': 'sc-$number',
  'domains': [
    for (var i = 0; i < 8; i++)
      {
        'domain_code': _codes[i],
        'raw_score': i,
        'max_score': 8,
        'percentage': i * 12.5,
        'display_level': i == 0 && oddLevel != null
            ? oddLevel
            : i < 2
            ? 'Emerging'
            : i < 5
            ? 'Building'
            : 'Consistent',
        'explanation': 'stored',
      },
  ],
  'strongest': ['gross_motor', 'sensory', 'social_emotional'],
  'focus': ['communication', 'cognitive', 'daily_living'],
};

class _Questionnaires implements AssessmentHistoryRepository {
  Map<String, dynamic> reply = {
    'scored': [
      _record(2, DateTime(2026, 12, 10)),
      _record(1, DateTime(2026, 12, 3), oddLevel: 'Consistent'),
    ],
    'unfinished': [
      {
        'assessment_id': 'as-3',
        'status': 'in_progress',
        'started_at': DateTime(2026, 12, 12).toUtc().toIso8601String(),
        'answered': 5,
      },
    ],
  };
  bool fails = false;

  @override
  Future<AssessmentHistory> history(String childId) async {
    if (fails) throw Exception('offline');
    return AssessmentHistory.fromJson(reply);
  }
}

class _Week implements PracticeWeekRepository {
  bool fails = false;

  @override
  Future<PracticeWeek> week(String childId, DateTime day) async {
    if (fails) throw Exception('offline');
    final today = DateTime(day.year, day.month, day.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final days = List.filled(7, 0)..[today.weekday - 1] = 2;
    return PracticeWeek(
      monday: monday,
      days: days,
      completed: 2,
      seconds: 17 * 60,
      focusAreas: const [('communication', 1), ('cognitive', 0)],
    );
  }
}

class _NoDashboard implements DashboardRepository {
  @override
  Future<DashboardHome> home(String childId, {DateTime? day}) =>
      Completer<DashboardHome>().future;
}

/// One pick left to do on every day (the other is done).
class _Days implements DashboardRepository {
  final asked = <DateTime?>[];
  bool fails = false;
  bool empty = false;

  @override
  Future<DashboardHome> home(String childId, {DateTime? day}) async {
    asked.add(day);
    if (fails) throw Exception('offline');
    return DashboardHome(
      childId: childId,
      childName: 'Maya',
      childGender: 'girl',
      ageMonths: 24,
      focusAreas: const [],
      day: day ?? _now,
      planned: !empty,
      today: [
        if (!empty) ...[
          for (final (slot, done) in [(1, false), (2, true)])
            DashboardActivity(
              recommendationId: 'r-$slot',
              activityId: 'p-$slot',
              activityKey: 'k-$slot',
              title: 'Pick $slot',
              domainCode: 'sensory',
              reasonCode: 'focus',
              slot: slot,
              durationMinutes: 5,
              difficulty: 'easy',
              done: done,
            ),
        ],
      ],
      doneToday: 1,
      week: const [],
      recent: const [],
      completedThisWeek: 0,
      completedTotal: 0,
    );
  }
}

const _summary = AiSummary(
  summary: 'Your check-in points to communication as the place to start.',
  strengths: [],
  focusAreas: [SummaryLine('communication', 'Short chats help Maya.')],
  activityRationales: {'a-1': 'Naming things together builds words.'},
  written: true,
  disclaimer: "This isn't a diagnosis.",
  retryable: false,
);

void main() {
  late _History repo;
  late _Questionnaires questionnaires;
  late _Week week;
  setUp(() {
    repo = _History();
    questionnaires = _Questionnaires();
    week = _Week();
  });

  Future<void> open(
    WidgetTester tester, {
    double textScale = 1,
    AiSummary? summary,
    DashboardRepository? dashboard,
    DateTime? added,
  }) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        activityHistoryRepositoryProvider.overrideWithValue(repo),
        dashboardRepositoryProvider.overrideWithValue(
          dashboard ?? _NoDashboard(),
        ),
        assessmentHistoryRepositoryProvider.overrideWithValue(questionnaires),
        practiceWeekRepositoryProvider.overrideWithValue(week),
        aiSummaryProvider.overrideWith((ref, _) async => summary),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(childNotifierProvider.notifier)
        .setChild(
          ChildModel(
            id: 'c-1',
            parentId: 'p-1',
            name: 'Maya',
            dateOfBirth: DateTime(_now.year - 2, _now.month, 1),
            gender: 'girl',
            ageGroup: '2-3',
            createdAt: added ?? DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: MaterialApp.router(
            localizationsDelegates:
                ui_kit.GlobalMaterialLocalizations.delegates,
            routerConfig: GoRouter(
              initialLocation: '/progress',
              routes: [
                GoRoute(path: '/home', builder: (_, __) => const Text('Home')),
                GoRoute(
                  path: '/check-in',
                  builder: (_, __) => const Text('Questionnaire'),
                ),
                GoRoute(
                  path: '/progress',
                  builder: (_, __) => const ProgressPage(),
                ),
                GoRoute(
                  path: '/practice/:day',
                  builder: (_, s) => PracticeDayPage(
                    day: DateTime.parse(s.pathParameters['day']!),
                  ),
                ),
                GoRoute(
                  path: '/activity/:id',
                  builder: (_, s) => Text(
                    'Activity ${s.pathParameters['id']} '
                    '${s.uri.query.isEmpty ? 'no-query' : s.uri.query}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('FT-059 a11y probe', (tester) async {
    mockDeviceStorage();
    await open(tester);
    await tester.pumpAndSettle();
    await expectAccessible(tester);
  });
  testWidgets('FT-059 a11y probe 2x', (tester) async {
    mockDeviceStorage();
    await open(tester, textScale: 2);
    await tester.pumpAndSettle();
    await expectAccessible(tester);
  });
  testWidgets('lists finished activities newest first, effort only', (
    tester,
  ) async {
    repo.all = [
      _entry(1, difficulty: 'just_right', engagement: 'high'),
      _entry(2),
    ];
    await open(tester);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.textContaining('Maya is 2 years'), findsOneWidget);
    expect(
      find.text(
        'Time you spend practising with Maya. This shows effort, '
        'not developmental change.',
      ),
      findsOneWidget,
    );
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Cognitive'), findsWidgets);
    expect(find.text('Yesterday'), findsOneWidget);
    // Older rows use the short date so the line stays on one line.
    final two = _now.subtract(const Duration(days: 2));
    expect(
      find.text(
        DateFormat(two.year == _now.year ? 'EEE d MMM' : 'd MMM y').format(two),
      ),
      findsOneWidget,
    );
    // Answers are in the row's details, not on the row.
    expect(find.text('Just right · Loved it'), findsNothing);
    expect(find.text('8 min'), findsNWidgets(2));
    final first = tester.getTopLeft(find.text('Activity 1'));
    final second = tester.getTopLeft(find.text('Activity 2'));
    expect(first.dy, lessThan(second.dy));
    expect(
      find.textContaining(
        RegExp(r'improv|score|%|gain|better', caseSensitive: false),
      ),
      findsNothing,
    );
  });

  testWidgets('the Practice / Development pill slides across', (tester) async {
    repo.all = [_entry(1)];
    await open(tester);
    final pill = find.byKey(const ValueKey('progress-segment-pill'));
    double x() => tester
        .getRect(find.descendant(of: pill, matching: find.byType(DecoratedBox)))
        .center
        .dx;
    final start = x();
    final dev = tester.getCenter(find.text('Development')).dx;
    await tester.tap(find.text('Development'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(x(), greaterThan(start));
    expect(x(), lessThan(dev));
    await tester.pump(const Duration(milliseconds: 400));
    expect(x(), closeTo(dev, 2));
  });

  testWidgets('scrolling down loads the next page once', (tester) async {
    repo.all = [for (var i = 0; i < 25; i++) _entry(i)];
    await open(tester);
    expect(repo.calls, [null]);
    await tester.scrollUntilVisible(find.text('Activity 24'), 300);
    await tester.pump();
    expect(repo.calls, [null, 's-19']);
    expect(find.text('Activity 24'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a row opens its details, and See activity starts nothing', (
    tester,
  ) async {
    repo.all = [_entry(1, difficulty: 'too_difficult')];
    await open(tester);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Activity 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity 1'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('How it felt  Too hard', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('How into it  Not answered', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('See activity'));
    await tester.pumpAndSettle();
    expect(find.text('Activity a-1 no-query'), findsOneWidget);
  });

  testWidgets('no history shows the empty state, which goes home', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('No practice yet'), findsOneWidget);
    expect(
      find.text("When you finish an activity with Maya, it'll show up here."),
      findsOneWidget,
    );
    await tester.tap(find.text("See today's pick"));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('a failed load offers Try again, which recovers', (tester) async {
    repo.fails = true;
    repo.all = [_entry(1)];
    await open(tester);
    expect(find.text("Couldn't load your activities"), findsOneWidget);
    repo.fails = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Activity 1'), findsOneWidget);
  });

  // Last year's dates carry the year, the longest form a row shows.
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets("last year's date fits at ${scale}x text", (tester) async {
      final last = _now.year - 1;
      repo.all = [_entry(1, completedAt: DateTime(last, 12, 30, 12))];
      await open(tester, textScale: scale);
      expect(find.text('30 Dec $last'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('large text lays out without overflow', (tester) async {
    repo.all = [
      for (var i = 0; i < 3; i++)
        _entry(i, difficulty: 'too_easy', engagement: 'moderate'),
    ];
    await open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    expect(find.text('Questionnaires'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Development lists questionnaires newest first, kept apart '
      'from the unfinished one, then where the child is now', (tester) async {
    await open(tester);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "What you've seen Maya do, from her questionnaires. "
        "Practice doesn't change these.",
      ),
      findsOneWidget,
    );
    final second = tester.getTopLeft(find.text('Second questionnaire'));
    final first = tester.getTopLeft(find.text('First questionnaire'));
    expect(second.dy, lessThan(first.dy));
    expect(find.text('10 December 2026'), findsOneWidget);
    expect(
      find.text(
        'Strongest in Gross Motor, Sensory and Social & Emotional. '
        'Focusing on Communication, Cognitive and Daily Living.',
      ),
      findsNWidgets(2),
    );
    await tester.scrollUntilVisible(find.text('Not finished'), 200);
    expect(find.text('Started 12 December 2026'), findsOneWidget);
    expect(
      find.text("5 questions answered. It's added here once it's finished."),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('Gross Motor'), 200);
    expect(find.text('Where Maya is now'), findsOneWidget);
    expect(find.text('Consistent'), findsNWidgets(3));
    expect(
      find.textContaining(
        RegExp(r'improv|score|%|gain|better', caseSensitive: false),
      ),
      findsNothing,
    );
  });

  testWidgets('Development shows what the latest questionnaire means', (
    tester,
  ) async {
    await open(tester, summary: _summary);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('What this means'), 200);
    expect(
      find.text('Your check-in points to communication as the place to start.'),
      findsOneWidget,
    );
    expect(find.text("This isn't a diagnosis."), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('Development hides the summary when there is none', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    expect(find.text('What this means'), findsNothing);
  });

  testWidgets('a past questionnaire shows what was stored, and its versions', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First questionnaire'));
    await tester.pumpAndSettle();
    expect(find.text('3 December 2026'), findsOneWidget);
    expect(find.text('What you saw then'), findsOneWidget);
    // Stored as Consistent even though it's the lowest: shown as stored.
    expect(find.bySemanticsLabel('Communication, Consistent'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('question set qb-1 and scoring sc-1'),
      200,
    );
    final row = find.descendant(
      of: find.byType(QuestionnaireRecordPage),
      matching: find.bySemanticsLabel('Communication, Consistent'),
    );
    await tester.scrollUntilVisible(row, -200);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(DomainDetailPage), findsOneWidget);
  });

  testWidgets('a failed questionnaire load offers Try again', (tester) async {
    questionnaires.fails = true;
    await open(tester);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load the questionnaires"), findsOneWidget);
    questionnaires.fails = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('First questionnaire'), findsOneWidget);
  });

  testWidgets('Practice shows this week and by focus area, counts only', (
    tester,
  ) async {
    repo.all = [_entry(0)];
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('1 activity'), findsOneWidget);
    expect(find.text('8 min together'), findsOneWidget);
    expect(find.text('Mo'), findsOneWidget);
    expect(find.text('Su'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Not yet'), 200);
    expect(find.text('Focus areas this week'), findsOneWidget);
    expect(find.text('1 this week'), findsOneWidget);
    expect(find.text('Cognitive'), findsWidgets);
    expect(
      find.textContaining(
        RegExp(r'improv|%|gain|better|score', caseSensitive: false),
      ),
      findsNothing,
    );
    final week = tester.getTopLeft(find.text('This week'));
    final recent = tester.getTopLeft(find.text('Recent'));
    expect(week.dy, lessThan(recent.dy));
  });

  testWidgets('a failed week load keeps Recent and offers Try again', (
    tester,
  ) async {
    repo.all = [_entry(0)];
    week.fails = true;
    repo.rangeFails = true;
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text("Couldn't load this week. Try again"), findsOneWidget);
    week.fails = false;
    repo.rangeFails = false;
    await tester.tap(find.text("Couldn't load this week. Try again"));
    await tester.pumpAndSettle();
    expect(find.text('1 activity'), findsOneWidget);
    await tester.tap(find.text("Couldn't load your focus areas. Try again"));
    await tester.pumpAndSettle();
    expect(find.text('Focus areas this week'), findsOneWidget);
  });

  testWidgets('Take the questionnaire again explains first, then starts', (
    tester,
  ) async {
    questionnaires.reply = {
      'scored': [_record(1, DateTime(2026, 12, 3))],
      'unfinished': <Map<String, dynamic>>[],
    };
    await open(tester);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    final again = find.text('Take the questionnaire again');
    await tester.dragUntilVisible(again, _vertical, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      find.text('Any time. Changes show once there are two to compare.'),
      findsOneWidget,
    );
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(find.textContaining("follow Maya's age today"), findsOneWidget);
    await tester.ensureVisible(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Questionnaire'), findsNothing);
    await tester.tap(again);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Questionnaire'), findsOneWidget);
  });

  testWidgets('an unfinished questionnaire is continued, no sheet', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    final go = find.text('Continue the questionnaire');
    await tester.dragUntilVisible(go, _vertical, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Your answers so far are kept.'), findsOneWidget);
    await tester.tap(go);
    await tester.pumpAndSettle();
    expect(find.text('Questionnaire'), findsOneWidget);
  });

  group('calendar (FT-060)', () {
    final today = DateTime(_now.year, _now.month, _now.day);
    final lastMonth = DateTime(_now.year, _now.month - 1);
    final lastDay = DateTime(lastMonth.year, lastMonth.month, 10, 9, 30);
    String monthName(DateTime d) => DateFormat('MMMM y').format(d);
    Finder day(DateTime d, [String extra = '']) =>
        find.bySemanticsLabel('${DateFormat('EEEE d MMMM').format(d)}$extra');
    bool on(WidgetTester tester, String tip) =>
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip(tip),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed !=
        null;

    Future<_Days> start(
      WidgetTester tester, {
      double textScale = 1,
      _Days? days,
      bool expand = false,
    }) async {
      final d = days ?? _Days();
      repo.all = [
        _entry(1, completedAt: today.add(const Duration(minutes: 1))),
        _entry(2, completedAt: lastDay),
        _entry(3, completedAt: lastDay),
      ];
      await open(tester, textScale: textScale, dashboard: d, added: lastMonth);
      await tester.pumpAndSettle();
      if (expand) {
        final toggle = find.text(monthName(_now));
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      return d;
    }

    Future<void> tapOn(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('closed it is this week, and the month opens and closes', (
      tester,
    ) async {
      await start(tester);
      final wednesday = today.subtract(Duration(days: today.weekday - 3));
      final elsewhere = DateTime(
        wednesday.year,
        wednesday.month,
        wednesday.day + (wednesday.day > 15 ? -14 : 14),
      );
      Finder date(DateTime d) => day(d);
      expect(find.text('This week'), findsOneWidget);
      expect(day(today, ', today, 1 done'), findsOneWidget);
      expect(date(elsewhere), findsNothing);

      await tapOn(tester, find.text(monthName(_now)));
      expect(find.text('This month'), findsOneWidget);
      expect(day(today, ', today, 1 done'), findsOneWidget);
      expect(find.text('1 activity'), findsOneWidget);
      final last = DateTime(_now.year, _now.month + 1, 0);
      expect(day(last, last == today ? ', today, 1 done' : ''), findsOneWidget);

      await tapOn(tester, find.text(monthName(_now)));
      expect(find.text('This week'), findsOneWidget);
    });

    testWidgets('opens and closes smoothly without loading again', (
      tester,
    ) async {
      await start(tester);
      final toggle = find.text(monthName(_now));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      final loads = repo.ranges;
      // What follows the card moves down or up as the card changes.
      double below() => tester
          .getTopLeft(find.text('Focus areas this week', skipOffstage: false))
          .dy;
      Future<List<double>> frames() async {
        await tester.tap(toggle);
        await tester.pump();
        final y = <double>[below()];
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          y.add(below());
        }
        await tester.pumpAndSettle();
        return y;
      }

      for (final sign in [1, -1]) {
        final y = await frames();
        final total = (y.last - y.first) * sign;
        expect(total, greaterThan(50));
        for (var i = 1; i < y.length; i++) {
          final step = (y[i] - y[i - 1]) * sign;
          expect(step, greaterThanOrEqualTo(-0.01));
          expect(step, lessThan(total * 0.45));
        }
      }
      expect(repo.ranges, loads);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the arrows move by week when closed', (tester) async {
      await start(tester);
      expect(on(tester, 'Next week'), isFalse);
      await tapOn(tester, find.byTooltip('Previous week'));
      expect(find.text('Past week'), findsOneWidget);
      await tapOn(tester, find.byTooltip('Next week'));
      expect(find.text('This week'), findsOneWidget);
    });

    testWidgets('months stop at this one and the one the child was added', (
      tester,
    ) async {
      await start(tester, expand: true);
      expect(on(tester, 'Next month'), isFalse);
      // Swiping works as the arrows do.
      await tester.fling(find.text('1 activity'), const Offset(200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Past month'), findsOneWidget);
      expect(find.text(monthName(lastMonth)), findsOneWidget);
      expect(find.text('2 activities'), findsOneWidget);
      expect(find.text('17 min together'), findsOneWidget);
      expect(on(tester, 'Previous month'), isFalse);
      expect(on(tester, 'Next month'), isTrue);
    });

    testWidgets('a past day shows totals, completed and not done', (
      tester,
    ) async {
      final days = await start(tester, expand: true);
      await tapOn(tester, find.byTooltip('Previous month'));
      await tapOn(tester, day(lastDay, ', 2 done'));
      expect(find.byType(PracticeDayPage), findsOneWidget);
      expect(DateUtils.isSameDay(days.asked.last, lastDay), isTrue);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('activities done'), findsOneWidget);
      expect(find.text('17 min'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Activity 2'), findsOneWidget);
      expect(find.text('Activity 3'), findsOneWidget);
      expect(find.text('Not done'), findsOneWidget);
      expect(find.text('Pick 2'), findsNothing);
      await tapOn(tester, find.text('Pick 1'));
      // An old pick isn't linked: doing it now counts for today.
      expect(find.text('Activity p-1 no-query'), findsOneWidget);
    });

    testWidgets("today's picks open linked to the plan", (tester) async {
      await start(tester);
      await tapOn(tester, day(today, ', today, 1 done'));
      expect(find.text('activity done'), findsOneWidget);
      expect(find.text('Not done yet'), findsOneWidget);
      await tapOn(tester, find.text('Pick 1'));
      expect(find.text('Activity p-1 from=pick&rec=r-1'), findsOneWidget);
    });

    testWidgets('a day with nothing says so', (tester) async {
      await start(tester, expand: true, days: _Days()..empty = true);
      await tapOn(tester, find.byTooltip('Previous month'));
      await tapOn(tester, day(DateTime(lastMonth.year, lastMonth.month, 11)));
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Nothing completed this day.'), findsOneWidget);
      expect(find.text('Not done'), findsNothing);
    });

    testWidgets('a future day cannot be opened', (tester) async {
      await start(tester, expand: true);
      final tomorrow = DateTime(today.year, today.month, today.day + 1);
      // On a month's last Sunday tomorrow isn't on show.
      if (day(tomorrow).evaluate().isEmpty) return;
      await tapOn(tester, day(tomorrow));
      expect(find.byType(PracticeDayPage), findsNothing);
    });

    testWidgets('a day that fails to load can be tried again', (tester) async {
      await start(tester);
      repo.rangeFails = true;
      await tapOn(tester, day(today, ', today, 1 done'));
      expect(find.text("Couldn't load this day"), findsOneWidget);
      repo.rangeFails = false;
      await tapOn(tester, find.text('Try again'));
      expect(find.text('Activity 1'), findsOneWidget);
    });

    testWidgets('failed picks keep what was completed', (tester) async {
      await start(tester, days: _Days()..fails = true);
      await tapOn(tester, day(today, ', today, 1 done'));
      expect(find.text('Activity 1'), findsOneWidget);
      expect(
        find.text("Couldn't load what wasn't done. Try again"),
        findsOneWidget,
      );
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('accessible at ${scale}x', (tester) async {
        mockDeviceStorage();
        await start(tester, textScale: scale);
        await expectAccessible(tester);
        await tapOn(tester, find.text(monthName(_now)));
        expect(tester.takeException(), isNull);
        await expectAccessible(tester);
        await tapOn(tester, day(today, ', today, 1 done'));
        expect(tester.takeException(), isNull);
        await expectAccessible(tester);
      });
    }
  });
}
