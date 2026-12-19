import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upprism/core/network/connectivity.dart';
import 'package:upprism/core/widgets/feedback/offline_banner.dart';

void main() {
  testWidgets('shows while offline and goes away once back online', (
    tester,
  ) async {
    final online = StreamController<bool>();
    addTearDown(online.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onlineProvider.overrideWith((ref) => online.stream)],
        child: const MaterialApp(home: Scaffold(body: OfflineHeaderBanner())),
      ),
    );

    online.add(false);
    await tester.pumpAndSettle();
    expect(find.text("You're offline"), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    online.add(true);
    await tester.pumpAndSettle();
    expect(find.text("You're offline"), findsNothing);
  });
}
