import 'dart:math' as math;

import 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show PlatformInfo;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_radius.dart';
import '../../theme/app_shadows.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/theme_provider.dart';
import '../cards/raised_surface.dart';
import '../spring_pill.dart';
import '../cards/soft_glass.dart';

class AppBottomNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  /// Shown in a small circle in place of the icon, e.g. the child's
  /// initial on Profile (deck). Null shows [icon].
  final String? badge;

  /// Draws the icon in [Color] in place of [icon], for glyphs no icon font
  /// has (e.g. the deck's thin Progress bars).
  final Widget Function(Color color)? iconBuilder;

  const AppBottomNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badge,
    this.iconBuilder,
  });
}

/// The single persistent bottom nav bar for the authenticated+onboarded
/// group (Home/Activities/Progress/Profile) — rendered once by AppShell, not
/// duplicated per screen. See lib/core/router/app_shell.dart.
class AppBottomNav extends ConsumerWidget {
  /// Trial: the platform's own tab bar and back button
  /// ([NativeTabBar], [AppBackButton]) in place of the glass ones.
  static const useNative = true;

  /// On the selected tab's pill, for tests.
  static const pillKey = ValueKey('app-bottom-nav-pill');

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<AppBottomNavItem> items;

  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);

    // Floating glass bar over the content (the shell sets extendBody):
    // 16 from the sides, [bottomGap] from the bottom edge, 6 padding round
    // four equal slots. Pages pad their scroll content by [contentPadding].
    // A fade behind the bar so content scrolling past it, and through the
    // gap below it, softens into the background instead of cutting off.
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.6, 1],
                  colors: [
                    scheme.background.withValues(alpha: 0),
                    scheme.background.withValues(alpha: 0.85),
                    scheme.background,
                  ],
                ),
              ),
            ),
          ),
        ),
        _Bar(
          currentIndex: currentIndex,
          onTap: onTap,
          items: items,
          scheme: scheme,
        ),
      ],
    );
  }

  /// Space under the bar: 24 above the frame bottom with a home
  /// indicator, so the bar sits just inside the safe area. 14 where there
  /// is no inset.
  static double bottomGap(BuildContext context) {
    // The device's own inset, read from the view: inside the shell's body
    // (extendBody) MediaQuery's bottom padding already holds the bar's
    // height, which counted the bar twice and left empty space at the end
    // of every tab.
    final inset = MediaQueryData.fromView(View.of(context)).padding.bottom;
    return inset == 0 ? 14 : math.max(14, inset - 10);
  }

  /// Bottom padding for scroll content to clear the bar by 16.
  static double contentPadding(BuildContext context) {
    if (!useNative) return bottomGap(context) + _barHeight + 16;
    // The iOS 26 glass bar floats over the content too: about 62 tall,
    // just above the home indicator. The Cupertino (iOS 18) and Android
    // bars sit below the content.
    if (PlatformInfo.isIOS26OrHigher()) {
      return MediaQueryData.fromView(View.of(context)).padding.bottom + 62 + 16;
    }
    return 16;
  }
}

/// The glass bar itself. Tap a tab, or hold anywhere on the bar and drag:
/// the pill lifts, follows the finger (rubber-banding past either end),
/// ticks as it crosses each tab, and on release springs to the nearest
/// tab, carried a little further by a flick. The tab only changes on
/// release.
class _Bar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<AppBottomNavItem> items;
  final AppColorScheme scheme;

  const _Bar({
    required this.currentIndex,
    required this.onTap,
    required this.items,
    required this.scheme,
  });

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  // Pill position in slots while a finger holds it.
  double? _drag;
  // Finger minus pill centre, eased to zero so a grab away from the pill
  // pulls it under the finger over a few frames instead of jumping.
  double _offset = 0;
  double _releaseVelocity = 0;
  // Where the pill is headed after a release, until the route catches up.
  int? _pending;

  int get _count => widget.items.length;
  int get _index => _pending ?? widget.currentIndex;

  @override
  void didUpdateWidget(_Bar old) {
    super.didUpdateWidget(old);
    if (widget.currentIndex == _pending ||
        widget.currentIndex != old.currentIndex) {
      _pending = null;
    }
  }

  /// Past either end the pill gives a little, up to a fifth of a slot.
  double _rubber(double x) {
    final max = _count - 1.0;
    double give(double over) => 0.2 * over / (over + 0.6);
    if (x < 0) return -give(-x);
    if (x > max) return max + give(x - max);
    return x;
  }

  int _nearest(double x) => x.round().clamp(0, _count - 1);

  void _start(DragStartDetails d, double slot) {
    final finger = d.localPosition.dx / slot - 0.5;
    final from = _index.toDouble();
    // Grabbed on the pill: keep hold where it was grabbed.
    _offset = (finger - from).abs() < 0.5 ? from - finger : 0;
    setState(() => _drag = _rubber(finger + _offset));
  }

  void _update(DragUpdateDetails d, double slot) {
    final before = _nearest(_drag ?? _index.toDouble());
    _offset *= 0.8;
    final finger = d.localPosition.dx / slot - 0.5;
    final x = _rubber(finger + _offset);
    if (_nearest(x) != before) HapticFeedback.selectionClick();
    setState(() => _drag = x);
  }

  void _end(double velocity, double slot) {
    final x = _drag;
    if (x == null) return;
    final speed = velocity / slot;
    // A flick carries on a little past where the finger let go.
    final target = _nearest(x + speed * 0.12);
    setState(() {
      _drag = null;
      _releaseVelocity = speed;
      _pending = target;
    });
    if (target != widget.currentIndex) widget.onTap(target);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final dragging = _drag != null;
    final highlight = dragging ? _nearest(_drag!) : _index;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, AppBottomNav.bottomGap(context)),
      child: SoftGlass(
        borderRadius: _barRadius,
        opacity: 0.88,
        blur: 16,
        borderColor: scheme.cardBorder.withValues(alpha: 0.9),
        shadows: AppShadows.elevFloat,
        // 5 inside the 1px border: a 62pt capsule round 50pt slots.
        padding: const EdgeInsets.all(_inset),
        child: LayoutBuilder(
          builder: (context, box) {
            final slot = box.maxWidth / _count;
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (d) => _start(d, slot),
              onHorizontalDragUpdate: (d) => _update(d, slot),
              onHorizontalDragEnd: (d) =>
                  _end(d.velocity.pixelsPerSecond.dx, slot),
              onHorizontalDragCancel: () => _end(0, slot),
              // One pill under the row that springs to the selected slot.
              child: Stack(
                children: [
                  Positioned.fill(
                    child: SpringPill(
                      index: _index,
                      count: _count,
                      drag: _drag,
                      releaseVelocity: _releaseVelocity,
                      lifted: dragging,
                      child: RaisedSurface(
                        key: AppBottomNav.pillKey,
                        borderRadius: _pillRadius,
                        shadows: AppShadows.raisedSm(scheme),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < _count; i++)
                        Expanded(
                          child: _NavItem(
                            item: widget.items[i],
                            selected: i == highlight,
                            pop: !dragging,
                            scheme: scheme,
                            duration: dragging
                                ? Duration.zero
                                : _slide(context),
                            onTap: () => widget.onTap(i),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// Capsules at any height; the pill stays concentric with the bar.
const _barRadius = AppRadius.pillRadius;
const _pillRadius = AppRadius.pillRadius;
const _inset = 6.0;
const _slotHeight = 50.0;
const _barHeight = _slotHeight + 2 * _inset;

/// Pill slide and label colour change; instant with Reduce Motion.
Duration _slide(BuildContext context) => MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 280);

class _NavItem extends StatelessWidget {
  final AppBottomNavItem item;
  final bool selected;

  /// Whether the icon pops on becoming selected (not mid-drag).
  final bool pop;
  final AppColorScheme scheme;
  final Duration duration;
  final VoidCallback onTap;

  const _NavItem({
    required this.item,
    required this.selected,
    required this.pop,
    required this.scheme,
    required this.duration,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? scheme.onPrimary : scheme.textSecondary;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.space1,
        vertical: 3,
      ),
      // Colour follows the pill as it slides in or out.
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: color),
        duration: duration,
        curve: AppMotion.standardCurve,
        builder: (context, c, _) => _NavItemContent(
          item: item,
          selected: selected,
          pop: pop,
          color: c ?? color,
          scheme: scheme,
        ),
      ),
    );

    final body = ConstrainedBox(
      // 50pt slot (62pt bar) at the default size; grows with large text.
      constraints: const BoxConstraints(minHeight: _slotHeight),
      child: Center(heightFactor: 1, child: content),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Material(
        color: Colors.transparent,
        borderRadius: _pillRadius,
        child: InkWell(borderRadius: _pillRadius, onTap: onTap, child: body),
      ),
    );
  }
}

const _maxLabelScale = 1.3;

class _NavItemContent extends StatelessWidget {
  final AppBottomNavItem item;
  final bool selected;
  final bool pop;
  final Color color;
  final AppColorScheme scheme;

  const _NavItemContent({
    required this.item,
    required this.selected,
    required this.pop,
    required this.color,
    required this.scheme,
  });

  Widget _icon() {
    if (item.badge != null) {
      return Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          // White on the selected pill (spec 10.7.8), mint otherwise.
          color: scheme.isDark
              ? scheme.primaryTint
              : (selected ? Colors.white : scheme.monogramFill),
        ),
        child: Text(
          item.badge!,
          textScaler: TextScaler.noScaling,
          style: AppTypography.typeMonogram.copyWith(
            color: scheme.isDark
                ? scheme.primary
                : (selected ? scheme.raisedBottom : scheme.primaryStrong),
          ),
        ),
      );
    }
    // 26pt slot so icons share the monogram's centre line.
    return SizedBox(
      height: 26,
      child: Center(
        child: item.iconBuilder != null
            ? item.iconBuilder!(color)
            : Icon(
                selected ? item.activeIcon : item.icon,
                color: color,
                size: 22,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Pop(active: selected && pop, child: _icon()),
        const SizedBox(height: 2),
        // Tab labels scale with system text up to 1.3x, then shrink to fit
        // their tab if still too wide — keeps all four tabs on one row.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            item.label,
            maxLines: 1,
            softWrap: false,
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: _maxLabelScale),
            style: selected
                ? AppTypography.typeMicroStrong.copyWith(
                    fontSize: 11.5,
                    color: color,
                  )
                : AppTypography.typeCaption.copyWith(
                    fontSize: 11.5,
                    color: color,
                  ),
          ),
        ),
      ],
    );
  }
}

/// The selected tab's icon pops: up to 1.1x and springs back as the pill
/// arrives. None with Reduce Motion.
class _Pop extends StatefulWidget {
  final bool active;
  final Widget child;

  const _Pop({required this.active, required this.child});

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: 1,
  );

  static final _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.1,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 35,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.1,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 65,
    ),
  ]);

  @override
  void didUpdateWidget(_Pop old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !AppMotion.isReduced(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale.animate(_c), child: widget.child);
}
