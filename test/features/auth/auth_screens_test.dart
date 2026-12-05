// FT-011: Create account, Sign in (A-02 path only) and Verify email;
// FT-012: Continue with Google on both tabs. All
// driven through a fake AuthGateway so no Supabase is involved.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:upprism/core/monitoring/analytics_backend.dart';
import 'package:upprism/core/monitoring/analytics_service.dart';
import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/auth/domain/auth_failure.dart';
import 'package:upprism/features/auth/presentation/pages/auth_page.dart';
import 'package:upprism/features/auth/presentation/pages/email_verification_page.dart';

import 'fake_auth_gateway.dart';

class _RecordingBackend implements AnalyticsBackend {
  final List<String> events = [];
  @override
  Future<void> capture(String event, Map<String, Object?> properties) async =>
      events.add(event);
  @override
  Future<void> identify(String userId) async {}
  @override
  Future<void> reset() async {}
}

class _Host {
  final FakeAuthGateway gateway = FakeAuthGateway();
  final _RecordingBackend analytics = _RecordingBackend();
  late final GoRouter router;

  Widget build(String initial, {double textScale = 1.0}) {
    router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: AppRoutes.signUp, builder: (_, _) => const AuthPage()),
        GoRoute(
          path: AppRoutes.signIn,
          builder: (_, _) => const AuthPage(initialIsSignUp: false),
        ),
        GoRoute(
          path: AppRoutes.verifyEmail,
          builder: (_, s) => EmailVerificationPage(
            email: s.uri.queryParameters['email'] ?? '',
            sendOnOpen: s.uri.queryParameters['resend'] == '1',
          ),
        ),
        GoRoute(path: AppRoutes.home, builder: (_, _) => const Text('HOME')),
      ],
    );
    return ProviderScope(
      overrides: [
        authGatewayProvider.overrideWithValue(gateway),
        analyticsServiceProvider.overrideWithValue(
          AnalyticsService(backend: analytics)..enable(),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    );
  }

  String get location =>
      router.routerDelegate.currentConfiguration.uri.toString();
}

Future<void> _fillSignUp(
  WidgetTester tester, {
  String name = 'Sam Parent',
  String email = 'sam@example.com',
  String password = 'goodpass1',
  String? confirm,
}) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('signup-name')),
      matching: find.byType(EditableText),
    ),
    name,
  );
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('signup-email')),
      matching: find.byType(EditableText),
    ),
    email,
  );
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('signup-password')),
      matching: find.byType(EditableText),
    ),
    password,
  );
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('signup-confirm')),
      matching: find.byType(EditableText),
    ),
    confirm ?? password,
  );
  await tester.pump();
}

Future<void> _tapPrimary(WidgetTester tester, String label) async {
  // The tab pill and the button share the label; the button is the last.
  final button = find.text(label).last;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('Create account', () {
    testWidgets(
      'empty submit shows every field error inline and calls nothing',
      (tester) async {
        final host = _Host();
        await tester.pumpWidget(host.build(AppRoutes.signUp));
        await tester.pumpAndSettle();

        await _tapPrimary(tester, 'Create account');

        expect(find.text('Please enter your name.'), findsOneWidget);
        expect(find.text('Please enter your email address.'), findsOneWidget);
        expect(find.text('Please choose a password.'), findsOneWidget);
        expect(find.text('Please type your password again.'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(host.gateway.signUpCalls, 0);
      },
    );

    testWidgets('short and mismatched passwords are caught before sending', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await _fillSignUp(tester, password: 'short', confirm: 'shorter');
      await _tapPrimary(tester, 'Create account');

      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      expect(find.text('The passwords don’t match.'), findsOneWidget);
      expect(host.gateway.signUpCalls, 0);
    });

    testWidgets('success goes to the code screen for that email', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await _fillSignUp(tester);
      await _tapPrimary(tester, 'Create account');
      await tester.pumpAndSettle();

      expect(host.location, '${AppRoutes.verifyEmail}?email=sam%40example.com');
      expect(find.text('Verify your email'), findsOneWidget);
      expect(
        find.textContaining('sam@example.com', findRichText: true),
        findsOneWidget,
      );
      expect(host.analytics.events, contains('signup_started'));
    });

    testWidgets('a second tap while sending does not create a second account', (
      tester,
    ) async {
      final host = _Host()..gateway.pendingSignUp = Completer<SignUpOutcome>();
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await _fillSignUp(tester);
      await _tapPrimary(tester, 'Create account');
      await tester.tap(find.text('Create account').last, warnIfMissed: false);
      await tester.pump();

      expect(host.gateway.signUpCalls, 1);
      host.gateway.pendingSignUp!.complete(SignUpOutcome.needsVerification);
      await tester.pumpAndSettle();
    });

    testWidgets('A-04 shows under the email field, not as a pop-up', (
      tester,
    ) async {
      final host = _Host()..gateway.signUpFailure = AuthFailure.accountMayExist;
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await _fillSignUp(tester);
      await _tapPrimary(tester, 'Create account');
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.accountMayExist.message), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(host.location, AppRoutes.signUp);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signUp, textScale: 2.0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _tapPrimary(tester, 'Create account');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Tab switch', () {
    testWidgets('pill slides and the form cross-fades instead of snapping', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      final pill = find.byType(AnimatedAlign);
      final startX = tester.getCenter(pill).dx;
      await tester.tap(find.text('Sign in').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Mid-way: the pill is between the halves and both forms are on
      // screen, fading.
      final midX = tester
          .getCenter(
            find.descendant(
              of: pill,
              matching: find.byType(FractionallySizedBox),
            ),
          )
          .dx;
      expect(midX, greaterThan(startX));
      expect(find.byKey(const ValueKey('signup-name')), findsOneWidget);
      expect(find.byKey(const ValueKey('signin-email')), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('signup-name')), findsNothing);
      expect(find.byKey(const ValueKey('signin-email')), findsOneWidget);
      expect(find.text('Forgot password?'), findsOneWidget);
    });

    testWidgets('with reduce motion on, the switch is immediate', (
      tester,
    ) async {
      final host = _Host();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign in').first);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('signup-name')), findsNothing);
      expect(find.byKey(const ValueKey('signin-email')), findsOneWidget);
    });
  });

  group('Sign in', () {
    testWidgets(
      'an unverified email (A-02) goes to the code screen and sends a code',
      (tester) async {
        final host = _Host()
          ..gateway.signInFailure = AuthFailure.emailNotVerified;
        await tester.pumpWidget(host.build(AppRoutes.signIn));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('signin-email')),
            matching: find.byType(EditableText),
          ),
          'sam@example.com',
        );
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('signin-password')),
            matching: find.byType(EditableText),
          ),
          'whatever1',
        );
        await _tapPrimary(tester, 'Sign in');
        await tester.pumpAndSettle();

        expect(host.location, startsWith(AppRoutes.verifyEmail));
        expect(find.text('Verify your email'), findsOneWidget);
        expect(host.gateway.resendCalls, 1);
      },
    );

    testWidgets('wrong credentials (A-01) show inline', (tester) async {
      final host = _Host()
        ..gateway.signInFailure = AuthFailure.wrongCredentials;
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('signin-email')),
          matching: find.byType(EditableText),
        ),
        'sam@example.com',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('signin-password')),
          matching: find.byType(EditableText),
        ),
        'nope1234',
      );
      await _tapPrimary(tester, 'Sign in');
      await tester.pumpAndSettle();

      expect(find.text('Email or password is incorrect.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('Verify email', () {
    const route = '${AppRoutes.verifyEmail}?email=sam%40example.com';

    testWidgets(
      'Verify is disabled until all six digits are in; resend waits',
      (tester) async {
        final host = _Host();
        await tester.pumpWidget(host.build(route));
        await tester.pump();

        await tester.enterText(find.byType(TextField), '123');
        await tester.pump();
        await tester.tap(find.text('Verify'), warnIfMissed: false);
        await tester.pump();
        expect(host.gateway.verifiedCodes, isEmpty);
        expect(find.textContaining('Resend in 1:00'), findsOneWidget);

        await tester.pump(const Duration(seconds: 61));
        expect(find.text('Resend code'), findsOneWidget);
      },
    );

    testWidgets(
      'a wrong code shows A-03 under the boxes; the right one goes Home',
      (tester) async {
        final host = _Host();
        await tester.pumpWidget(host.build(route));
        await tester.pump();

        await tester.enterText(find.byType(TextField), '000000');
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
        expect(
          find.text(AuthFailure.wrongOrExpiredCode.message),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);

        // Typing again clears it.
        await tester.enterText(find.byType(TextField), '123456');
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
        expect(host.location, AppRoutes.home);
        expect(host.analytics.events, contains('signup_completed'));
      },
    );

    testWidgets('five misses lock the boxes for a minute', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(route));
      await tester.pump();

      for (var i = 0; i < EmailVerificationPage.maxAttempts; i++) {
        await tester.enterText(find.byType(TextField), '00000$i');
        await tester.pump();
        await tester.pump();
      }
      expect(find.textContaining('Too many tries'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

      // Still locked: another attempt isn't sent.
      final sent = host.gateway.verifiedCodes.length;
      expect(sent, EmailVerificationPage.maxAttempts);

      await tester.pump(
        EmailVerificationPage.lockDuration + const Duration(seconds: 2),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      expect(find.textContaining('Too many tries'), findsNothing);
    });

    testWidgets('Resend sends a new code and restarts the wait', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(route));
      await tester.pump(const Duration(seconds: 61));

      await tester.tap(find.text('Resend code'));
      await tester.pump();
      await tester.pump();
      expect(host.gateway.resendCalls, 1);
      expect(
        find.text('We sent a new code. Check your inbox.'),
        findsOneWidget,
      );
      expect(find.textContaining('Resend in'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
    });

    testWidgets('"Use a different email" goes back to Create account', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(route));
      await tester.pump();

      await tester.tap(find.text('Use a different email'));
      await tester.pumpAndSettle();
      expect(host.location, AppRoutes.signUp);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(route, textScale: 2.0));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 61));
    });
  });

  group('Continue with Google', () {
    Future<_Host> open(WidgetTester tester, String route) async {
      final host = _Host();
      await tester.pumpWidget(host.build(route));
      await tester.pumpAndSettle();
      return host;
    }

    Future<void> tapGoogle(WidgetTester tester) async {
      final button = find.text('Continue with Google');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }

    for (final route in [AppRoutes.signUp, AppRoutes.signIn]) {
      testWidgets('signs in and goes Home from $route', (tester) async {
        final host = await open(tester, route);

        await tapGoogle(tester);
        await tester.pumpAndSettle();

        expect(host.gateway.googleCalls, 1);
        expect(host.location, AppRoutes.home);
        expect(host.analytics.events, contains('signin_completed'));
      });
    }

    testWidgets('a brand-new Google account is recorded as a sign-up', (
      tester,
    ) async {
      final host = _Host()..gateway.googleOutcome = ProviderOutcome.signedUp;
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await tapGoogle(tester);
      await tester.pumpAndSettle();

      expect(host.location, AppRoutes.home);
      expect(host.analytics.events, contains('signup_completed'));
      expect(host.analytics.events, isNot(contains('signin_completed')));
    });

    testWidgets('cancelling returns quietly and Google can be tried again', (
      tester,
    ) async {
      final host = _Host()..gateway.googleOutcome = ProviderOutcome.cancelled;
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await tapGoogle(tester);
      await tester.pumpAndSettle();

      expect(host.location, AppRoutes.signIn);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('cancel'), findsNothing);
      expect(find.text(AuthFailure.providerFailed.message), findsNothing);

      await tapGoogle(tester);
      await tester.pumpAndSettle();
      expect(host.gateway.googleCalls, 2);
    });

    testWidgets('a provider failure (A-06) shows inline and can be retried', (
      tester,
    ) async {
      final host = _Host()..gateway.googleFailure = AuthFailure.providerFailed;
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await tapGoogle(tester);
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.providerFailed.message), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(host.location, AppRoutes.signIn);

      host.gateway
        ..googleFailure = null
        ..googleOutcome = ProviderOutcome.signedIn;
      await tapGoogle(tester);
      await tester.pumpAndSettle();
      expect(host.location, AppRoutes.home);
    });

    testWidgets('no connection shows the network message', (tester) async {
      final host = _Host()..gateway.googleFailure = AuthFailure.network;
      await tester.pumpWidget(host.build(AppRoutes.signUp));
      await tester.pumpAndSettle();

      await tapGoogle(tester);
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.network.message), findsOneWidget);
      expect(host.location, AppRoutes.signUp);
    });

    testWidgets('a second tap while Google is open starts nothing else', (
      tester,
    ) async {
      final host = _Host()
        ..gateway.pendingGoogle = Completer<ProviderOutcome>();
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await tapGoogle(tester);
      await tester.tap(find.text('Continue with Google'), warnIfMissed: false);
      await tester.pump();
      expect(host.gateway.googleCalls, 1);

      // The email form is locked too while Google is in flight.
      await _tapPrimary(tester, 'Sign in');
      expect(host.gateway.signInCalls, 0);

      host.gateway.pendingGoogle!.complete(ProviderOutcome.cancelled);
      await tester.pumpAndSettle();
    });
  });

  group('Continue with Apple', () {
    final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);

    Future<_Host> open(WidgetTester tester, String route, [_Host? host]) async {
      host ??= _Host();
      await tester.pumpWidget(host.build(route));
      await tester.pumpAndSettle();
      return host;
    }

    Future<void> tapApple(WidgetTester tester) async {
      final button = find.text('Continue with Apple');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }

    testWidgets('is not offered off iOS', (tester) async {
      for (final route in [AppRoutes.signUp, AppRoutes.signIn]) {
        await open(tester, route);
        expect(find.text('Continue with Apple'), findsNothing);
        expect(find.text('Continue with Google'), findsOneWidget);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final route in [AppRoutes.signUp, AppRoutes.signIn]) {
      testWidgets('signs in and goes Home from $route', (tester) async {
        final host = await open(tester, route);

        await tapApple(tester);
        await tester.pumpAndSettle();

        expect(host.gateway.appleCalls, 1);
        expect(host.gateway.googleCalls, 0);
        expect(host.location, AppRoutes.home);
        expect(host.analytics.events, contains('signin_completed'));
      }, variant: iOS);
    }

    testWidgets('a brand-new Apple account is recorded as a sign-up', (
      tester,
    ) async {
      final host = await open(
        tester,
        AppRoutes.signUp,
        _Host()..gateway.appleOutcome = ProviderOutcome.signedUp,
      );

      await tapApple(tester);
      await tester.pumpAndSettle();

      expect(host.location, AppRoutes.home);
      expect(host.analytics.events, contains('signup_completed'));
      expect(host.analytics.events, isNot(contains('signin_completed')));
    }, variant: iOS);

    testWidgets('cancelling returns quietly and Apple can be tried again', (
      tester,
    ) async {
      final host = await open(
        tester,
        AppRoutes.signIn,
        _Host()..gateway.appleOutcome = ProviderOutcome.cancelled,
      );

      await tapApple(tester);
      await tester.pumpAndSettle();

      expect(host.location, AppRoutes.signIn);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(AuthFailure.providerFailed.message), findsNothing);

      await tapApple(tester);
      await tester.pumpAndSettle();
      expect(host.gateway.appleCalls, 2);
    }, variant: iOS);

    testWidgets('a provider failure (A-06) shows inline and can be retried', (
      tester,
    ) async {
      final host = await open(
        tester,
        AppRoutes.signIn,
        _Host()..gateway.appleFailure = AuthFailure.providerFailed,
      );

      await tapApple(tester);
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.providerFailed.message), findsOneWidget);
      expect(host.location, AppRoutes.signIn);

      host.gateway.appleFailure = null;
      await tapApple(tester);
      await tester.pumpAndSettle();
      expect(host.location, AppRoutes.home);
    }, variant: iOS);

    testWidgets('no connection shows the network message', (tester) async {
      final host = await open(
        tester,
        AppRoutes.signUp,
        _Host()..gateway.appleFailure = AuthFailure.network,
      );

      await tapApple(tester);
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.network.message), findsOneWidget);
      expect(host.location, AppRoutes.signUp);
    }, variant: iOS);

    testWidgets('while Apple is open, Google and Apple start nothing else', (
      tester,
    ) async {
      final host = await open(
        tester,
        AppRoutes.signIn,
        _Host()..gateway.pendingApple = Completer<ProviderOutcome>(),
      );

      await tapApple(tester);
      await tester.tap(find.text('Continue with Apple'), warnIfMissed: false);
      await tester.tap(find.text('Continue with Google'), warnIfMissed: false);
      await tester.pump();
      expect(host.gateway.appleCalls, 1);
      expect(host.gateway.googleCalls, 0);

      host.gateway.pendingApple!.complete(ProviderOutcome.cancelled);
      await tester.pumpAndSettle();
    }, variant: iOS);
  });
}
