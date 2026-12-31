import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:upprism/core/router/app_page_transitions.dart';

void main() {
  testWidgets('a slidePage detail screen swipes back on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          pageBuilder: (context, state) => fadeThroughPage(
            state,
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => context.push('/detail'),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/detail',
          pageBuilder: (context, state) =>
              slidePage(state, const Scaffold(body: Text('Detail'))),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsOneWidget);

    final gesture = await tester.startGesture(const Offset(5, 300));
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(35, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Detail'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
