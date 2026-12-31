import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/brand/brand_lockup.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../onboarding/data/intro_seen_store.dart';

/// Launch screen (FT-010, Frontend Spec v3 "Splash"): the UpPrism mark,
/// wordmark and the tagline "Brighter paths together" centred on a flat
/// canvas, with a short progress bar. Then: first launch → intro, intro
/// already seen → Sign in, signed in → Home (see [splashDestination]).
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  /// How long the splash stays up when signed out — also the progress bar's
  /// run time.
  static const duration = Duration(milliseconds: 1800);

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: SplashPage.duration)
      ..forward();
    _navigateWhenReady();
  }

  Future<void> _navigateWhenReady() async {
    final introSeen = IntroSeenStore.isSeen();
    // Signed in: go straight away. The splash stays up while the router
    // checks where they belong.
    if (!ref.read(authProvider).isAuthenticated) {
      await Future<void>.delayed(SplashPage.duration);
    }
    final seen = await introSeen;
    if (!mounted) return;
    final auth = ref.read(authProvider);
    context.go(
      auth.sessionExpired
          ? AppRoutes.signInSessionExpired
          : splashDestination(
              isAuthenticated: auth.isAuthenticated,
              introSeen: seen,
            ),
    );
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final reduced = AppMotion.isReduced(context);

    return Scaffold(
      backgroundColor: scheme.background,
      // Soft primary glow behind the mark, as in the V2 deck.
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.08),
            radius: 0.75,
            colors: [
              scheme.primary.withValues(alpha: scheme.isDark ? 0.10 : 0.06),
              scheme.background.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          // Full width so the lockup and progress bar centre on the screen,
          // not on the column's own (lockup-wide) box.
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                const Spacer(),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: AppSpacing.space5),
                  child: BrandLockup.stacked(),
                ),
                const Spacer(),
                // Short progress bar near the bottom, as in the V2 deck.
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.space12),
                  child: SizedBox(
                    width: 96,
                    height: 4,
                    child: ClipRRect(
                      borderRadius: AppRadius.pillRadius,
                      child: AnimatedBuilder(
                        animation: _progress,
                        builder: (context, _) => LinearProgressIndicator(
                          // Reduce motion: show a steady partial bar instead of
                          // an animated fill.
                          value: reduced ? 0.4 : _progress.value,
                          minHeight: 4,
                          backgroundColor: scheme.border,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            scheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
