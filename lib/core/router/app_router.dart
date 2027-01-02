import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/activities/presentation/pages/activities_page.dart';
import '../../features/activities/presentation/pages/activity_completion_page.dart';
import '../../features/activities/presentation/pages/activity_page.dart';
import '../../features/activities/presentation/pages/activity_session_page.dart';
import '../../features/assessment/presentation/pages/results_page.dart';
import '../../features/assessment/presentation/pages/questionnaire_page.dart';
import '../../features/auth/presentation/pages/auth_page.dart';
import '../../features/auth/presentation/pages/email_verification_page.dart';
import '../../features/auth/presentation/pages/forgot_password_page.dart';
import '../../features/auth/presentation/pages/reset_password_page.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/providers/password_recovery_provider.dart';
import '../../features/auth/presentation/providers/user_scope.dart';
import '../../features/dashboard/presentation/pages/dashboard_page.dart';
import '../../features/onboarding/presentation/pages/child_profile_page.dart';
import '../../features/onboarding/presentation/pages/consent_page.dart';
import '../../features/onboarding/presentation/pages/intro_page.dart';
import '../../features/profile/data/analytics_consent.dart';
import '../../features/profile/presentation/pages/privacy_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/progress/presentation/pages/progress_page.dart';
import '../../features/splash/presentation/pages/splash_page.dart';
import '../widgets/navigation/nav_tint.dart';
import '../widgets/feedback/connection_screen.dart';
import '../widgets/feedback/not_found_screen.dart';
import 'app_page_transitions.dart';
import 'app_routes.dart';
import 'app_shell.dart';
import 'route_guards.dart';

// ── Router ────────────────────────────────────────────────────────────────────
//
// Route table + a thin `redirect:` that delegates to route_guards.dart. All
// auth/onboarding-step/back-navigation logic lives there — this file should
// stay a plain map of path -> screen. See route_guards.dart's doc comments
// for the guard design.

final appRouterProvider = Provider<GoRouter>((ref) {
  // Registered before _AuthRefreshNotifier so the cache is already cleared
  // when the router re-runs its redirect after a sign-out.
  ref.listen(authProvider, (previous, next) {
    clearOnboardingCacheOnSignOut(ref, next);
    clearUserScopeOnUserChange(ref, previous, next);
    if (previous?.user?.id != next.user?.id) {
      unawaited(syncAnalyticsConsent(ref, next.user?.id));
    }
  });

  return GoRouter(
    initialLocation: AppRoutes.splash,
    // Sheets and dialogs hide the glass tab bar while they're open.
    observers: [PopupTracker()],
    refreshListenable: _AuthRefreshNotifier(ref),
    redirect: (context, state) => evaluateRedirect(ref, state.matchedLocation),
    routes: [
      // ── Signed-out group ──────────────────────────────────────────────────
      GoRoute(
        path: AppRoutes.splash,
        name: 'splash',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const SplashPage()),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        name: 'welcome',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const IntroPage()),
      ),
      GoRoute(
        path: AppRoutes.signUp,
        name: 'sign-up',
        pageBuilder: (context, state) {
          final email = state.uri.queryParameters['email'];
          return fadeThroughPage(
            state,
            AuthPage(email: email, initialIsSignUp: true),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.signIn,
        name: 'sign-in',
        pageBuilder: (context, state) {
          final params = state.uri.queryParameters;
          return fadeThroughPage(
            state,
            AuthPage(
              email: params['email'],
              initialIsSignUp: false,
              passwordWasReset: params['reset'] == 'done',
              sessionExpired: params['session'] == 'expired',
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        name: 'verify-email',
        pageBuilder: (context, state) {
          final params = state.uri.queryParameters;
          return fadeThroughPage(
            state,
            EmailVerificationPage(
              email: params['email'] ?? '',
              sendOnOpen: params['resend'] == '1',
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        name: 'forgot-password',
        pageBuilder: (context, state) => fadeThroughPage(
          state,
          ForgotPasswordPage(email: state.uri.queryParameters['email']),
        ),
      ),
      GoRoute(
        path: AppRoutes.resetPassword,
        name: 'reset-password',
        // Reached only through PasswordRecoveryNotifier, which handles the
        // emailed link itself: the reset code never appears in a route.
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const ResetPasswordPage()),
      ),

      GoRoute(
        path: AppRoutes.connection,
        name: 'connection',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const ConnectionScreen()),
      ),

      // ── Onboarding group ──────────────────────────────────────────────────
      GoRoute(
        path: AppRoutes.onboardingConsent,
        name: 'onboarding-consent',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const ConsentPage()),
      ),
      GoRoute(
        path: AppRoutes.onboardingChildProfile,
        name: 'onboarding-child-profile',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const ChildProfilePage()),
      ),
      GoRoute(
        path: AppRoutes.onboardingAssessment,
        name: 'onboarding-assessment',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const QuestionnairePage()),
      ),
      GoRoute(
        path: AppRoutes.onboardingPriorities,
        name: 'onboarding-priorities',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const ResultsPage()),
      ),

      // ── Authenticated + onboarded: detail routes (no bottom nav) ─────────
      // Pushed on top of the shell rather than nested inside it, so the
      // bottom nav chrome simply isn't part of this screen's tree — the
      // simpler of the two options GoRouter supports here (see FT-003
      // report for the tradeoff).
      GoRoute(
        path: AppRoutes.privacy,
        name: 'privacy',
        pageBuilder: (context, state) => slidePage(state, const PrivacyPage()),
      ),
      GoRoute(
        path: AppRoutes.checkIn,
        name: 'check-in',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const QuestionnairePage(repeat: true)),
      ),
      GoRoute(
        path: AppRoutes.checkInResults,
        name: 'check-in-results',
        pageBuilder: (context, state) =>
            fadeThroughPage(state, const ResultsPage(repeat: true)),
      ),
      GoRoute(
        path: AppRoutes.editChild,
        name: 'edit-child',
        pageBuilder: (context, state) =>
            slidePage(state, const ChildProfilePage(editing: true)),
      ),
      GoRoute(
        path: AppRoutes.practiceDayPattern,
        name: 'practice-day',
        pageBuilder: (context, state) => slidePage(
          state,
          PracticeDayPage(
            day:
                DateTime.tryParse(state.pathParameters['day']!) ??
                DateTime.now(),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.activityPattern,
        name: 'activity',
        pageBuilder: (context, state) => slidePage(
          state,
          ActivityPage(
            activityId: state.pathParameters['activityId']!,
            todaysPick: state.uri.queryParameters['from'] == 'pick',
            recommendationId: state.uri.queryParameters['rec'],
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.activitySessionPattern,
        name: 'activity-session',
        pageBuilder: (context, state) => fadeThroughPage(
          state,
          ActivitySessionPage(
            activityId: state.pathParameters['activityId']!,
            sessionId: state.pathParameters['sessionId']!,
            startedAt:
                DateTime.tryParse(state.uri.queryParameters['started'] ?? '') ??
                DateTime.now(),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.activityCompletionPattern,
        name: 'activity-completion',
        pageBuilder: (context, state) {
          final activityId = state.pathParameters['activityId']!;
          final secs = int.tryParse(state.uri.queryParameters['secs'] ?? '');
          return fadeThroughPage(
            state,
            ActivityCompletionPage(
              activityId: activityId,
              sessionId: state.uri.queryParameters['session'],
              duration: secs == null ? null : Duration(seconds: secs),
            ),
          );
        },
      ),

      // ── Authenticated + onboarded: bottom-nav shell ───────────────────────
      StatefulShellRoute(
        pageBuilder: (context, state, navigationShell) =>
            fadeThroughPage(state, AppShell(navigationShell: navigationShell)),
        navigatorContainerBuilder: (context, navigationShell, children) =>
            FadingBranchContainer(
              currentIndex: navigationShell.currentIndex,
              children: children,
            ),
        branches: [
          StatefulShellBranch(
            observers: [PopupTracker()],
            routes: [
              GoRoute(
                path: AppRoutes.home,
                name: 'home',
                builder: (context, state) => const DashboardPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            observers: [PopupTracker()],
            routes: [
              GoRoute(
                path: AppRoutes.activities,
                name: 'activities',
                builder: (context, state) => const ActivitiesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            observers: [PopupTracker()],
            routes: [
              GoRoute(
                path: AppRoutes.progress,
                name: 'progress',
                builder: (context, state) => const ProgressPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            observers: [PopupTracker()],
            routes: [
              GoRoute(
                path: AppRoutes.profile,
                name: 'profile',
                builder: (context, state) => const ProfilePage(),
              ),
            ],
          ),
        ],
      ),
    ],
    // Unknown AND deprecated routes both land here: nothing in this table
    // references an old path anymore, so any leftover bookmark/hardcoded
    // link to e.g. /dashboard or /parent-signup naturally falls through to
    // this, same as a genuinely unknown path — never a crash.
    errorBuilder: (context, state) => const NotFoundScreen(),
  );
});

// Bridges Riverpod auth state changes into GoRouter's Listenable refresh system
class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier(Ref ref) {
    ref.listen(authProvider, (_, __) => notifyListeners());
    ref.listen(passwordRecoveryProvider, (_, __) => notifyListeners());
  }
}
