// FT-062: the Activities tab.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:go_router/go_router.dart';

import 'package:upprism/features/activities/data/activity_repository.dart';
import 'package:upprism/features/activities/presentation/pages/activities_page.dart';
import 'package:upprism/features/dashboard/data/dashboard_repository.dart';
import 'package:upprism/features/onboarding/domain/models/child_model.dart';
import 'package:upprism/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:upprism/core/theme/app_icons.dart';

import '../../helpers/a11y.dart';

Activity _a(
  String id,
  String title,
  String domain, {
  int minutes = 10,
  int min = 24,
  int max = 35,
  List<String> materials = const [],
  String difficulty = 'easy',
}) => Activity(
  id: id,
  key: 'k-$id',
  version: 1,
  title: title,
  domainCode: domain,
  targetSkill: 'Skill',
  ageMinMonths: min,
  ageMaxMonths: max,
  difficulty: difficulty,
  durationMinutes: minutes,
  materials: materials,
  steps: const ['Do it'],
  benefits: 'Helps.',
);

final _library = [
  _a(
    'a-1',
    'Story time together',
    'communication',
    materials: ['A picture book'],
  ),
  _a('a-2', 'Animal names', 'communication', minutes: 5),
  _a('a-3', 'Find the pair', 'cognitive', minutes: 15),
  _a('a-4', 'Big kid puzzle', 'cognitive', min: 48, max: 71),
];

class _Repo implements ActivityRepository {
  List<Activity> all = _library;
  bool fails = false;
  final starts = <String>[];

  @override
  Future<List<Activity>> published() async {
    if (fails) throw Exception('offline');
    return all;
  }

  @override
  Future<Activity?> byId(String id) async => null;

  @override
  Future<List<RecommendedActivity>> todaysPlan(
    String childId, {
    DateTime? day,
  }) async => const [];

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
  }) async {
    starts.add(activityId);
    throw UnimplementedError();
  }
}

class _Dashboard implements DashboardRepository {
  @override
  Future<DashboardHome> home(String childId, {DateTime? day}) async =>
      throw Exception('not needed');
}

void main() {
  late _Repo repo;
  setUp(() => repo = _Repo());

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        activityRepositoryProvider.overrideWithValue(repo),
        dashboardRepositoryProvider.overrideWithValue(_Dashboard()),
      ],
    );
    addTearDown(container.dispose);
    final now = DateTime.now();
    container
        .read(childNotifierProvider.notifier)
        .setChild(
          ChildModel(
            id: 'c-1',
            parentId: 'p-1',
            name: 'Maya',
            // About 30 months old.
            dateOfBirth: DateTime(now.year - 2, now.month - 6, now.day),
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
            // The system sheet on Android is a material_ui one.
            localizationsDelegates:
                ui_kit.GlobalMaterialLocalizations.delegates,
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, __) => const ActivitiesPage()),
                GoRoute(
                  path: '/activity/:id',
                  builder: (_, s) => Text('Activity ${s.pathParameters['id']}'),
                ),
              ],
            ),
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
  testWidgets('FT-059 a11y probe 2x', (tester) async {
    mockDeviceStorage();
    await open(tester, textScale: 2);
    await tester.pumpAndSettle();
    await expectAccessible(tester);
  });
  testWidgets('shows the child\'s activities by area, with counts', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Picked for ages 2 to 3'), findsOneWidget);
    expect(find.text('Story time together'), findsOneWidget);
    expect(find.text('Find the pair'), findsOneWidget);
    expect(find.text('2 activities'), findsOneWidget);
    expect(find.text('1 activity'), findsOneWidget);
    // Outside Maya's age.
    expect(find.text('Big kid puzzle'), findsNothing);
  });

  testWidgets('search matches title and materials', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'book');
    await tester.pumpAndSettle();
    expect(find.text('Story time together'), findsOneWidget);
    expect(find.text('Animal names'), findsNothing);
    expect(find.text('Find the pair'), findsNothing);
  });

  testWidgets('area chip narrows to one area', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('Cognitive').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cognitive').first);
    await tester.pumpAndSettle();
    expect(find.text('Find the pair'), findsOneWidget);
    expect(find.text('Story time together'), findsNothing);
  });

  testWidgets('time and age filters combine and reset', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(AppIcons.slidersHorizontal));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Up to 10 min'));
    await tester.ensureVisible(find.text('All ages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All ages'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('All ages'), findsOneWidget);
    expect(find.text('Story time together'), findsOneWidget);
    expect(find.text('Big kid puzzle'), findsOneWidget);
    expect(find.text('Find the pair'), findsNothing, reason: '15 min');

    await tester.tap(find.byIcon(AppIcons.slidersHorizontal));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.ensureVisible(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Find the pair'), findsOneWidget);
    expect(find.text('Big kid puzzle'), findsNothing);
  });

  testWidgets('no results says so and Clear search brings everything back', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'puzzle');
    await tester.pumpAndSettle();
    expect(find.text('Nothing for "puzzle" yet'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Story time together'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('All shows two per area; the count opens that area', (
    tester,
  ) async {
    repo.all = [
      ..._library,
      _a('a-5', 'Sing a song', 'communication', difficulty: 'moderate'),
    ];
    await open(tester);
    expect(find.text('3 activities'), findsOneWidget);
    expect(find.text('Sing a song'), findsNothing);
    await tester.tap(
      find.bySemanticsLabel('See all 3 activities in Communication'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sing a song'), findsOneWidget);
    expect(find.text('Find the pair'), findsNothing);
    expect(
      find.bySemanticsLabel('See all 3 activities in Communication'),
      findsNothing,
      reason: 'the count is plain text once an area is picked',
    );
  });

  testWidgets('difficulty filter lists only levels the library has', (
    tester,
  ) async {
    repo.all = [
      ..._library,
      _a('a-5', 'Sing a song', 'communication', difficulty: 'moderate'),
    ];
    await open(tester);
    await tester.tap(find.byIcon(AppIcons.slidersHorizontal));
    await tester.pumpAndSettle();
    expect(find.text('Difficulty'), findsOneWidget);
    expect(find.text('Challenging'), findsNothing);
    await tester.ensureVisible(find.text('Moderate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moderate'));
    await tester.ensureVisible(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Sing a song'), findsOneWidget);
    expect(find.text('Story time together'), findsNothing);
  });

  testWidgets('Area in filters picks the same area as the chips', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byIcon(AppIcons.slidersHorizontal));
    await tester.pumpAndSettle();
    expect(find.text('Area'), findsOneWidget);
    await tester.tap(find.text('Cognitive').last);
    await tester.ensureVisible(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Find the pair'), findsOneWidget);
    expect(find.text('Story time together'), findsNothing);
    expect(find.bySemanticsLabel('Filters, on'), findsOneWidget);
  });

  testWidgets('search pins to the top once scrolled and merges the button', (
    tester,
  ) async {
    repo.all = [
      for (var i = 0; i < 12; i++) _a('c-$i', 'Talk $i', 'communication'),
      for (var i = 0; i < 12; i++) _a('g-$i', 'Think $i', 'cognitive'),
    ];
    await open(tester);
    await tester.tap(
      find.bySemanticsLabel('See all 12 activities in Communication'),
    );
    await tester.pumpAndSettle();
    // Communication picked: a long list.
    expect(find.byType(TextField), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    final field = tester.getRect(find.byType(TextField).last);
    expect(field.top, lessThan(100));
    expect(find.bySemanticsLabel('Filters, on'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Filters, on'));
    await tester.pumpAndSettle();
    expect(find.text('Area'), findsOneWidget);
  });

  testWidgets('a card opens the activity without starting it', (tester) async {
    await open(tester);
    await tester.tap(find.text('Animal names'));
    await tester.pumpAndSettle();
    expect(find.text('Activity a-2'), findsOneWidget);
    expect(repo.starts, isEmpty);
  });

  testWidgets('a failed load offers Try again', (tester) async {
    repo.fails = true;
    await open(tester);
    expect(find.text("Couldn't load activities"), findsOneWidget);
    repo.fails = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Story time together'), findsOneWidget);
  });

  testWidgets('large text lays out without overflow', (tester) async {
    await open(tester, textScale: 1.6);
    expect(tester.takeException(), isNull);
    expect(find.text('Story time together'), findsOneWidget);
  });
}
