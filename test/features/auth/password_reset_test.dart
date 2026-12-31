// FT-015: Forgot password, the reset link, and Set a new password. Driven
// through a fake AuthGateway and a fake link stream: no Supabase, no OS.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:go_router/go_router.dart';

import 'package:upprism/core/router/app_routes.dart';
import 'package:upprism/features/auth/data/auth_gateway.dart';
import 'package:upprism/features/auth/data/email_apps.dart';
import 'package:upprism/features/auth/domain/auth_failure.dart';
import 'package:upprism/features/auth/presentation/pages/auth_page.dart';
import 'package:upprism/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:upprism/features/auth/presentation/pages/reset_password_page.dart';
import 'package:upprism/features/auth/presentation/providers/password_recovery_provider.dart';

import 'fake_auth_gateway.dart';

final _goodLink = Uri.parse(
  'com.upprism.app://reset-password?code=one-time-code',
);

class _Host {
  _Host({this.emailApps = const []});

  final List<EmailApp> emailApps;
  final gateway = FakeAuthGateway();
  final links = StreamController<Uri>.broadcast();
  late final ProviderContainer container;
  late final GoRouter router;

  Widget build(String initial, {double textScale = 1.0}) {
    container = ProviderContainer(
      overrides: [
        authGatewayProvider.overrideWithValue(gateway),
        appLinkStreamProvider.overrideWithValue(links.stream),
        installedEmailAppsProvider.overrideWith((_) async => emailApps),
      ],
    );
    final refresh = ValueNotifier(0);
    container.listen(passwordRecoveryProvider, (_, _) => refresh.value++);

    router = GoRouter(
      initialLocation: initial,
      refreshListenable: refresh,
      // The recovery part of route_guards.dart (tested on its own in
      // route_guards_test.dart).
      redirect: (_, state) {
        final recovery = container.read(passwordRecoveryProvider);
        if (recovery == PasswordRecovery.none) return null;
        return state.matchedLocation == AppRoutes.resetPassword
            ? null
            : AppRoutes.resetPassword;
      },
      routes: [
        GoRoute(
          path: AppRoutes.signIn,
          builder: (_, s) => AuthPage(
            email: s.uri.queryParameters['email'],
            initialIsSignUp: false,
            passwordWasReset: s.uri.queryParameters['reset'] == 'done',
          ),
        ),
        GoRoute(
          path: AppRoutes.forgotPassword,
          builder: (_, s) =>
              ForgotPasswordPage(email: s.uri.queryParameters['email']),
        ),
        GoRoute(
          path: AppRoutes.resetPassword,
          builder: (_, _) => const ResetPasswordPage(),
        ),
      ],
    );
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        // The system sheet on Android is a material_ui one.
        localizationsDelegates: ui_kit.GlobalMaterialLocalizations.delegates,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    );
  }

  String get location =>
      router.routerDelegate.currentConfiguration.uri.toString();

  Future<void> openLink(WidgetTester tester, Uri link) async {
    links.add(link);
    await tester.pumpAndSettle();
  }
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    ),
    text,
  );
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label).last;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  test('only our reset link counts as one', () {
    expect(isPasswordResetLink(_goodLink), isTrue);
    expect(
      isPasswordResetLink(Uri.parse('com.upprism.app://reset-password')),
      isTrue,
    );
    expect(
      isPasswordResetLink(Uri.parse('com.upprism.app://other?code=x')),
      isFalse,
    );
    expect(
      isPasswordResetLink(Uri.parse('https://evil.example/reset-password')),
      isFalse,
    );
  });

  group('Forgot password', () {
    testWidgets('Sign in hands over the email it already has', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await _type(tester, 'signin-email', 'sam@example.com');
      await _tap(tester, 'Forgot password?');
      await tester.pumpAndSettle();

      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('sam@example.com'), findsOneWidget);
    });

    testWidgets('a bad email is caught before sending', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.forgotPassword));
      await tester.pumpAndSettle();

      await _tap(tester, 'Send reset link');
      await _type(tester, 'forgot-email', 'not-an-email');
      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      expect(host.gateway.resetEmailCalls, 0);
      expect(find.text('Check your email'), findsNothing);
    });

    testWidgets('always shows the same confirmation, then a resend wait', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();

      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      expect(host.gateway.resetEmailCalls, 1);
      expect(host.gateway.lastResetEmail, 'sam@example.com');
      expect(find.text('Check your email'), findsOneWidget);
      expect(
        find.textContaining('If there’s an UpPrism account for'),
        findsOneWidget,
      );
      expect(find.textContaining('spam'), findsOneWidget);
      expect(find.text('Resend in 1:00'), findsOneWidget);

      await tester.pump(const Duration(seconds: 18));
      expect(find.text('Resend in 0:42'), findsOneWidget);

      await tester.pump(ForgotPasswordPage.resendCooldown);
      await _tap(tester, 'Resend link');
      await tester.pumpAndSettle();
      expect(host.gateway.resetEmailCalls, 2);
      expect(find.text('Resend in 1:00'), findsOneWidget);
      await tester.pump(ForgotPasswordPage.resendCooldown);
    });

    testWidgets('too many emails shows A-09 and stays on the form', (
      tester,
    ) async {
      final host = _Host()
        ..gateway.resetEmailFailure = AuthFailure.tooManyEmails;
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();

      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.tooManyEmails.message), findsOneWidget);
      expect(find.text('Check your email'), findsNothing);
    });

    testWidgets('no connection shows the network message', (tester) async {
      final host = _Host()..gateway.resetEmailFailure = AuthFailure.network;
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();

      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.network.message), findsOneWidget);
    });

    testWidgets('"Use a different email" goes back to the form', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      await _tap(tester, 'Use a different email');
      await tester.pumpAndSettle();

      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('Send reset link'), findsOneWidget);
    });

    testWidgets('Back to sign in keeps the email', (tester) async {
      final host = _Host();
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'Back to sign in');
      await tester.pumpAndSettle();

      expect(host.location, startsWith(AppRoutes.signIn));
      expect(find.text('sam@example.com'), findsOneWidget);
    });

    testWidgets('Open email app only shows when an email app is installed', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      expect(find.text('Check your email'), findsOneWidget);
      expect(find.text('Open email app'), findsNothing);
      await tester.pump(ForgotPasswordPage.resendCooldown);
    });

    testWidgets('with more than one email app, the parent picks', (
      tester,
    ) async {
      final host = _Host(emailApps: knownEmailApps.take(2).toList());
      await tester.pumpWidget(
        host.build('${AppRoutes.forgotPassword}?email=sam@example.com'),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();

      await _tap(tester, 'Open email app');
      await tester.pumpAndSettle();

      expect(find.text('Open Mail'), findsOneWidget);
      expect(find.text('Open Gmail'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.pump(ForgotPasswordPage.resendCooldown);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      final host = _Host();
      await tester.pumpWidget(
        host.build(
          '${AppRoutes.forgotPassword}?email=sam@example.com',
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _tap(tester, 'Send reset link');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pump(ForgotPasswordPage.resendCooldown);
    });
  });

  group('Reset link', () {
    testWidgets('a good link opens Set a new password from anywhere', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await host.openLink(tester, _goodLink);

      expect(host.gateway.openedResetLinks, [_goodLink]);
      expect(host.location, AppRoutes.resetPassword);
      expect(find.text('Set a new password'), findsOneWidget);
      // The one-time code never becomes part of a route.
      expect(host.location, isNot(contains('code')));
    });

    testWidgets('other links are ignored', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await host.openLink(tester, Uri.parse('com.upprism.app://other?code=x'));

      expect(host.gateway.openedResetLinks, isEmpty);
      expect(host.location, AppRoutes.signIn);
    });

    testWidgets('an expired or used link shows A-08 with a way to retry', (
      tester,
    ) async {
      final host = _Host()
        ..gateway.resetLinkFailure = AuthFailure.resetLinkExpired;
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();

      await host.openLink(tester, _goodLink);

      expect(host.location, AppRoutes.resetPassword);
      expect(find.text('Link expired'), findsOneWidget);
      expect(
        find.textContaining(AuthFailure.resetLinkExpired.message),
        findsOneWidget,
      );

      await _tap(tester, 'Request a new link');
      await tester.pumpAndSettle();
      expect(host.location, AppRoutes.forgotPassword);
      expect(find.text('Forgot password?'), findsOneWidget);
    });

    testWidgets('opening /reset-password with no link shows the retry path', (
      tester,
    ) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.resetPassword));
      await tester.pumpAndSettle();

      expect(find.text('Link expired'), findsOneWidget);
      await _tap(tester, 'Back to sign in');
      await tester.pumpAndSettle();
      expect(host.location, AppRoutes.signIn);
    });
  });

  group('Set a new password', () {
    Future<_Host> openForm(WidgetTester tester, [_Host? host]) async {
      host ??= _Host();
      await tester.pumpWidget(host.build(AppRoutes.signIn));
      await tester.pumpAndSettle();
      await host.openLink(tester, _goodLink);
      return host;
    }

    testWidgets('short or mismatched passwords are caught before saving', (
      tester,
    ) async {
      final host = await openForm(tester);

      await _type(tester, 'reset-password', 'short');
      await _type(tester, 'reset-confirm', 'short');
      await _tap(tester, 'Save new password');
      await tester.pumpAndSettle();
      expect(find.text('Use at least 8 characters.'), findsOneWidget);

      await _type(tester, 'reset-password', 'longenough1');
      await _type(tester, 'reset-confirm', 'longenough2');
      await _tap(tester, 'Save new password');
      await tester.pumpAndSettle();
      expect(find.text('Passwords don’t match.'), findsOneWidget);

      expect(host.gateway.updatePasswordCalls, 0);
    });

    testWidgets('saving goes to Sign in with a confirmation', (tester) async {
      final host = await openForm(tester);

      await _type(tester, 'reset-password', 'newpassword1');
      await _type(tester, 'reset-confirm', 'newpassword1');
      await _tap(tester, 'Save new password');
      await tester.pumpAndSettle();

      expect(host.gateway.lastNewPassword, 'newpassword1');
      expect(host.location, startsWith(AppRoutes.signIn));
      expect(
        find.text('Password updated. Sign in with your new password.'),
        findsOneWidget,
      );
      expect(
        host.container.read(passwordRecoveryProvider),
        PasswordRecovery.none,
      );
    });

    testWidgets('the same old password is refused inline', (tester) async {
      final host = await openForm(
        tester,
        _Host()..gateway.updatePasswordFailure = AuthFailure.samePassword,
      );

      await _type(tester, 'reset-password', 'oldpassword1');
      await _type(tester, 'reset-confirm', 'oldpassword1');
      await _tap(tester, 'Save new password');
      await tester.pumpAndSettle();

      expect(find.text(AuthFailure.samePassword.message), findsOneWidget);
      expect(host.location, AppRoutes.resetPassword);
    });

    testWidgets('if the reset session ran out, it shows the retry path', (
      tester,
    ) async {
      final host = await openForm(
        tester,
        _Host()..gateway.updatePasswordFailure = AuthFailure.resetLinkExpired,
      );

      await _type(tester, 'reset-password', 'newpassword1');
      await _type(tester, 'reset-confirm', 'newpassword1');
      await _tap(tester, 'Save new password');
      await tester.pumpAndSettle();

      expect(find.text('Link expired'), findsOneWidget);
      expect(host.location, AppRoutes.resetPassword);
    });

    testWidgets('Back to sign in drops the reset session', (tester) async {
      final host = await openForm(tester);

      await _tap(tester, 'Back to sign in');
      await tester.pumpAndSettle();

      expect(host.gateway.cancelResetCalls, 1);
      expect(host.location, AppRoutes.signIn);
      expect(
        find.text('Password updated. Sign in with your new password.'),
        findsNothing,
      );
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      final host = _Host();
      await tester.pumpWidget(host.build(AppRoutes.signIn, textScale: 2.0));
      await tester.pumpAndSettle();
      await host.openLink(tester, _goodLink);
      expect(tester.takeException(), isNull);
      await _tap(tester, 'Save new password');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
