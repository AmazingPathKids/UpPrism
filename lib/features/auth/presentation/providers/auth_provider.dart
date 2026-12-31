import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/services/auth_service.dart';
import '../../data/sign_out_intent.dart';
import '../../../../core/services/supabase_service.dart';

// ── Auth Status ──────────────────────────────────────────────────────────────

enum AuthStatus { unknown, authenticated, unauthenticated }

// ── App Auth State (named AppAuthState to avoid collision with supabase's AuthState) ──

class AppAuthState {
  final AuthStatus status;
  final User? user;
  final String? error;
  final bool isLoading;

  /// Signed out by Supabase rather than by the parent (revoked or expired
  /// session): the guard sends them to sign-in with A-07. Cleared by the
  /// next sign-in or sign-out.
  final bool sessionExpired;

  const AppAuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.error,
    this.isLoading = false,
    this.sessionExpired = false,
  });

  bool get isAuthenticated => status == AuthStatus.authenticated;
  bool get isUnauthenticated => status == AuthStatus.unauthenticated;
  bool get isUnknown => status == AuthStatus.unknown;

  AppAuthState copyWith({
    AuthStatus? status,
    User? user,
    String? error,
    bool? isLoading,
    bool? sessionExpired,
    bool clearError = false,
    bool clearUser = false,
  }) {
    return AppAuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      error: clearError ? null : (error ?? this.error),
      isLoading: isLoading ?? this.isLoading,
      sessionExpired: sessionExpired ?? this.sessionExpired,
    );
  }
}

// ── Auth Notifier ────────────────────────────────────────────────────────────

class AuthNotifier extends StateNotifier<AppAuthState> {
  StreamSubscription<AuthState>? _authSubscription;

  AuthNotifier() : super(const AppAuthState()) {
    _init();
  }

  /// Starts from [initial] without touching Supabase.
  @visibleForTesting
  AuthNotifier.seeded(super.initial);

  void _init() {
    final currentUser = AuthService.currentUser;
    if (currentUser != null) {
      state = state.copyWith(
        status: AuthStatus.authenticated,
        user: currentUser,
      );
    } else {
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        sessionExpired: SignOutIntent.restoreFailed,
      );
      SignOutIntent.restoreFailed = false;
    }

    // Errors here are failed background refreshes; the SDK keeps retrying.
    _authSubscription = SupabaseService.authStateChanges.listen(
      onAuthEvent,
      onError: (Object _) {},
    );
  }

  /// One auth event from Supabase. Public so tests can drive it.
  void onAuthEvent(AuthState event) {
    final user = event.session?.user;
    if (user != null) {
      state = state.copyWith(
        status: AuthStatus.authenticated,
        user: user,
        isLoading: false,
        sessionExpired: false,
        clearError: true,
      );
      return;
    }
    final asked = event.event == AuthChangeEvent.signedOut
        ? SignOutIntent.consume()
        : true;
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      isLoading: false,
      sessionExpired: state.isAuthenticated && !asked,
      clearUser: true,
      clearError: true,
    );
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await AuthService.signUp(
        email: email,
        password: password,
        fullName: fullName,
      );
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      rethrow;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await AuthService.signIn(email: email, password: password);
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: _friendlyAuthError(e));
      rethrow;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> signOut() async {
    state = state.copyWith(isLoading: true);
    await AuthService.signOut();
  }

  Future<void> resetPassword(String email) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await AuthService.resetPassword(email);
      state = state.copyWith(isLoading: false);
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      rethrow;
    }
  }

  void clearError() => state = state.copyWith(clearError: true);

  String _friendlyAuthError(AuthException e) {
    if (e.message.contains('Invalid login credentials')) {
      return 'Incorrect email or password. Please try again.';
    }
    if (e.message.contains('Email not confirmed')) {
      return 'Please verify your email before signing in.';
    }
    if (e.message.contains('User already registered')) {
      return 'An account with this email already exists.';
    }
    return e.message;
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}

// ── Providers ────────────────────────────────────────────────────────────────

final authProvider = StateNotifierProvider<AuthNotifier, AppAuthState>(
  (ref) => AuthNotifier(),
);

final currentUserProvider = Provider<User?>(
  (ref) => ref.watch(authProvider).user,
);

final authReadyProvider = Provider<bool>(
  (ref) => !ref.watch(authProvider).isUnknown,
);