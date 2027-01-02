import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../theme/app_motion.dart';
import '../../theme/theme_provider.dart';
import 'soft_glass.dart';

/// A Liquid Glass card drawn in Flutter, so iOS and Android look the same.
/// Falls back to [SoftGlass] (opaque there) under high contrast or reduced
/// motion.
class LiquidGlassCard extends ConsumerWidget {
  final Widget child;
  final double radius;

  const LiquidGlassCard({super.key, required this.child, required this.radius});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    if (MediaQuery.highContrastOf(context) || AppMotion.isReduced(context)) {
      return SoftGlass(
        borderRadius: BorderRadius.circular(radius),
        child: child,
      );
    }
    final settings = scheme.isDark
        ? LiquidGlassSettings.ios27Dark
        : LiquidGlassSettings.ios27Light.copyWith(
            // Clearer than the system's regular glass: the panel behind is
            // already pale.
            glassColor: const Color(0x70FFFFFF),
            // The preset's 2.1 turns our pale blues neon.
            saturation: 1.15,
          );
    return GlassContainer(
      useOwnLayer: true,
      // The full shader is too heavy for older Android GPUs.
      quality: Platform.isAndroid
          ? GlassQuality.standard
          : GlassQuality.premium,
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      settings: settings,
      child: child,
    );
  }
}
