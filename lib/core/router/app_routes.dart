/// Every route path in the app, as a single source of truth — used by both
/// app_router.dart (route table) and route_guards.dart (guard logic), so
/// the two can never drift out of sync on a typo'd string literal.
class AppRoutes {
  AppRoutes._();

  // ─── Signed-out group ───────────────────────────────────────────────────
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const signUp = '/sign-up';
  static const signIn = '/sign-in';

  /// Sign in with "Your session expired" (A-07) above the form.
  static const signInSessionExpired = '/sign-in?session=expired';
  static const verifyEmail = '/verify-email';
  static const forgotPassword = '/forgot-password';
  static const resetPassword = '/reset-password';

  /// Reachable only while unauthenticated — an authenticated user landing
  /// here is redirected into their onboarding step / home instead.
  static const Set<String> authOnly = {welcome, signUp, signIn, forgotPassword};

  /// Never redirected to or from, regardless of auth state. These carry
  /// their own token-based access control (Supabase deep links), not the
  /// session-based guard — see route_guards.dart.
  static const Set<String> neutral = {verifyEmail, resetPassword};

  static const Set<String> signedOutGroup = {
    splash,
    welcome,
    signUp,
    signIn,
    verifyEmail,
    forgotPassword,
    resetPassword,
  };

  // ─── Onboarding group (authenticated, onboarding incomplete) ───────────
  static const onboardingConsent = '/onboarding/consent';
  static const onboardingChildProfile = '/onboarding/child-profile';
  static const onboardingAssessment = '/onboarding/assessment';
  static const onboardingPriorities = '/onboarding/priorities';

  static const Set<String> onboardingGroup = {
    onboardingConsent,
    onboardingChildProfile,
    onboardingAssessment,
    onboardingPriorities,
  };

  // ─── Authenticated + onboarded group ────────────────────────────────────
  static const home = '/home';
  static const activities = '/activities';
  static const progress = '/progress';
  static const profile = '/profile';
  static const editChild = '/child/edit';

  /// One day of the practice calendar on Progress.
  static String practiceDay(DateTime day) =>
      '/practice/${day.year}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
  static const practiceDayPattern = '/practice/:day';

  /// A repeat check-in (FT-052), outside onboarding: the questionnaire,
  /// then its results.
  static const privacy = '/privacy';
  static const checkIn = '/check-in';
  static const checkInResults = '/check-in/results';

  /// [todaysPick] labels the detail screen "Today's pick";
  /// [recommendationId] links the session to the pick it came from.
  static String activity(
    String activityId, {
    bool todaysPick = false,
    String? recommendationId,
  }) {
    final query = [
      if (todaysPick) 'from=pick',
      if (recommendationId != null) 'rec=$recommendationId',
    ];
    return '/activity/$activityId${query.isEmpty ? '' : '?${query.join('&')}'}';
  }

  static String activityCompletion(
    String activityId, {
    String? sessionId,
    Duration? duration,
  }) {
    final query = [
      if (sessionId != null) 'session=$sessionId',
      if (duration != null) 'secs=${duration.inSeconds}',
    ];
    return '/activity/$activityId/completion'
        '${query.isEmpty ? '' : '?${query.join('&')}'}';
  }

  /// Guided session (FT-044); [startedAt] drives the timer.
  static String activitySession(
    String activityId,
    String sessionId,
    DateTime startedAt,
  ) =>
      '/activity/$activityId/session/$sessionId'
      '?started=${Uri.encodeQueryComponent(startedAt.toUtc().toIso8601String())}';
  static const activityPattern = '/activity/:activityId';
  static const activitySessionPattern =
      '/activity/:activityId/session/:sessionId';
  static const activityCompletionPattern = '/activity/:activityId/completion';

  /// Shown to a signed-in parent when the server can't be reached to check
  /// where they belong (see route_guards.dart).
  static const connection = '/connection';

  static const notFound = '/not-found';
}
