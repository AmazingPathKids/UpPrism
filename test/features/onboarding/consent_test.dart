// FT-017: "Before we begin" consent screen and the consent onboarding step.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:upprism/core/legal/legal_links.dart';
import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/core/router/route_guards.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/auth/domain/auth_failure.dart';
import 'package:upprism/features/onboarding/data/consent_repository.dart';
import 'package:upprism/features/onboarding/presentation/pages/consent_page.dart';

import '../auth/fake_auth_gateway.dart';

class _FakeConsents implements ConsentRepository {
  @override
  Future<List<ConsentRecord>> history(String userId) async => const [];

  @override
  Future<void> setOptional(String type, {required bool on}) async {}

  Set<String> stored = {};
  final List<Set<String>> accepted = [];
  bool fail = false;

  @override
  Future<Set<String>> acceptedTypes(String userId) async {
    if (fail) throw Exception('offline');
    return stored;
  }

  @override
  Future<void> accept(String userId, Set<String> types) async {
    if (fail) throw Exception('offline');
    accepted.add(types);
    stored = {...stored, ...types};
  }
}

class _Host {
  final consents = _FakeConsents();
  final gateway = FakeAuthGateway();
  final opened = <Uri>[];
  late final GoRouter router;

  Widget build() {
    router = GoRouter(
      initialLocation: AppRoutes.onboardingConsent,
      routes: [
        GoRoute(
          path: AppRoutes.onboardingConsent,
          builder: (_, _) => const ConsentPage(),
        ),
        GoRoute(
          path: AppRoutes.onboardingChildProfile,
          builder: (_, _) => const Text('CHILD PROFILE'),
        ),
        GoRoute(
          path: AppRoutes.signIn,
          builder: (_, _) => const Text('SIGN IN'),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        consentRepositoryProvider.overrideWithValue(consents),
        authGatewayProvider.overrideWithValue(gateway),
        legalLinkOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }
}

Future<void> _tapRow(WidgetTester tester, String key) async {
  final row = find.byKey(ValueKey(key));
  await tester.ensureVisible(row);
  await tester.tap(row);
  await tester.pump();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  group('consent screen', () {
    testWidgets('shows three required rows and one optional', (tester) async {
      await tester.pumpWidget(_Host().build());
      await tester.pumpAndSettle();
      expect(find.text('Before we begin'), findsOneWidget);
      expect(find.text('Support, not a diagnosis'), findsOneWidget);
      expect(find.text('Your child’s information'), findsOneWidget);
      expect(find.text('Terms and privacy'), findsOneWidget);
      expect(find.text('Optional'), findsOneWidget);
      expect(find.text('Plain-language summaries'), findsOneWidget);
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(
                of: find.byKey(const ValueKey('consent-summaries')),
                matching: find.byType(Checkbox),
              ),
            )
            .value,
        isFalse,
      );
    });

    testWidgets('the policy links open the pages, not the checkbox', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();
      final terms = find.textRange.ofSubstring('Terms of Use');
      await tester.ensureVisible(find.byKey(const ValueKey('consent-terms')));
      await tester.tapOnText(terms);
      await tester.tapOnText(find.textRange.ofSubstring('Privacy\u00A0Policy'));
      await tester.pump();
      expect(host.opened, [LegalLinks.terms, LegalLinks.privacy]);
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(
                of: find.byKey(const ValueKey('consent-terms')),
                matching: find.byType(Checkbox),
              ),
            )
            .value,
        isFalse,
      );
    });

    testWidgets('Agree does nothing until all three are accepted', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tapRow(tester, 'consent-not-diagnosis');
      await _tapRow(tester, 'consent-child-info');
      await _tapText(tester, 'Agree and continue');
      expect(host.consents.accepted, isEmpty);
      expect(find.text('CHILD PROFILE'), findsNothing);
    });

    testWidgets('accepting stores the required types and moves on', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tapRow(tester, 'consent-not-diagnosis');
      await _tapRow(tester, 'consent-child-info');
      await _tapRow(tester, 'consent-terms');
      await _tapText(tester, 'Agree and continue');

      expect(host.consents.accepted.single, ConsentDocument.required);
      expect(find.text('CHILD PROFILE'), findsOneWidget);
    });

    testWidgets('the optional opt-in is stored only when ticked', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      for (final key in [
        'consent-not-diagnosis',
        'consent-child-info',
        'consent-terms',
        'consent-summaries',
      ]) {
        await _tapRow(tester, key);
      }
      await _tapText(tester, 'Agree and continue');

      expect(host.consents.accepted.single, {
        ...ConsentDocument.required,
        ConsentDocument.aiProcessing,
      });
    });

    testWidgets('a failed save stays put with G-01', (tester) async {
      final host = _Host();
      host.consents.fail = true;
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tapRow(tester, 'consent-not-diagnosis');
      await _tapRow(tester, 'consent-child-info');
      await _tapRow(tester, 'consent-terms');
      await _tapText(tester, 'Agree and continue');

      expect(find.text(AuthFailure.network.message), findsOneWidget);
      expect(find.text('CHILD PROFILE'), findsNothing);
    });

    testWidgets('Not now signs out and stores nothing', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build());
      await tester.pumpAndSettle();

      await _tapText(tester, 'Not now');

      expect(host.gateway.signOutCalls, 1);
      expect(host.consents.accepted, isEmpty);
      expect(find.text('SIGN IN'), findsOneWidget);
    });
  });

  testWidgets('Back signs out like Not now', (tester) async {
    final host = _Host();
    await tester.pumpWidget(host.build());
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();

    expect(host.gateway.signOutCalls, 1);
    expect(find.text('SIGN IN'), findsOneWidget);
  });

  group('consent step', () {
    Future<bool> satisfied(_FakeConsents consents) {
      final container = ProviderContainer(
        overrides: [consentRepositoryProvider.overrideWithValue(consents)],
      );
      addTearDown(container.dispose);
      final ref = container.read(Provider((ref) => ref));
      return const ConsentStepCheck().isSatisfied(ref, 'user-1');
    }

    test('passes once every required type is accepted', () async {
      expect(
        await satisfied(
          _FakeConsents()..stored = {...ConsentDocument.required},
        ),
        isTrue,
      );
    });

    test('fails while any required type is missing', () async {
      expect(
        await satisfied(
          _FakeConsents()
            ..stored = {
              ConsentDocument.productNotice,
              ConsentDocument.childData,
              ConsentDocument.terms,
            },
        ),
        isFalse,
      );
    });

    test("throws when the lookup fails, so it isn't taken for a no", () async {
      await expectLater(
        satisfied(_FakeConsents()..fail = true),
        throwsA(anything),
      );
    });
  });
}
