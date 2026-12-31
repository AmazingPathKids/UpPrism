import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/providers/password_recovery_provider.dart';
import '../../features/onboarding/data/consent_repository.dart';
import '../services/supabase_service.dart';
import 'app_routes.dart';

// ─── Onboarding step resolver ───────────────────────────────────────────────
//
// Ordered list of onboarding steps (PRD §5 flow: consent → child profile →
// assessment → priorities → home). Each step knows its own redirect target
// and how to check whether the user has satisfied it. This is the single
// source of truth for "what onboarding step is this user on" — both the
// router redirect and (previously duplicated) NavigationService logic now
// go through this.
//
// Two steps (Consent, Priorities) are STUBS today because their backing
// tables don't exist yet (FT-017, FT-034). They always return `true` so
// existing users aren't blocked on a table that doesn't exist — but they
// stay wired into the ordered list rather than being removed, so FT-017/
// FT-034 only need to swap the stub body for a real query, never touch the
// router or the resolver.

/// One onboarding step: where to send the user if it's unmet, and how to
/// check whether they've met it.
///
/// Takes a plain [Ref] (not `WidgetRef`) — this runs inside
/// `appRouterProvider`'s own `Provider<GoRouter>((ref) => ...)` closure,
/// which is not a widget context, so `WidgetRef` isn't available/correct
/// here. `Ref` is Riverpod's context-free read/watch handle and is what
/// this actually needs.
abstract class OnboardingStepCheck {
  const OnboardingStepCheck();

  /// Where to redirect the user if [isSatisfied] returns false.
  String get routePath;

  /// Whether this user has completed this step. Throws when that can't be
  /// checked (offline, server down): "couldn't check" is not "not done", so
  /// the guard shows the connection screen instead of this step.
  Future<bool> isSatisfied(Ref ref, String userId);
}

class ConsentStepCheck extends OnboardingStepCheck {
  const ConsentStepCheck();

  @override
  String get routePath => AppRoutes.onboardingConsent;

  @override
  Future<bool> isSatisfied(Ref ref, String userId) async {
    // Every required acknowledgement, for the current wording. A new
    // ConsentDocument.version sends everyone back here once.
    final accepted = await ref
        .read(consentRepositoryProvider)
        .acceptedTypes(userId);
    return accepted.containsAll(ConsentDocument.required);
  }
}

class ChildProfileStepCheck extends OnboardingStepCheck {
  const ChildProfileStepCheck();

  @override
  String get routePath => AppRoutes.onboardingChildProfile;

  @override
  Future<bool> isSatisfied(Ref ref, String userId) async {
    // Direct Supabase read (RLS-scoped to this user), per the
    // reads-go-direct architecture rule — no backend endpoint for this.
    // FT-018: a child exists for this parent once they hold an active
    // caregiver row; create_child_profile writes both together.
    final response = await SupabaseService.client
        .from('child_caregivers')
        .select('child_id')
        .eq('user_id', userId)
        .eq('is_active', true)
        .limit(1)
        .maybeSingle();
    return response != null;
  }
}

class AssessmentStepCheck extends OnboardingStepCheck {
  const AssessmentStepCheck();

  @override
  String get routePath => AppRoutes.onboardingAssessment;

  @override
  Future<bool> isSatisfied(Ref ref, String userId) async {
    // Done once a check-in is scored: score_assessment sets
    // completed_at (FT-030). Until then the parent stays on the
    // questionnaire, which resumes or finishes their check-in.
    // FT-030: children link to parents through child_caregivers (there
    // is no children.parent_id), the same lookup as the other steps.
    final link = await SupabaseService.client
        .from('child_caregivers')
        .select('child_id')
        .eq('user_id', userId)
        .eq('is_active', true)
        .limit(1)
        .maybeSingle();
    if (link == null) return false;
    final childId = link['child_id'] as String;

    final assessment = await SupabaseService.client
        .from('assessments')
        .select('id')
        .eq('child_id', childId)
        .not('completed_at', 'is', null)
        .limit(1)
        .maybeSingle();
    return assessment != null;
  }
}

class PrioritiesStepCheck extends OnboardingStepCheck {
  const PrioritiesStepCheck();

  @override
  String get routePath => AppRoutes.onboardingPriorities;

  @override
  Future<bool> isSatisfied(Ref ref, String userId) async {
    // FT-070: Home and the tabs stay locked until three focus areas are
    // chosen. Saving them is FT-034; until then nobody passes this step,
    // which is the intended lock.
    final link = await SupabaseService.client
        .from('child_caregivers')
        .select('child_id')
        .eq('user_id', userId)
        .eq('is_active', true)
        .limit(1)
        .maybeSingle();
    if (link == null) return false;
    final rows = await SupabaseService.client
        .from('child_priorities')
        .select('id')
        .eq('child_id', link['child_id'] as String)
        .eq('is_active', true);
    // One active row per rank (1-3).
    return rows.length >= 3;
  }
}

/// Ordered per PRD §5: consent → child profile → assessment → priorities.
const List<OnboardingStepCheck> onboardingSteps = [
  ConsentStepCheck(),
  ChildProfileStepCheck(),
  AssessmentStepCheck(),
  PrioritiesStepCheck(),
];

/// Walks [steps] (defaults to [onboardingSteps]) in order; returns the
/// route path of the first unsatisfied step, or `null` if onboarding is
/// complete. [steps] is a test seam — production code always uses the
/// default; tests inject fake steps to verify the walk-in-order logic
/// without a live Supabase connection.
Future<String?> resolveOnboardingRedirect(
  Ref ref,
  String userId, {
  List<OnboardingStepCheck> steps = onboardingSteps,
}) async {
  for (final step in steps) {
    final satisfied = await step.isSatisfied(ref, userId);
    if (!satisfied) return step.routePath;
  }
  return null;
}

// ─── Onboarding-complete cache ──────────────────────────────────────────────
//
// evaluateRedirectFor runs on EVERY navigation attempt — including a fully
// onboarded user just switching bottom-nav tabs (Home -> Search -> Progress
// -> Profile). Without this, each of those taps would re-run
// ChildProfileStepCheck and AssessmentStepCheck's live Supabase queries, and
// both fail closed (`catch (_) { return false; }`) — so a single transient
// timeout on an ordinary tab switch would bounce an actively-using parent
// straight into /onboarding/child-profile. Nothing about their onboarding
// status changed; the check itself just hiccuped.
//
// Fix: once a userId resolves fully complete, remember that for the rest of
// the session and skip the live walk entirely on subsequent navigations.
// Only the *complete* result is cached — an unmet-step result always stays
// live, since that's exactly where freshness matters (e.g. the moment the
// assessment is saved, the very next navigation needs to see it, not a
// stale "not done").
class OnboardingCompleteCache extends Notifier<Set<String>> {
  @override
  Set<String> build() => {};

  bool isComplete(String userId) => state.contains(userId);

  void markComplete(String userId) {
    if (!state.contains(userId)) state = {...state, userId};
  }

  /// Called wherever onboarding status could actually change for a user:
  /// sign-out (see [clearOnboardingCacheOnSignOut], which clears the whole
  /// cache), a child being created
  /// (child_profile_page.dart), or an assessment being completed
  /// (questionnaire_provider.dart). In the current flows these mostly fire
  /// for a user who wasn't cached as complete yet anyway — you can't have
  /// just created a child if ChildProfileStepCheck was already failing you
  /// into onboarding — this exists to stay correct for flows where that
  /// stops being true (e.g. adding a second child later) rather than
  /// covering a hole in today's flow.
  void invalidate(String userId) {
    if (state.contains(userId)) {
      state = {...state}..remove(userId);
    }
  }

  void clear() {
    if (state.isNotEmpty) state = {};
  }
}

/// Sign-out (or a session that just expired): drop any cached "complete"
/// result so a later sign-in — by this user or another one on the same
/// device — re-verifies live rather than trusting a stale cache entry.
///
/// Called from a `ref.listen(authProvider, ...)` in `appRouterProvider`, not
/// from [evaluateRedirectFor]: the redirect runs during the Router's build,
/// where writing a provider throws.
void clearOnboardingCacheOnSignOut(Ref ref, AppAuthState authState) {
  if (authState.isUnauthenticated) {
    ref.read(onboardingCompleteCacheProvider.notifier).clear();
  }
}

final onboardingCompleteCacheProvider =
    NotifierProvider<OnboardingCompleteCache, Set<String>>(
      OnboardingCompleteCache.new,
    );

/// How long the guard waits for the onboarding checks. The SDK retries each
/// query, and its token refresh, for close to a minute when the server can't
/// be reached.
const onboardingCheckLimit = Duration(seconds: 10);

/// Wraps [resolveOnboardingRedirect] with the cache above: once [userId]
/// has resolved fully complete this session, later calls return `null`
/// immediately without invoking any step's [OnboardingStepCheck.isSatisfied]
/// — see the class doc comment above for why only the complete result is
/// safe to cache.
Future<String?> resolveOnboardingRedirectCached(
  Ref ref,
  String userId, {
  List<OnboardingStepCheck> steps = onboardingSteps,
}) async {
  final cache = ref.read(onboardingCompleteCacheProvider.notifier);
  if (cache.isComplete(userId)) return null;

  final result = await resolveOnboardingRedirect(
    ref,
    userId,
    steps: steps,
  ).timeout(onboardingCheckLimit);
  if (result == null) cache.markComplete(userId);
  return result;
}

// ─── Top-level guard ─────────────────────────────────────────────────────
//
// GoRouter's `redirect:` calls this on every navigation attempt (not just
// once at app start) — it re-reads `authProvider` fresh each call, so a
// session that expires mid-use is re-checked on the very next navigation,
// not cached from an earlier decision.
//
// Order: (1) neutral routes bypass everything, (2) auth check, (3)
// onboarding-step resolver, (4) onboarding-complete users are kept out of
// the onboarding group (back-navigation-into-a-finished-step case).

Future<String?> evaluateRedirect(
  Ref ref,
  String location, {
  // Test seam — see resolveOnboardingRedirect's `steps` param.
  List<OnboardingStepCheck> steps = onboardingSteps,
}) {
  return evaluateRedirectFor(
    ref.read(authProvider),
    ref,
    location,
    steps: steps,
    recovery: ref.read(passwordRecoveryProvider),
  );
}

/// The actual guard logic, taking [authState] explicitly rather than
/// reading `authProvider` internally — this is what makes it testable
/// without a live Supabase session: `authProvider`'s `AuthNotifier`
/// touches `SupabaseService` in its constructor, so it can't be faked via
/// a provider override in a plain `ProviderContainer` test. [evaluateRedirect]
/// (above) is app_router.dart's actual entry point; tests call this
/// directly with a hand-built [AppAuthState].
Future<String?> evaluateRedirectFor(
  AppAuthState authState,
  Ref ref,
  String location, {
  List<OnboardingStepCheck> steps = onboardingSteps,
  PasswordRecovery recovery = PasswordRecovery.none,
}) async {
  // A reset link opened the app (FT-015): stay on /reset-password until
  // the parent is done there, whatever the session does meanwhile. The
  // link signs them in, and without this they'd be sent Home instead.
  if (recovery != PasswordRecovery.none) {
    return location == AppRoutes.resetPassword ? null : AppRoutes.resetPassword;
  }

  // Deep-link/token-carrying routes: Supabase's own SDK validates the
  // token: this router never trusts a route parameter as identity, and
  // never redirects into or out of these based on session state. See the
  // "Deep links" section of the FT-003 ticket / this file's doc comment.
  if (AppRoutes.neutral.contains(location)) return null;

  // Auth state hasn't resolved yet (app just started) — let /splash render
  // rather than guessing; it re-evaluates the instant authProvider settles
  // because this whole callback re-runs on every authProvider change
  // (see _AuthRefreshNotifier in app_router.dart).
  if (authState.isUnknown) return null;

  final isAuthenticated = authState.isAuthenticated;

  // ── 1. Auth check ────────────────────────────────────────────────────
  if (!isAuthenticated) {
    // No provider writes in here: GoRouter runs the redirect while the
    // Router widget builds, and Riverpod throws on a write during build.
    // The sign-out cache clear lives in [clearOnboardingCacheOnSignOut].
    if (AppRoutes.signedOutGroup.contains(location)) return null;
    return authState.sessionExpired
        ? AppRoutes.signInSessionExpired
        : AppRoutes.signIn;
  }

  // Authenticated from here on.
  final userId = authState.user!.id;

  // Nothing is on screen until the first redirect finishes, so the splash
  // never waits on the server. It heads Home itself, and stays up while the
  // checks below run.
  if (location == AppRoutes.splash) return null;

  // Reached from a failed check below. GoRouter runs the guard again on the
  // page it was sent to, so checking here would double the wait; the screen
  // rechecks and leaves by itself.
  if (location == AppRoutes.connection) return null;

  // ── 2. Onboarding-step resolver ──────────────────────────────────────
  final String? firstUnmet;
  try {
    firstUnmet = await resolveOnboardingRedirectCached(
      ref,
      userId,
      steps: steps,
    );
  } catch (_) {
    // Still closed: no guarded screen opens until the checks succeed.
    return AppRoutes.connection;
  }

  // Authenticated user hit a signed-out-only screen (sign-in/sign-up/
  // welcome/forgot-password) — route them into the app instead of showing
  // them the auth form again.
  if (AppRoutes.authOnly.contains(location)) {
    return firstUnmet ?? AppRoutes.home;
  }

  if (firstUnmet != null) {
    // Already exactly on the step they need — render it.
    if (location == firstUnmet) return null;
    // The child's profile stays open from the check-in ("Not now" on
    // Before you start), so the parent can step back and fix details.
    if (firstUnmet == AppRoutes.onboardingAssessment &&
        location == AppRoutes.onboardingChildProfile) {
      return null;
    }
    // Anything else — an earlier (already-completed) onboarding route hit
    // via back navigation, a later onboarding route they haven't reached
    // yet, or any authenticated+onboarded route — forward to the actual
    // unmet step. This is what makes back navigation unable to skip
    // consent or re-show a finished step: the guard re-evaluates on every
    // navigation attempt and always wins.
    return firstUnmet;
  }

  // ── 3. Onboarding complete: keep users out of the onboarding group ──
  if (AppRoutes.onboardingGroup.contains(location)) {
    return AppRoutes.home;
  }

  return null; // allow: /home, /activities, /progress, /profile, /activity/*, ...
}
