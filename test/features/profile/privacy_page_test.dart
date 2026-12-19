import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:upprism/core/legal/legal_links.dart';
import 'package:upprism/core/monitoring/analytics_service.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/onboarding/data/consent_repository.dart';
import 'package:upprism/features/profile/presentation/pages/privacy_page.dart';

import '../auth/fake_auth_gateway.dart';

class _FakeConsents implements ConsentRepository {
  List<ConsentRecord> records;
  final List<(String, bool)> changes = [];
  bool fail = false;

  _FakeConsents(this.records);

  @override
  Future<Set<String>> acceptedTypes(String userId) async => {
    for (final r in records)
      if (r.isActive) r.type,
  };

  @override
  Future<void> accept(String userId, Set<String> types) async {}

  @override
  Future<List<ConsentRecord>> history(String userId) async => records;

  @override
  Future<void> setOptional(String type, {required bool on}) async {
    if (fail) throw Exception('offline');
    changes.add((type, on));
    records = [
      ConsentRecord(
        type: type,
        documentVersion: ConsentDocument.version,
        acceptedAt: DateTime(2026, 12, 14),
        revokedAt: on ? null : DateTime(2026, 12, 14),
      ),
      ...records,
    ];
  }
}

ConsentRecord _rec(String type) => ConsentRecord(
  type: type,
  documentVersion: ConsentDocument.version,
  acceptedAt: DateTime(2026, 12, 6),
);

void main() {
  late _FakeConsents consents;
  late AnalyticsService analytics;
  late List<Uri> opened;

  Future<void> pump(WidgetTester tester) async {
    consents = _FakeConsents([
      _rec(ConsentDocument.privacy),
      _rec(ConsentDocument.terms),
      _rec(ConsentDocument.childData),
      _rec(ConsentDocument.productNotice),
    ]);
    analytics = AnalyticsService();
    opened = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authGatewayProvider.overrideWithValue(FakeAuthGateway()),
          consentRepositoryProvider.overrideWithValue(consents),
          analyticsServiceProvider.overrideWithValue(analytics),
          legalLinkOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: const MaterialApp(home: PrivacyPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('opens the published policies', (tester) async {
    await pump(tester);
    for (final key in ['policy-privacy', 'policy-terms']) {
      final row = find.byKey(ValueKey(key));
      await tester.dragUntilVisible(
        row,
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.tap(row);
      await tester.pump();
    }
    expect(opened, [LegalLinks.privacy, LegalLinks.terms]);
  });

  testWidgets('names Anthropic and what is never sent', (tester) async {
    await pump(tester);
    expect(find.textContaining('made by Anthropic'), findsWidgets);
    expect(
      find.textContaining(
        "We never send your child's name, exact date of birth or your email.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('lists what was agreed to, with dates and versions', (
    tester,
  ) async {
    await pump(tester);
    await tester.dragUntilVisible(
      find.text('Terms of Use'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(
      find.text('Accepted 6 December 2026, version ${ConsentDocument.version}'),
      findsWidgets,
    );
  });

  testWidgets('anonymous usage switches analytics on and off', (tester) async {
    await pump(tester);
    expect(analytics.isEnabled, isFalse);

    final row = find.descendant(
      of: find.byKey(const ValueKey('consent-analytics')),
      matching: find.byType(Switch),
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(consents.changes.last, (ConsentDocument.analytics, true));
    expect(analytics.isEnabled, isTrue);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(consents.changes.last, (ConsentDocument.analytics, false));
    expect(analytics.isEnabled, isFalse);
  });

  testWidgets('a failed change says so and stays off', (tester) async {
    await pump(tester);
    consents.fail = true;
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('consent-ai')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save that change"), findsOneWidget);
    final sw = tester.widget<Switch>(
      find.descendant(
        of: find.byKey(const ValueKey('consent-ai')),
        matching: find.byType(Switch),
      ),
    );
    expect(sw.value, isFalse);
  });
}
