import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/presentation/providers/onboarding_provider.dart';

import '../theme/app_typography.dart';
import '../theme/theme_provider.dart';
import '../widgets/navigation/app_bottom_nav.dart';
import '../widgets/navigation/monogram_tab_icon.dart';
import '../widgets/navigation/nav_tint.dart';
import '../theme/app_icons.dart';

/// Scaffold for the authenticated+onboarded StatefulShellRoute — one
/// persistent bottom nav bar (Home/Activities/Progress/Profile, Frontend Spec v3), each tab
/// keeping its own navigation stack via [StatefulNavigationShell].
class AppShell extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  const AppShell({super.key, required this.navigationShell});

  static const _items = [
    AppBottomNavItem(
      icon: AppIcons.house,
      activeIcon: AppIcons.houseFill,
      label: 'Home',
    ),
    AppBottomNavItem(
      icon: AppIcons.bookOpen,
      activeIcon: AppIcons.bookOpenFill,
      label: 'Activities',
    ),
    AppBottomNavItem(
      icon: AppIcons.chartBar,
      activeIcon: AppIcons.chartBarFill,
      label: 'Progress',
    ),
    AppBottomNavItem(
      icon: AppIcons.user,
      activeIcon: AppIcons.userFill,
      label: 'Profile',
    ),
  ];

  /// Our tab icons as images for the system tab bar, which can't draw an
  /// icon font: (icon, selected icon).
  static const _tabImages = [
    ('home', 'home_selected'),
    ('activities', 'activities_selected'),
    ('progress', 'progress_selected'),
    ('profile', 'profile_selected'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(childNotifierProvider)?.name.trim() ?? '';
    final items = [
      ..._items.take(3),
      AppBottomNavItem(
        icon: _items[3].icon,
        activeIcon: _items[3].activeIcon,
        label: _items[3].label,
        iconBuilder: _items[3].iconBuilder,
        badge: name.isEmpty ? null : name.characters.first.toUpperCase(),
      ),
    ];
    // Tapping the already-active tab pops it back to that branch's own
    // root instead of leaving it on a pushed sub-screen — the standard
    // StatefulShellRoute pattern.
    void onTap(int index) => navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
    if (AppBottomNav.useNative) {
      // Trial: the system tab bar (Liquid Glass on iOS 26+, Cupertino on
      // older iOS, Material on Android).
      final scheme = ref.watch(activeColorSchemeProvider);
      // Profile shows the child's initial, as on the glass bar: mint with
      // green ink, solid green with white ink when selected. The person
      // icon stands in until it's drawn, and when there's no name.
      final letter = items[3].badge;
      final monogram = letter == null
          ? null
          : ref
                .watch(
                  monogramTabIconProvider((
                    letter,
                    // Dark: see-through mint with white ink, to match the
                    // white icons; primaryTint vanished on the dark glass.
                    scheme.isDark
                        ? scheme.primary.withValues(alpha: 0.35)
                        : scheme.monogramFill,
                    scheme.isDark ? scheme.textPrimary : scheme.primaryStrong,
                    scheme.primary,
                    scheme.isDark ? scheme.background : Colors.white,
                  )),
                )
                .valueOrNull;
      Object tabIcon(int i, bool selected) {
        if (i == 3 && monogram != null) {
          return FileImage(File(selected ? monogram.$2 : monogram.$1));
        }
        final name = selected ? _tabImages[i].$2 : _tabImages[i].$1;
        // ImageIcon so the Cupertino fallback (iOS 18 and earlier) tints
        // it too; the system bar reads the asset inside.
        return ImageIcon(AssetImage('assets/images/tabs/$name.png'));
      }

      // The glass bar takes light or dark from the system setting; hand it
      // the app's own Appearance choice so it follows an in-app dark mode.
      // Where the glass bar sits: a 62pt strip above the home indicator.
      final view = MediaQuery.of(context);
      NavTint.setBarRect(
        Rect.fromLTWH(
          0,
          view.size.height - view.padding.bottom - 62,
          view.size.width,
          62,
        ),
      );
      return ListenableBuilder(
        listenable: Listenable.merge([NavTint.overColour, PopupTracker.open]),
        builder: (context, _) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            platformBrightness: scheme.isDark
                ? Brightness.dark
                : Brightness.light,
          ),
          child: AdaptiveScaffold(
            // Full size all the time: shrinking to a small pill on scroll hid
            // the labels.
            minimizeBehavior: TabBarMinimizeBehavior.never,
            // Out of the way while a sheet or dialog is open.
            tabBarHidden: PopupTracker.open.value,
            body: NotificationListener<Notification>(
              onNotification: (n) {
                if (n is ScrollNotification || n is ScrollMetricsNotification) {
                  NavTint.recheck();
                }
                return false;
              },
              child: navigationShell,
            ),
            bottomNavigationBar: AdaptiveBottomNavigationBar(
              selectedIndex: navigationShell.currentIndex,
              // Over a filled card behind the bar, the page background
              // (#F6FBFA on green, #0B1718 on mint in dark); brand colour
              // elsewhere.
              selectedItemColor: NavTint.overColour.value
                  ? scheme.background
                  : scheme.primary,
              onTap: onTap,
              // Android: our own Material bar, as the package's copy of the
              // Material widgets doesn't see our theme (it came out lavender
              // and stayed light in dark mode).
              bottomNavigationBar: _AndroidTabBar(
                currentIndex: navigationShell.currentIndex,
                items: items,
                onTap: onTap,
              ),
              items: [
                for (final (i, item) in items.indexed)
                  AdaptiveNavigationDestination(
                    icon: tabIcon(i, false),
                    selectedIcon: tabIcon(i, true),
                    label: item.label,
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: AppBottomNav(
        currentIndex: navigationShell.currentIndex,
        items: items,
        onTap: onTap,
      ),
    );
  }
}

/// The Android tab bar: Material 3 NavigationBar in our colours, our icon
/// font and the child's initial on Profile, following dark mode.
class _AndroidTabBar extends ConsumerWidget {
  final int currentIndex;
  final List<AppBottomNavItem> items;
  final ValueChanged<int> onTap;

  const _AndroidTabBar({
    required this.currentIndex,
    required this.items,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    Widget icon(AppBottomNavItem item, bool selected) {
      final color = selected ? scheme.primary : scheme.textSecondary;
      if (item.badge == null) {
        return Icon(
          selected ? item.activeIcon : item.icon,
          size: 24,
          color: color,
        );
      }
      return Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected
              ? scheme.primary
              : (scheme.isDark
                    ? scheme.primary.withValues(alpha: 0.35)
                    : scheme.monogramFill),
        ),
        child: Text(
          item.badge!,
          textScaler: TextScaler.noScaling,
          style: AppTypography.typeMonogram.copyWith(
            color: selected
                ? (scheme.isDark ? scheme.background : Colors.white)
                : (scheme.isDark ? scheme.textPrimary : scheme.primaryStrong),
          ),
        ),
      );
    }

    return NavigationBarTheme(
      data: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => AppTypography.typeCaption.copyWith(
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.textSecondary,
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.hairline)),
        ),
        child: NavigationBar(
          selectedIndex: currentIndex,
          onDestinationSelected: onTap,
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          indicatorColor: scheme.primary.withValues(alpha: 0.14),
          destinations: [
            for (final item in items)
              NavigationDestination(
                icon: icon(item, false),
                selectedIcon: icon(item, true),
                label: item.label,
              ),
          ],
        ),
      ),
    );
  }
}
