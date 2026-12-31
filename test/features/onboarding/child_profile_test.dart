// FT-018: Create child profile.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:upprism/core/monitoring/analytics_service.dart';
import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/features/assessment/presentation/widgets/assessment_intro_sheet.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/onboarding/data/child_repository.dart';
import 'package:upprism/features/onboarding/domain/models/child_model.dart';
import 'package:upprism/features/onboarding/presentation/pages/child_profile_page.dart';
import 'package:upprism/features/onboarding/presentation/providers/onboarding_provider.dart';

import 'package:upprism/features/assessment/data/assessment_repository.dart';

import '../auth/fake_auth_gateway.dart';

class _FakeChildren implements ChildRepository {
  final List<NewChild> created = [];
  Completer<void>? gate;
  bool fail = false;

  @override
  Future<String> create(NewChild child) async {
    created.add(child);
    if (gate != null) await gate!.future;
    if (fail) throw Exception('timeout');
    return child.id;
  }

  @override
  Future<AssessmentEligibility> eligibility(String childId) =>
      throw UnimplementedError();

  final List<NewChild> updated = [];

  @override
  Future<void> update(NewChild child) async {
    updated.add(child);
    if (fail) throw Exception('timeout');
  }

  final List<String> deleted = [];

  @override
  Future<void> delete(String childId) async {
    deleted.add(childId);
    if (fail) throw Exception('timeout');
  }
}

class _FakeAssessments implements AssessmentRepository {
  @override
  Future<List<String>> savePriorities({
    required String assessmentId,
    required List<String> domains,
  }) async => domains;

  final List<String> started = [];

  @override
  Future<StartedAssessment> start(String childId) async {
    started.add(childId);
    return StartedAssessment(
      id: 'draft-1',
      questionBankVersionId: 'bank-v1',
      scoringVersionId: 'scoring-v1',
      childAgeMonths: 30,
      startedAt: DateTime(2026, 12, 8),
    );
  }

  @override
  Future<DateTime> saveResponse({
    required String assessmentId,
    required String questionId,
    required int score,
  }) async => DateTime(2026);

  @override
  Future<Map<String, int>> responses(String assessmentId) async => {};

  @override
  Future<SubmittedAssessment> submit({
    required String assessmentId,
    required String questionBankVersionId,
    required String scoringVersionId,
    required Map<String, int> answers,
  }) => throw UnimplementedError();

  @override
  Future<List<DomainResult>> score(String assessmentId) =>
      throw UnimplementedError();
  @override
  Future<AssessmentResults?> latestResults() async => null;
}

class _Host {
  final children = _FakeChildren();
  final assessments = _FakeAssessments();
  final gateway = FakeAuthGateway();
  DateTime? nextDob;
  late final ProviderContainer container;

  /// Set to open the Edit form for this child instead of the create form.
  ChildModel? editing;

  Widget build() {
    final router = GoRouter(
      initialLocation: editing == null
          ? AppRoutes.onboardingChildProfile
          : AppRoutes.editChild,
      routes: [
        GoRoute(
          path: AppRoutes.onboardingChildProfile,
          builder: (_, _) =>
              ChildProfilePage(pickDate: (_, _) async => nextDob),
        ),
        GoRoute(
          path: AppRoutes.editChild,
          builder: (_, _) => ChildProfilePage(
            editing: true,
            pickDate: (_, _) async => nextDob,
          ),
        ),
        GoRoute(
          path: AppRoutes.profile,
          builder: (_, _) => const Text('PROFILE'),
        ),
        GoRoute(path: AppRoutes.home, builder: (_, _) => const Text('HOME')),
        GoRoute(
          path: AppRoutes.onboardingAssessment,
          builder: (_, _) => const Text('CHECK-IN INTRO'),
        ),
        GoRoute(
          path: AppRoutes.signIn,
          builder: (_, _) => const Text('SIGN IN'),
        ),
      ],
    );
    container = ProviderContainer(
      overrides: [
        childRepositoryProvider.overrideWithValue(children),
        assessmentRepositoryProvider.overrideWithValue(assessments),
        authGatewayProvider.overrideWithValue(gateway),
        // Not enabled, so nothing is sent.
        analyticsServiceProvider.overrideWithValue(AnalyticsService()),
      ],
    );
    if (editing != null) {
      container.read(childNotifierProvider.notifier).setChild(editing!);
    }
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        // The system sheet on Android is a material_ui one.
        localizationsDelegates: ui_kit.GlobalMaterialLocalizations.delegates,
      ),
    );
  }
}

DateTime _yearsMonthsAgo(int years, int months) {
  final now = DateTime.now();
  return DateTime(now.year - years, now.month - months, 1);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _fill(
  WidgetTester tester,
  _Host host, {
  String? name = 'Maya',
  DateTime? dob,
  String? relationship = 'Mother',
}) async {
  if (name != null) {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('child-name')),
        matching: find.byType(EditableText),
      ),
      name,
    );
    await tester.pump();
  }
  if (dob != null) {
    host.nextDob = dob;
    await _tap(tester, find.byKey(const ValueKey('child-dob')));
  }
  if (relationship != null) await _tap(tester, find.text(relationship));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ChildAge', () {
    final today = DateTime(2026, 12, 6);

    test('whole years and months', () {
      final age = ChildAge.of(DateTime(2024, 3, 6), today)!;
      expect((age.years, age.months), (2, 9));
      expect(age.label, '2 years, 9 months');
    });

    test('a month is not complete until the day comes round', () {
      final age = ChildAge.of(DateTime(2024, 3, 7), today)!;
      expect((age.years, age.months), (2, 8));
    });

    test('singular units', () {
      expect(ChildAge.of(DateTime(2025, 12, 6), today)!.label, '1 year');
      expect(
        ChildAge.of(DateTime(2025, 11, 6), today)!.label,
        '1 year, 1 month',
      );
      expect(ChildAge.of(DateTime(2026, 7, 6), today)!.label, '5 months');
    });

    test('future dates are invalid', () {
      expect(ChildAge.of(DateTime(2026, 12, 7), today), isNull);
    });

    test('supported ages are 1 to 5', () {
      expect(ChildAge.of(DateTime(2026, 1, 1), today)!.isSupported, isFalse);
      expect(ChildAge.of(DateTime(2025, 12, 6), today)!.isSupported, isTrue);
      expect(ChildAge.of(DateTime(2020, 12, 7), today)!.isSupported, isTrue);
      expect(ChildAge.of(DateTime(2020, 12, 6), today)!.isSupported, isFalse);
    });
  });

  group('child profile screen', () {
    testWidgets('empty form shows required errors and saves nothing', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Continue'));

      expect(find.text('This field is required.'), findsNWidgets(3));
      expect(host.children.created, isEmpty);
    });

    testWidgets('a valid date of birth confirms the age live', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(tester, host, dob: _yearsMonthsAgo(2, 3), relationship: null);

      expect(
        find.text(
          'Maya is 2 years, 3 months. Their questions will match this age.',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('an unsupported age is explained and blocks saving', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(tester, host, dob: _yearsMonthsAgo(6, 1));
      expect(
        find.text('This version currently supports children ages 1 to 5.'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Continue'));
      expect(host.children.created, isEmpty);
      expect(find.text('CHECK-IN INTRO'), findsNothing);
    });

    testWidgets('gender is optional and offers Prefer not to say', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();
      expect(find.text('Prefer not to say'), findsOneWidget);

      await _fill(tester, host, dob: _yearsMonthsAgo(3, 0));
      await _tap(tester, find.text('Continue'));

      final saved = host.children.created.single;
      expect(saved.gender, isNull);
      expect(saved.relationship, CaregiverRelationship.mother);
      expect(saved.preferredName, 'Maya');
      await _tap(tester, find.text('Start questionnaire'));
      expect(find.text('CHECK-IN INTRO'), findsOneWidget);
    });

    testWidgets('a save stores the child by id and routes to the check-in', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(
        tester,
        host,
        dob: _yearsMonthsAgo(4, 2),
        relationship: 'Father',
      );
      await _tap(tester, find.text('Prefer not to say'));
      await _tap(tester, find.text('Continue'));

      final saved = host.children.created.single;
      expect(saved.gender, ChildGender.preferNotToSay);
      expect(host.container.read(childNotifierProvider)?.id, saved.id);
      await _tap(tester, find.text('Start questionnaire'));
      expect(find.text('CHECK-IN INTRO'), findsOneWidget);
    });

    testWidgets('a second tap while saving creates nothing new', (
      tester,
    ) async {
      final host = _Host();
      host.children.gate = Completer<void>();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(tester, host, dob: _yearsMonthsAgo(2, 0));
      final button = find.text('Continue');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();

      expect(host.children.created, hasLength(1));
      host.children.gate!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a failed save keeps the form and retries with the same id', (
      tester,
    ) async {
      final host = _Host();
      host.children.fail = true;
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(tester, host, dob: _yearsMonthsAgo(2, 0));
      await _tap(tester, find.text('Continue'));
      expect(
        find.text(
          'We couldn\'t save this yet. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Maya'), findsOneWidget);

      host.children.fail = false;
      await _tap(tester, find.text('Continue'));
      expect(host.children.created, hasLength(2));
      expect(host.children.created[0].id, host.children.created[1].id);
      await _tap(tester, find.text('Start questionnaire'));
      expect(find.text('CHECK-IN INTRO'), findsOneWidget);
    });

    testWidgets('Back leaves onboarding and saves nothing', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tap(tester, find.bySemanticsLabel('Back'));

      expect(host.gateway.signOutCalls, 1);
      expect(host.children.created, isEmpty);
      expect(find.text('SIGN IN'), findsOneWidget);
    });
  });

  group('edit child profile', () {
    ChildModel maya({String relationship = 'mother'}) {
      final dob = _yearsMonthsAgo(2, 4);
      return ChildModel(
        id: 'child-1',
        parentId: 'user-1',
        name: 'Maya',
        dateOfBirth: dob,
        gender: 'girl',
        ageGroup: '2-3',
        relationship: relationship,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
    }

    testWidgets('opens prefilled with Save changes', (tester) async {
      final host = _Host()..editing = maya();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      expect(find.text('Edit details'), findsOneWidget);
      expect(find.text('Maya'), findsOneWidget);
      expect(find.text('Save changes'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
      expect(
        find.text(
          'Maya is 2 years, 4 months. Her questions will match this age.',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('saves the same child and updates it everywhere', (
      tester,
    ) async {
      final host = _Host()..editing = maya();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(
        tester,
        host,
        name: 'Mia',
        dob: _yearsMonthsAgo(3, 1),
        relationship: 'Guardian',
      );
      await _tap(tester, find.text('Save changes'));

      final saved = host.children.updated.single;
      expect(saved.id, 'child-1');
      expect(saved.preferredName, 'Mia');
      expect(saved.gender, ChildGender.girl);
      expect(saved.relationship, CaregiverRelationship.guardian);
      expect(host.children.created, isEmpty);

      final active = host.container.read(childNotifierProvider)!;
      expect(
        (active.id, active.name, active.relationship),
        ('child-1', 'Mia', 'guardian'),
      );
      expect(active.dateOfBirth, saved.dateOfBirth);
      expect(find.text('PROFILE'), findsOneWidget);
    });

    testWidgets('an unsupported date of birth is not saved', (tester) async {
      final host = _Host()..editing = maya();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(
        tester,
        host,
        name: null,
        dob: _yearsMonthsAgo(6, 1),
        relationship: null,
      );
      await _tap(tester, find.text('Save changes'));

      expect(
        find.text('This version currently supports children ages 1 to 5.'),
        findsOneWidget,
      );
      expect(host.children.updated, isEmpty);
      expect(host.container.read(childNotifierProvider)!.name, 'Maya');
    });

    testWidgets('a failed save keeps the edits and the old child', (
      tester,
    ) async {
      final host = _Host()..editing = maya();
      host.children.fail = true;
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _fill(tester, host, name: 'Mia', relationship: null);
      await _tap(tester, find.text('Save changes'));

      expect(
        find.text(
          'We couldn\'t save this yet. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Mia'), findsOneWidget);
      expect(host.container.read(childNotifierProvider)!.name, 'Maya');
    });

    testWidgets(
      'Delete asks for the name, then deletes and forgets the child',
      (tester) async {
        final host = _Host()..editing = maya();
        await tester.pumpWidget(host.build());
        await tester.pumpAndSettle();

        await _tap(tester, find.byKey(const ValueKey('delete-child')));
        expect(find.text("Delete Maya's profile?"), findsOneWidget);
        expect(find.textContaining("can't be undone"), findsOneWidget);

        // Not until the name is typed.
        await tester.tap(find.byKey(const ValueKey('delete-child-go')));
        await tester.pumpAndSettle();
        expect(host.children.deleted, isEmpty);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('delete-child-confirm')),
            matching: find.byType(EditableText),
          ),
          ' maya ',
        );
        await tester.pump();
        await _tap(tester, find.byKey(const ValueKey('delete-child-go')));

        expect(host.children.deleted, ['child-1']);
        expect(host.container.read(childNotifierProvider), isNull);
        expect(find.text('HOME'), findsOneWidget);
      },
    );

    testWidgets('Cancel and a failed delete keep the child', (tester) async {
      final host = _Host()..editing = maya();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tap(tester, find.byKey(const ValueKey('delete-child')));
      await _tap(tester, find.text('Cancel'));
      expect(host.children.deleted, isEmpty);

      host.children.fail = true;
      await _tap(tester, find.byKey(const ValueKey('delete-child')));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('delete-child-confirm')),
          matching: find.byType(EditableText),
        ),
        'Maya',
      );
      await tester.pump();
      await _tap(tester, find.byKey(const ValueKey('delete-child-go')));
      expect(
        find.textContaining("Couldn't delete the profile"),
        findsOneWidget,
      );
      expect(host.container.read(childNotifierProvider)?.id, 'child-1');
    });

    testWidgets('a legacy relationship must be chosen again', (tester) async {
      final host = _Host()..editing = maya(relationship: 'parent');
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Save changes'));
      expect(find.text('This field is required.'), findsOneWidget);
      expect(host.children.updated, isEmpty);
    });

    testWidgets('Back returns to Profile and stays signed in', (tester) async {
      final host = _Host()..editing = maya();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tap(tester, find.bySemanticsLabel('Back'));

      expect(host.gateway.signOutCalls, 0);
      expect(host.children.updated, isEmpty);
      expect(find.text('PROFILE'), findsOneWidget);
    });
  });

  group('before you start (FT-021)', () {
    Future<_Host> saveNewChild(WidgetTester tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();
      await _fill(tester, host, dob: _yearsMonthsAgo(2, 3));
      await _tap(tester, find.text('Girl'));
      await _tap(tester, find.text('Continue'));
      return host;
    }

    testWidgets('opens over the saved profile and explains the check-in', (
      tester,
    ) async {
      await saveNewChild(tester);

      expect(find.text('Before you start'), findsOneWidget);
      expect(
        find.text('Here\'s what to expect in Maya\'s questionnaire.'),
        findsOneWidget,
      );
      for (final t in ['Not yet', 'Sometimes', 'Consistently']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('Most days, on her own'), findsOneWidget);
      expect(find.textContaining('isn\'t a diagnosis'), findsOneWidget);
      expect(
        find.textContaining('take it again any time from Progress'),
        findsOneWidget,
      );
      for (final word in ['daily', 'weekly', 'every day', 'schedule']) {
        expect(find.textContaining(word), findsNothing);
      }
      expect(find.text('CHECK-IN INTRO'), findsNothing);
    });

    testWidgets('Start goes to the check-in and is remembered', (tester) async {
      final host = await saveNewChild(tester);
      await _tap(tester, find.text('Start questionnaire'));

      expect(find.text('CHECK-IN INTRO'), findsOneWidget);
      final id = host.children.created.single.id;
      expect(await AssessmentIntroSeen.get(id), isTrue);
      // FT-023: the draft is created and held for the questionnaire.
      expect(host.assessments.started, [id]);
      expect(host.container.read(activeAssessmentProvider)?.id, 'draft-1');
    });

    testWidgets('Not now stays on the profile, signed in, child kept', (
      tester,
    ) async {
      final host = await saveNewChild(tester);
      await _tap(tester, find.text('Not now'));

      expect(host.gateway.signOutCalls, 0);
      expect(host.children.created, hasLength(1));
      expect(find.text('SIGN IN'), findsNothing);
      expect(find.text('Start questionnaire'), findsNothing);
      final id = host.children.created.single.id;
      expect(await AssessmentIntroSeen.get(id), isFalse);
      expect(host.assessments.started, isEmpty);
    });

    testWidgets('Continue again after Not now updates, not a second child', (
      tester,
    ) async {
      final host = await saveNewChild(tester);
      await _tap(tester, find.text('Not now'));
      await _tap(tester, find.text('Continue'));

      expect(host.children.created, hasLength(1));
      expect(host.children.updated, hasLength(1));
      expect(find.text('Start questionnaire'), findsOneWidget);
    });
  });
}
