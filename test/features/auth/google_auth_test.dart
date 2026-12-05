// FT-012: the pieces of the Google flow that don't need the platform SDK.
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/auth/data/provider_nonce.dart';
import 'package:upprism/features/auth/domain/auth_failure.dart';

User _user({required String createdAt, String? lastSignInAt}) => User(
  id: 'u1',
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: createdAt,
  lastSignInAt: lastSignInAt,
);

void main() {
  group('ProviderNonce', () {
    test('the provider gets sha256 of the raw value Supabase gets', () {
      final nonce = ProviderNonce.generate();
      expect(nonce.hashed, sha256.convert(nonce.raw.codeUnits).toString());
      expect(nonce.hashed, isNot(nonce.raw));
      expect(nonce.hashed, hasLength(64));
    });

    test('each attempt gets a different, URL-safe raw nonce', () {
      final a = ProviderNonce.generate();
      final b = ProviderNonce.generate();
      expect(a.raw, isNot(b.raw));
      expect(a.raw, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    });

    test('is deterministic for a seeded generator (sanity)', () {
      expect(
        ProviderNonce.generate(Random(1)).raw,
        ProviderNonce.generate(Random(1)).raw,
      );
    });
  });

  group('googleFailureFor', () {
    test('cancel is not a failure (A-05: return quietly)', () {
      expect(
        googleFailureFor(
          const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        ),
        isNull,
      );
    });

    test('everything else is the retryable A-06 message', () {
      for (final code in GoogleSignInExceptionCode.values.where(
        (c) => c != GoogleSignInExceptionCode.canceled,
      )) {
        final f = googleFailureFor(GoogleSignInException(code: code));
        expect(f, AuthFailure.providerFailed, reason: code.name);
      }
      expect(AuthFailure.providerFailed.code, 'A-06');
    });
  });

  group('isNewUser', () {
    test('created moments before this sign-in: new', () {
      expect(
        isNewUser(
          _user(
            createdAt: '2026-12-05T10:00:00.000Z',
            lastSignInAt: '2026-12-05T10:00:00.420Z',
          ),
        ),
        isTrue,
      );
    });

    test('an older account signing in: returning', () {
      expect(
        isNewUser(
          _user(
            createdAt: '2026-11-01T10:00:00Z',
            lastSignInAt: '2026-12-05T10:00:00Z',
          ),
        ),
        isFalse,
      );
    });

    test('missing data is treated as returning', () {
      expect(isNewUser(null), isFalse);
      expect(isNewUser(_user(createdAt: 'x')), isFalse);
    });
  });
}
