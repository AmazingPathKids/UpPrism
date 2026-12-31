import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../features/auth/presentation/providers/auth_provider.dart';
import '../../router/app_routes.dart';
import '../../router/route_guards.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/theme_provider.dart';
import '../buttons/app_button.dart';

/// Runs the guard's onboarding checks for the signed-in parent. Throws when
/// the server still can't be reached.
final connectionCheckProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    final userId = ref.read(authProvider).user?.id;
    if (userId != null) await resolveOnboardingRedirectCached(ref, userId);
  };
});

/// A signed-in parent opened the app but the server can't be reached, so the
/// router doesn't know where they belong yet. Moves on by itself if the
/// session refreshes in the background.
class ConnectionScreen extends ConsumerStatefulWidget {
  const ConnectionScreen({super.key});

  @override
  ConsumerState<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends ConsumerState<ConnectionScreen> {
  bool _checking = false;

  Future<void> _retry() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await ref.read(connectionCheckProvider)();
      if (mounted) context.go(AppRoutes.home);
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    // The session just refreshed in the background, so we're back online.
    ref.listen(authProvider, (_, next) {
      if (next.isAuthenticated) _retry();
    });

    return Scaffold(
      backgroundColor: scheme.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.space8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.cloudSlash, size: 44, color: scheme.textMuted),
                const SizedBox(height: AppSpacing.space4),
                Text(
                  "We couldn't connect",
                  textAlign: TextAlign.center,
                  style: AppTypography.h3.copyWith(color: scheme.textPrimary),
                ),
                const SizedBox(height: AppSpacing.space2),
                Text(
                  'Check your internet and try again.',
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.space6),
                AppButton.primary(
                  label: 'Try again',
                  onPressed: _retry,
                  isLoading: _checking,
                  expand: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
