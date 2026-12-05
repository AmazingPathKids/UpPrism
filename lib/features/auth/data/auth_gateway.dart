import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config/app_config.dart';
import '../../../core/services/supabase_service.dart';
import '../domain/auth_failure.dart';
import 'provider_nonce.dart';

/// What happened after Create account.
enum SignUpOutcome {
  /// A code was emailed; the parent must enter it before continuing.
  needsVerification,

  /// Email confirmation is off for this environment: already signed in.
  signedIn,
}

/// What happened after Continue with Google / Apple.
enum ProviderOutcome {
  /// First time this Google or Apple account was used: a new UpPrism
  /// account.
  signedUp,

  /// An existing account (same provider before, or the same verified
  /// email).
  signedIn,

  /// The parent closed the Google or Apple sheet. Not an error (A-05).
  cancelled,
}

/// The email/password auth calls the sign-up, sign-in and verify screens
/// make. Screens depend on this rather than on Supabase directly so they
/// can be widget-tested with a fake (see test/features/auth/).
///
/// Every method throws [AuthFailure] (never a raw provider error) on
/// failure.
abstract class AuthGateway {
  Future<SignUpOutcome> signUp({
    required String name,
    required String email,
    required String password,
  });

  /// Checks the 6-digit code from the sign-up email. On success the parent
  /// is signed in.
  Future<void> verifySignupCode({required String email, required String code});

  /// Emails a fresh sign-up code.
  Future<void> resendSignupCode({required String email});

  Future<void> signIn({required String email, required String password});

  /// Native Google sign-in exchanged for a Supabase session (FT-012).
  /// Throws [AuthFailure.providerFailed] (A-06) or [AuthFailure.network].
  Future<ProviderOutcome> signInWithGoogle();

  /// Native Sign in with Apple exchanged for a Supabase session (FT-013).
  /// iOS only. Same failures as [signInWithGoogle].
  Future<ProviderOutcome> signInWithApple();

  String? get currentUserId;
}

final authGatewayProvider = Provider<AuthGateway>((_) => SupabaseAuthGateway());

class SupabaseAuthGateway implements AuthGateway {
  GoTrueClient get _auth => SupabaseService.auth;

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on AuthFailure {
      rethrow;
    } on AuthException catch (e) {
      throw AuthFailure.fromAuthException(e);
    } catch (_) {
      throw AuthFailure.network;
    }
  }

  Future<void> _storeToken(Session? session) async {
    if (session != null) await ApiClient.setToken(session.accessToken);
  }

  @override
  Future<SignUpOutcome> signUp({
    required String name,
    required String email,
    required String password,
  }) {
    return _guard(() async {
      final res = await _auth.signUp(
        email: email.trim(),
        password: password,
        // The profiles row is created by the handle_new_user trigger from
        // this metadata (supabase/migrations/20260925000000_*).
        data: {'full_name': name.trim()},
      );

      // With confirmations on, Supabase doesn't error for an address that
      // is already registered and confirmed: it returns a placeholder user
      // with no identities and sends no email (so the address can't be
      // probed). Treat that as A-04 rather than sending the parent to a
      // code that will never arrive.
      final user = res.user;
      if (user != null && (user.identities?.isEmpty ?? false)) {
        throw AuthFailure.accountMayExist;
      }

      if (res.session != null) {
        await _storeToken(res.session);
        return SignUpOutcome.signedIn;
      }
      return SignUpOutcome.needsVerification;
    });
  }

  @override
  Future<void> verifySignupCode({required String email, required String code}) {
    return _guard(() async {
      final res = await _auth.verifyOTP(
        email: email.trim(),
        token: code,
        type: OtpType.signup,
      );
      await _storeToken(res.session);
    });
  }

  @override
  Future<void> resendSignupCode({required String email}) {
    return _guard(() async {
      await _auth.resend(type: OtpType.signup, email: email.trim());
    });
  }

  @override
  Future<void> signIn({required String email, required String password}) {
    return _guard(() async {
      final res = await _auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      await _storeToken(res.session);
    });
  }

  @override
  Future<ProviderOutcome> signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    // A fresh nonce per attempt. initialize() only stores its config on
    // iOS and Android, so calling it again for each attempt is safe.
    final nonce = ProviderNonce.generate();
    final String idToken;
    try {
      await google.initialize(
        // iOS needs its own client ID; Android is identified by package
        // name + signing SHA-1 and ignores this.
        clientId: Platform.isIOS ? AppConfig.googleIosClientId : null,
        // The web client ID is the audience Supabase checks the token for.
        serverClientId: AppConfig.googleWebClientId,
        nonce: nonce.hashed,
      );
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw AuthFailure.providerFailed;
      idToken = token;
    } on GoogleSignInException catch (e) {
      final failure = googleFailureFor(e);
      if (failure == null) return ProviderOutcome.cancelled;
      debugPrint('Google sign-in failed: ${e.code.name}');
      throw failure;
    } on AuthFailure {
      rethrow;
    } catch (e) {
      debugPrint('Google sign-in failed: ${e.runtimeType}: $e');
      throw AuthFailure.providerFailed;
    }

    try {
      // Only the ID token is sent: no Google access token is requested,
      // so there's none to store. Supabase's session is the only one kept.
      final res = await _auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        nonce: nonce.raw,
      );
      await _storeToken(res.session);
      return isNewUser(res.user)
          ? ProviderOutcome.signedUp
          : ProviderOutcome.signedIn;
    } on AuthRetryableFetchException catch (e) {
      debugPrint('Google token exchange could not reach Supabase: $e');
      throw AuthFailure.network;
    } on AuthException catch (e) {
      debugPrint(
        'Supabase rejected the Google token: '
        '${e.code ?? e.statusCode} ${e.message}',
      );
      throw AuthFailure.providerFailed;
    } catch (e) {
      debugPrint('Google sign-in failed after Supabase: ${e.runtimeType}: $e');
      throw AuthFailure.network;
    } finally {
      // Drop the Google SDK's own signed-in state so it isn't a second
      // session alongside Supabase's (and the next attempt can pick a
      // different account).
      try {
        await google.signOut();
      } catch (_) {}
    }
  }

  @override
  Future<ProviderOutcome> signInWithApple() async {
    final nonce = ProviderNonce.generate();
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: nonce.hashed,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      final failure = appleFailureFor(e.code);
      if (failure == null) return ProviderOutcome.cancelled;
      debugPrint('Apple sign-in failed: ${e.code.name} ${e.message}');
      throw failure;
    } catch (e) {
      debugPrint('Apple sign-in failed: ${e.runtimeType}: $e');
      throw AuthFailure.providerFailed;
    }

    final idToken = credential.identityToken;
    if (idToken == null) {
      debugPrint('Apple sign-in returned no identity token');
      throw AuthFailure.providerFailed;
    }

    final AuthResponse res;
    try {
      res = await _auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: nonce.raw,
      );
      await _storeToken(res.session);
    } on AuthRetryableFetchException catch (e) {
      debugPrint('Apple token exchange could not reach Supabase: $e');
      throw AuthFailure.network;
    } on AuthException catch (e) {
      debugPrint(
        'Supabase rejected the Apple token: '
        '${e.code ?? e.statusCode} ${e.message}',
      );
      throw AuthFailure.providerFailed;
    } catch (e) {
      debugPrint('Apple sign-in failed after Supabase: ${e.runtimeType}: $e');
      throw AuthFailure.network;
    }

    await _saveAppleName(res.user, credential);
    return isNewUser(res.user)
        ? ProviderOutcome.signedUp
        : ProviderOutcome.signedIn;
  }

  /// Apple only sends the name on the very first authorization and it
  /// isn't in the ID token, so Supabase never sees it. Save it to the
  /// user's metadata; a trigger copies it into profiles.display_name
  /// (supabase/migrations/20261205000000_*). Best effort: a failure here
  /// shouldn't undo a successful sign-in.
  Future<void> _saveAppleName(
    User? user,
    AuthorizationCredentialAppleID credential,
  ) async {
    final name = appleFullName(credential.givenName, credential.familyName);
    if (user == null || name == null) return;
    final existing = user.userMetadata?['full_name'];
    if (existing is String && existing.trim().isNotEmpty) return;
    try {
      await _auth.updateUser(UserAttributes(data: {'full_name': name}));
    } catch (e) {
      debugPrint('Could not save the Apple name: ${e.runtimeType}: $e');
    }
  }

  @override
  String? get currentUserId {
    try {
      return SupabaseService.currentUser?.id;
    } catch (_) {
      return null;
    }
  }
}

/// Maps a Google SDK error to what the parent sees. `null` means the
/// parent backed out: return quietly (Security & Access A-05).
@visibleForTesting
AuthFailure? googleFailureFor(GoogleSignInException e) {
  switch (e.code) {
    case GoogleSignInExceptionCode.canceled:
      return null;
    case GoogleSignInExceptionCode.interrupted:
    case GoogleSignInExceptionCode.uiUnavailable:
    case GoogleSignInExceptionCode.clientConfigurationError:
    case GoogleSignInExceptionCode.providerConfigurationError:
    case GoogleSignInExceptionCode.userMismatch:
    case GoogleSignInExceptionCode.unknownError:
      return AuthFailure.providerFailed;
  }
}

/// Maps a Sign in with Apple error to what the parent sees. `null` means
/// the parent backed out: return quietly (Security & Access A-05).
@visibleForTesting
AuthFailure? appleFailureFor(AuthorizationErrorCode code) {
  if (code == AuthorizationErrorCode.canceled) return null;
  return AuthFailure.providerFailed;
}

/// "Given Family" from whatever parts Apple sent, or `null` when it sent
/// none (every sign-in after the first).
@visibleForTesting
String? appleFullName(String? givenName, String? familyName) {
  final name = [givenName, familyName]
      .map((part) => part?.trim() ?? '')
      .where((part) => part.isNotEmpty)
      .join(' ');
  return name.isEmpty ? null : name;
}

/// Supabase doesn't say whether an ID-token sign-in created the user, so
/// treat it as new when the account was created moments before this
/// sign-in. Only used to label analytics (sign-up vs sign-in).
@visibleForTesting
bool isNewUser(User? user) {
  if (user == null) return false;
  final created = DateTime.tryParse(user.createdAt);
  final lastSignIn = DateTime.tryParse(user.lastSignInAt ?? '');
  if (created == null || lastSignIn == null) return false;
  return lastSignIn.difference(created).abs() < const Duration(seconds: 30);
}
