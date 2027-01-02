import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/core/theme/app_colors.dart';
import 'package:upprism/core/theme/theme_provider.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/auth/domain/auth_failure.dart';
import 'package:upprism/features/profile/data/account_repository.dart';
import 'package:upprism/features/profile/data/child_export.dart';
import 'package:upprism/features/profile/data/practice_reminder.dart';
import 'package:upprism/features/onboarding/domain/models/child_model.dart';
import 'package:upprism/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:upprism/features/profile/presentation/pages/profile_page.dart';
import 'package:upprism/features/progress/data/assessment_history_repository.dart';

import '../auth/fake_auth_gateway.dart';
import 'fake_calendar_gateway.dart';
import '../../helpers/a11y.dart';

class _FakeAccount implements AccountRepository {
  int calls = 0;
  Object? failure;

  @override
  Future<void> deleteAccount() async {
    calls++;
    if (failure != null) throw failure!;
  }
}

class _FakeExport implements ChildExportRepository {
  final asked = <String>[];
  Object? failure;

  @override
  Future<Map<String, dynamic>> export(String childId) async {
    asked.add(childId);
    if (failure != null) throw failure!;
    return {
      'format': 'upprism.child_export.v1',
      'child': {'name': 'Maya'},
      'questionnaires': [],
      'activities': [],
    };
  }
}

void main() {
  late FakeAuthGateway auth;
  late _FakeAccount account;
  late _FakeExport exporter;
  late FakeCalendarGateway calendar;
  late List<(String, Map<String, dynamic>)> shared;
  final mailed = <Uri>[];
  var mailOpens = true;

  Future<ProviderContainer> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    auth = FakeAuthGateway();
    account = _FakeAccount();
    exporter = _FakeExport();
    calendar = FakeCalendarGateway();
    shared = [];
    final container = ProviderContainer(
      overrides: [
        childExportRepositoryProvider.overrideWithValue(exporter),
        calendarGatewayProvider.overrideWithValue(calendar),
        practiceOwnerProvider.overrideWithValue('user-1'),
        shareFileProvider.overrideWithValue((bytes, name, origin) async {
          shared.add((
            name,
            jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
          ));
          return true;
        }),
        mailLauncherProvider.overrideWithValue((uri) async {
          mailed.add(uri);
          return mailOpens;
        }),
        authGatewayProvider.overrideWithValue(auth),
        accountRepositoryProvider.overrideWithValue(account),
        assessmentHistoryProvider.overrideWith(
          (ref, id) async =>
              const AssessmentHistory(scored: [], unfinished: []),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(childNotifierProvider.notifier)
        .setChild(
          ChildModel(
            id: 'child-1',
            parentId: 'user-1',
            name: 'Maya',
            dateOfBirth: DateTime(now.year - 2, now.month - 8, 1),
            gender: '',
            ageGroup: '2-3',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final router = GoRouter(
      initialLocation: AppRoutes.profile,
      routes: [
        GoRoute(
          path: AppRoutes.profile,
          builder: (_, _) => const ProfilePage(),
        ),
        GoRoute(
          path: AppRoutes.progress,
          builder: (_, _) => const Text('PROGRESS'),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          // The system sheet on Android is a material_ui one.
          localizationsDelegates: ui_kit.GlobalMaterialLocalizations.delegates,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('FT-059 a11y probe', (tester) async {
    mockDeviceStorage();
    await pump(tester);
    await tester.pumpAndSettle();
    await expectAccessible(tester);
  });
  testWidgets('shows the sections, email and appearance', (tester) async {
    await pump(tester);
    expect(find.text('Your account'), findsOneWidget);
    expect(find.text('priya@example.com'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Original, System'), findsOneWidget);
    expect(find.text('Questionnaire history'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('Appearance switches to Dark', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Dark'));
    await tester.pumpAndSettle();
    expect(container.read(themeNotifierProvider).themeMode, AppThemeMode.dark);
  });

  testWidgets('choosing Ocean themes this child and the row shows it', (
    tester,
  ) async {
    final container = await pump(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('theme-sprout')), findsOneWidget);
    expect(find.byKey(const ValueKey('mode-system')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('theme-ocean')));
    await tester.pumpAndSettle();
    expect(
      container.read(themeNotifierProvider).familyOverrides['child-1'],
      ThemeFamily.ocean,
    );
    expect(container.read(activeColorSchemeProvider).family, ThemeFamily.ocean);
    Navigator.of(tester.element(find.text('Theme'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Ocean, System'), findsOneWidget);
  });

  testWidgets('Password emails a link to the signed-in address', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Password'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send the link'));
    await tester.pumpAndSettle();
    expect(auth.lastResetEmail, 'priya@example.com');
    expect(find.textContaining('Link sent to'), findsOneWidget);
  });

  testWidgets('Questionnaire history opens Progress on Development', (
    tester,
  ) async {
    final container = await pump(tester);
    await tester.tap(find.text('Questionnaire history'));
    await tester.pumpAndSettle();
    expect(find.text('PROGRESS'), findsOneWidget);
    expect(container.read(progressOpensDevelopmentProvider), isTrue);
  });

  Future<void> holdDelete(WidgetTester tester, Duration hold) async {
    final button = find.byKey(const ValueKey('delete-account'));
    await tester.dragUntilVisible(
      button,
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    await tester.pump(hold);
    await tester.pump(hold);
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> openDeleteAccount(WidgetTester tester) =>
      holdDelete(tester, const Duration(milliseconds: 800));

  Future<void> typePassword(WidgetTester tester, String text) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('delete-account-password')),
        matching: find.byType(EditableText),
      ),
      text,
    );
    await tester.pump();
  }

  group('Practice reminder (SCRUM-128)', () {
    Future<void> open(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Practice reminder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Practice reminder'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks only when opened, adds the slot, then turns off', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Off'), findsOneWidget);
      expect(calendar.asked, 0);

      await open(tester);
      expect(calendar.asked, 1);
      expect(find.text('Family (iCloud)'), findsOneWidget);
      expect(find.text('Turn off'), findsNothing);
      await tester.tap(find.text('Add to calendar'));
      await tester.pumpAndSettle();
      expect(calendar.events.values.single.calendarId, 'family');
      expect(calendar.events.values.single.hour, 17);
      expect(find.text('5:00 PM'), findsOneWidget);

      await open(tester);
      await tester.tap(find.text('Turn off'));
      await tester.pumpAndSettle();
      expect(calendar.events, isEmpty);
      expect(find.text('Off'), findsOneWidget);
    });

    testWidgets('changing the calendar leaves one event', (tester) async {
      await pump(tester);
      await open(tester);
      await tester.tap(find.text('Add to calendar'));
      await tester.pumpAndSettle();
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('practice-calendar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work (Google)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(calendar.events.values.single.calendarId, 'work');
    });

    testWidgets('without access it points to Settings', (tester) async {
      await pump(tester);
      calendar.allowed = false;
      await open(tester);
      expect(find.text('Add to calendar'), findsNothing);
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(calendar.settingsOpened, 1);
    });

    testWidgets('a failed add says so and stays Off', (tester) async {
      await pump(tester);
      await open(tester);
      calendar.createFails = true;
      await tester.tap(find.text('Add to calendar'));
      await tester.pumpAndSettle();
      expect(find.textContaining("couldn't change your calendar"), findsOne);
      expect(calendar.events, isEmpty);
    });
  });

  group('Download data (FT-077)', () {
    Future<void> tapDownload(WidgetTester tester) async {
      final row = find.byKey(const ValueKey('download-data'));
      await tester.dragUntilVisible(
        row,
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(find.text("Download Maya's data"), findsOneWidget);
      await tester.tap(find.text("Download Maya's data"));
      await tester.pumpAndSettle();
    }

    testWidgets('exports this child and hands the file to the share sheet', (
      tester,
    ) async {
      await pump(tester);
      await tapDownload(tester);
      expect(exporter.asked, ['child-1']);
      expect(shared, hasLength(1));
      expect(
        shared.single.$1,
        matches(RegExp(r'^upprism-maya-\d{4}-\d{2}-\d{2}\.json$')),
      );
      expect(shared.single.$2['child'], {'name': 'Maya'});
    });

    testWidgets('a failed export shares nothing and says so', (tester) async {
      await pump(tester);
      exporter.failure = Exception('offline');
      await tapDownload(tester);
      expect(shared, isEmpty);
      expect(
        find.text(
          "We couldn't create your export right now. Please try again later.",
        ),
        findsOneWidget,
      );
    });
  });

  test('file names are safe and dated', () {
    expect(
      exportFileName('Maya', DateTime(2026, 12, 15)),
      'upprism-maya-2026-12-15.json',
    );
    expect(
      exportFileName(' Zoë Ann ', DateTime(2026, 1, 2)),
      'upprism-zo-ann-2026-01-02.json',
    );
    expect(exportFileName('', DateTime(2026, 1, 2)), 'upprism-2026-01-02.json');
  });

  group('Delete account', () {
    testWidgets('letting go early opens nothing', (tester) async {
      await pump(tester);
      await holdDelete(tester, const Duration(milliseconds: 400));
      expect(find.text('Delete your account?'), findsNothing);
    });

    testWidgets('the right password counts down, then deletes', (tester) async {
      await pump(tester);
      await openDeleteAccount(tester);
      expect(find.text('Delete your account?'), findsOneWidget);
      expect(find.textContaining("Maya's profile"), findsOneWidget);
      // Only Cancel: the password field confirms.
      expect(find.text('Delete account'), findsNothing);

      await typePassword(tester, 'secret');
      // Nothing until typing pauses.
      await tester.pump(const Duration(milliseconds: 300));
      expect(auth.signInCalls, 0);
      await tester.pump(const Duration(milliseconds: 600));
      expect(auth.signInCalls, 1);
      expect(auth.lastSignInEmail, 'priya@example.com');
      await tester.pump();
      expect(find.text('Deleting in 3…'), findsOneWidget);
      expect(account.calls, 0);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(account.calls, 1);
      expect(auth.signOutCalls, 1);
      expect(find.text('Delete your account?'), findsNothing);
    });

    testWidgets('Cancel during the countdown deletes nothing', (tester) async {
      await pump(tester);
      await openDeleteAccount(tester);
      await typePassword(tester, 'secret');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Deleting in 3…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-account-cancel')));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(account.calls, 0);
      expect(find.text('Delete your account?'), findsNothing);
    });

    testWidgets('a wrong password or a failure deletes nothing', (
      tester,
    ) async {
      await pump(tester);
      await openDeleteAccount(tester);

      auth.signInFailure = AuthFailure.wrongCredentials;
      await typePassword(tester, 'nope');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text("That's not your password."), findsOneWidget);
      expect(account.calls, 0);

      auth.signInFailure = null;
      account.failure = Exception('offline');
      await typePassword(tester, 'secret');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(account.calls, 1);
      expect(find.textContaining('nothing was removed'), findsOneWidget);
      expect(find.text('Delete your account?'), findsOneWidget);
      expect(auth.signOutCalls, 0);
    });

    testWidgets('a Google account confirms with Google, no password', (
      tester,
    ) async {
      await pump(tester);
      auth.provider = 'google';
      await openDeleteAccount(tester);
      expect(
        find.byKey(const ValueKey('delete-account-password')),
        findsNothing,
      );
      expect(auth.googleCalls, 1);
      expect(find.text('Deleting in 3…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-account-cancel')));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(account.calls, 0);
    });
  });

  group('Help and support', () {
    Future<void> openHelp(WidgetTester tester) async {
      mailed.clear();
      PackageInfo.setMockInitialValues(
        appName: 'UpPrism',
        packageName: 'app',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      await pump(tester);
      final row = find.byKey(const ValueKey('help-support'));
      await tester.dragUntilVisible(
        row,
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    testWidgets('Email us opens the mail app to support', (tester) async {
      mailOpens = true;
      await openHelp(tester);
      expect(find.text('Is UpPrism a diagnosis?'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('help-email-us')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('help-email-us')));
      await tester.pumpAndSettle();
      expect(mailed.single.scheme, 'mailto');
      expect(mailed.single.path, supportEmail);
      expect(mailed.single.query, contains('subject=UpPrism%20help'));
      expect(find.byKey(const ValueKey('support-email')), findsNothing);
    });

    testWidgets('with no mail app it shows the address to copy', (
      tester,
    ) async {
      mailOpens = false;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await openHelp(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('help-email-us')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('help-email-us')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-email')), findsOneWidget);
      expect(find.text('Copy email address'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('help-email-us')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('help-email-us')));
      await tester.pumpAndSettle();
      expect(find.text('Copied'), findsOneWidget);
      expect(copied, supportEmail);
    });
  });
}
