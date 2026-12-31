// Opening the app when the server can't be reached: the splash shows, then
// the connection screen, never a blank page or an onboarding step.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/core/router/route_guards.dart';
import 'package:upprism/core/theme/theme_provider.dart';
import 'package:upprism/core/widgets/feedback/connection_screen.dart';
import 'package:upprism/features/auth/presentation/providers/auth_provider.dart';
import 'package:upprism/features/splash/presentation/pages/splash_page.dart';

final _authed = AppAuthState(
  status: AuthStatus.authenticated,
  user: const User(
    id: 'user-1',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-12-29T00:00:00Z',
  ),
);

class _Step extends OnboardingStepCheck {
  final Future<bool> Function() check;
  const _Step(this.check);
  @override
  String get routePath => AppRoutes.onboardingConsent;
  @override
  Future<bool> isSatisfied(Ref ref, String userId) => check();
}

void main() {
  group('guard', () {
    late ProviderContainer container;
    late Ref ref;
    setUp(() {
      container = ProviderContainer();
      ref = container.read(Provider((ref) => ref));
    });
    tearDown(() => container.dispose());

    Future<String?> go(String location, Future<bool> Function() check) =>
        evaluateRedirectFor(_authed, ref, location, steps: [_Step(check)]);
    Future<bool> down() async => throw Exception('offline');

    test('failed checks go to the connection screen, not a step', () async {
      expect(await go(AppRoutes.home, down), AppRoutes.connection);
      expect(await go(AppRoutes.signIn, down), AppRoutes.connection);
      expect(await go(AppRoutes.onboardingConsent, down), AppRoutes.connection);
    });

    test('the connection screen opens without checking again', () async {
      var checks = 0;
      Future<bool> count() async => ++checks > 0;
      expect(await go(AppRoutes.connection, count), isNull);
      expect(checks, 0);
    });

    test('signed out, the connection screen sends to sign in', () async {
      expect(
        await evaluateRedirectFor(
          const AppAuthState(status: AuthStatus.unauthenticated),
          ref,
          AppRoutes.connection,
        ),
        AppRoutes.signIn,
      );
    });
  });

  testWidgets('leaves by itself when the session refreshes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final auth = AuthNotifier.seeded(_authed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          startupPreferencesProvider.overrideWithValue(prefs),
          authProvider.overrideWith((_) => auth),
          connectionCheckProvider.overrideWithValue(() async {}),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: AppRoutes.connection,
            routes: [
              GoRoute(
                path: AppRoutes.connection,
                builder: (_, __) => const ConnectionScreen(),
              ),
              GoRoute(
                path: AppRoutes.home,
                builder: (_, __) => const Text('HOME'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ConnectionScreen), findsOneWidget);

    auth.clearError(); // any authenticated state change
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('splash shows while checks hang, then the connection screen; '
      'Try again gets through', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_intro_seen': true});
    final prefs = await SharedPreferences.getInstance();
    var online = false;
    final steps = [
      _Step(() => online ? Future.value(true) : Completer<bool>().future),
    ];
    final routerProvider = Provider<GoRouter>(
      (ref) => GoRouter(
        initialLocation: AppRoutes.splash,
        redirect: (_, state) => evaluateRedirectFor(
          ref.read(authProvider),
          ref,
          state.matchedLocation,
          steps: steps,
        ),
        routes: [
          GoRoute(
            path: AppRoutes.splash,
            builder: (_, __) => const SplashPage(),
          ),
          GoRoute(
            path: AppRoutes.connection,
            builder: (_, __) => const ConnectionScreen(),
          ),
          GoRoute(path: AppRoutes.home, builder: (_, __) => const Text('HOME')),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          startupPreferencesProvider.overrideWithValue(prefs),
          authProvider.overrideWith((_) => AuthNotifier.seeded(_authed)),
          connectionCheckProvider.overrideWith(
            (ref) => () async {
              await resolveOnboardingRedirectCached(
                ref,
                'user-1',
                steps: steps,
              );
            },
          ),
        ],
        child: Consumer(
          builder: (_, ref, __) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SplashPage), findsOneWidget);

    await tester.pump(onboardingCheckLimit);
    await tester.pumpAndSettle();
    expect(find.byType(ConnectionScreen), findsOneWidget);

    // Still down: the button comes back.
    await tester.tap(find.text('Try again'));
    await tester.pump(onboardingCheckLimit);
    await tester.pumpAndSettle();
    expect(find.byType(ConnectionScreen), findsOneWidget);

    online = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
  });
}
