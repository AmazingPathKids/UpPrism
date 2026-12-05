// FT-013: the pieces of the Apple flow that don't need the platform SDK.
import 'package:flutter_test/flutter_test.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/auth/domain/auth_failure.dart';

void main() {
  group('appleFailureFor', () {
    test('closing the Apple sheet is not an error (A-05)', () {
      expect(appleFailureFor(AuthorizationErrorCode.canceled), isNull);
    });

    test('everything else is A-06', () {
      for (final code in AuthorizationErrorCode.values) {
        if (code == AuthorizationErrorCode.canceled) continue;
        expect(
          appleFailureFor(code),
          AuthFailure.providerFailed,
          reason: code.name,
        );
      }
    });
  });

  group('appleFullName', () {
    test('joins the parts Apple sent', () {
      expect(appleFullName('Ada', 'Lovelace'), 'Ada Lovelace');
      expect(appleFullName(' Ada ', null), 'Ada');
      expect(appleFullName(null, 'Lovelace'), 'Lovelace');
    });

    test('is null after the first sign-in, when Apple sends nothing', () {
      expect(appleFullName(null, null), isNull);
      expect(appleFullName('', '  '), isNull);
    });
  });
}
