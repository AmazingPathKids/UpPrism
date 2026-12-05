import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// A one-time nonce for a Google or Apple sign-in attempt.
///
/// The provider puts [hashed] in the ID token it issues; Supabase is given [raw]
/// and checks that sha256(raw) matches the token's nonce claim. A token
/// lifted from somewhere else can't be replayed without the raw value,
/// which never leaves this attempt.
class ProviderNonce {
  final String raw;
  final String hashed;

  ProviderNonce._(this.raw) : hashed = hash(raw);

  /// 32 random bytes from the platform's secure generator.
  factory ProviderNonce.generate([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return ProviderNonce._(base64Url.encode(bytes).replaceAll('=', ''));
  }

  static String hash(String raw) => sha256.convert(utf8.encode(raw)).toString();
}
