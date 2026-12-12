// FT-049: activity history on the Progress tab.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:upprism/features/dashboard/data/dashboard_repository.dart';
import 'package:upprism/features/onboarding/domain/models/child_model.dart';
import 'package:upprism/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:upprism/features/progress/data/activity_history_repository.dart';
import 'package:upprism/features/progress/presentation/pages/progress_page.dart';

final _now = DateTime.now();

HistoryEntry _entry(int i, {String? difficulty, String? engagement}) =>
    HistoryEntry(
      sessionId: 's-$i',
      activityId: 'a-$i',
      title: 'Activity $i',
      domainCode: i.isEven ? 'communication' : 'cognitive',
      completedAt: _now.subtract(Duration(days: i)),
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
}

class _NoDashboard implements DashboardRepository {
  @override
  Future<DashboardHome> home(String childId, {DateTime? day}) =>
      Completer<DashboardHome>().future;
}

void main() {
  late _History repo;
  setUp(() => repo = _History());

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        activityHistoryRepositoryProvider.overrideWithValue(repo),
        dashboardRepositoryProvider.overrideWithValue(_NoDashboard()),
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
            createdAt: DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: MaterialApp.router(
            routerConfig: GoRouter(
              initialLocation: '/progress',
              routes: [
                GoRoute(path: '/home', builder: (_, __) => const Text('Home')),
                GoRoute(
                  path: '/progress',
                  builder: (_, __) => const ProgressPage(),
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

  testWidgets('lists finished activities newest first, effort only', (
    tester,
  ) async {
    repo.all = [
      _entry(1, difficulty: 'just_right', engagement: 'high'),
      _entry(2),
    ];
    await open(tester);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.textContaining('Maya · 2 years'), findsOneWidget);
    expect(
      find.text(
        'Time you spend practising with Maya. This shows effort, '
        'not developmental change.',
      ),
      findsOneWidget,
    );
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Cognitive · Yesterday'), findsOneWidget);
    expect(find.text('Just right · Loved it'), findsOneWidget);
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

  testWidgets('large text lays out without overflow', (tester) async {
    repo.all = [
      for (var i = 0; i < 3; i++)
        _entry(i, difficulty: 'too_easy', engagement: 'moderate'),
    ];
    await open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Development'));
    await tester.pump();
    expect(
      find.text('Your check-in results will show here soon.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
