import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_motion.dart';

/// Page used for screens reached with `go` (auth, onboarding, check-in,
/// session, completion, the tab shell). The new screen fades in while it
/// settles from 97% scale; the screen it covers fades back a little.
/// Pushed detail screens use [slidePage] so swipe-back works.
CustomTransitionPage<void> fadeThroughPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    name: state.name,
    arguments: state.extra,
    child: child,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (AppMotion.isReduced(context)) return child;
      final fadeIn = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.15, 1, curve: Curves.easeOut),
        reverseCurve: Curves.easeIn,
      );
      final scaleIn = Tween<double>(begin: 0.97, end: 1).animate(
        CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );
      final fadeBack = Tween<double>(begin: 1, end: 0.6).animate(
        CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOut),
      );
      return FadeTransition(
        opacity: fadeBack,
        child: FadeTransition(
          opacity: fadeIn,
          child: ScaleTransition(scale: scaleIn, child: child),
        ),
      );
    },
  );
}

/// Page for pushed detail screens: the platform slide, with swipe-back on
/// iOS. Use it instead of a route's `builder`: go_router looks for
/// material_ui's MaterialApp, doesn't find ours, and gives builder routes a
/// page with no transition and no swipe-back.
MaterialPage<void> slidePage(GoRouterState state, Widget child) {
  return MaterialPage<void>(
    key: state.pageKey,
    name: state.name,
    arguments: state.extra,
    restorationId: state.pageKey.value,
    child: child,
  );
}

/// Holds the tab branches and cross-fades between them instead of the
/// instant swap of an IndexedStack. Hidden tabs keep their state but stop
/// ticking, taking taps and showing up to screen readers.
class FadingBranchContainer extends StatelessWidget {
  final int currentIndex;
  final List<Widget> children;

  const FadingBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.isReduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < children.length; i++)
          _Branch(
            active: i == currentIndex,
            duration: duration,
            child: children[i],
          ),
      ],
    );
  }
}

class _Branch extends StatelessWidget {
  final bool active;
  final Duration duration;
  final Widget child;

  const _Branch({
    required this.active,
    required this.duration,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // The fade sits outside TickerMode: a hidden tab's tickers stop, and
    // the fade-out would freeze with them.
    return AnimatedOpacity(
      opacity: active ? 1 : 0,
      duration: duration,
      curve: Curves.easeOut,
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: TickerMode(enabled: active, child: child),
        ),
      ),
    );
  }
}
