import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:upprism/core/network/connectivity.dart';

void main() {
  final url = Uri.parse('https://example.supabase.co/auth/v1/health');

  test('any answer counts as reachable, even a 401', () async {
    final client = MockClient((_) async => http.Response('', 401));
    expect(await reachable(client, url), isTrue);
  });

  test('a socket error is unreachable', () async {
    final client = MockClient((_) async => throw const SocketException('down'));
    expect(await reachable(client, url), isFalse);
  });

  test('no answer within the timeout is unreachable', () async {
    final client = MockClient((_) => Completer<http.Response>().future);
    expect(
      await reachable(client, url, timeout: const Duration(milliseconds: 50)),
      isFalse,
    );
  });
}
