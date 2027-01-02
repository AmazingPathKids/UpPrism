import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/theme_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_typography.dart';
import '../navigation/app_bottom_nav.dart';

/// The round back button at the top left of auth and onboarding screens:
/// a 40pt circle with a 1px border, inside a 44pt tap area (Apple's
/// minimum). Disabled when [onPressed] is null.
class AppBackButton extends ConsumerWidget {
  final VoidCallback? onPressed;

  /// The questionnaire's Close uses the same circle with an X.
  final IconData icon;
  final String semanticLabel;

  /// The circle's size. The questionnaire's bottom bar matches the 56pt
  /// Next button; the tap area never drops below 44pt.
  final double size;

  /// Set while a blurred layer covers the page. iOS blurs the system glass
  /// button apart from the page, as a grey square, so a drawn one stands in.
  final bool underBlur;

  const AppBackButton({
    super.key,
    required this.onPressed,
    this.icon = AppIcons.arrowLeft,
    this.semanticLabel = 'Back',
    this.size = 40,
    this.underBlur = false,
  });

  static const double _minTap = 44;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final disabled = onPressed == null;
    // Trial: the platform's own back button. The 56pt bottom-bar circle
    // in the questionnaire stays as it is.
    if (AppBottomNav.useNative && size <= 48) {
      return _native(
        context,
        scheme.primary,
        scheme.textPrimary,
        scheme.disabledText,
        scheme.surface,
        scheme.hairline,
        disabled,
      );
    }
    return Semantics(
      button: true,
      enabled: !disabled,
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size < _minTap ? _minTap : size,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Center(
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surface,
                  border: Border.all(color: scheme.hairline),
                ),
                child: Icon(
                  icon,
                  size: size > 48 ? 24 : 20,
                  color: disabled ? scheme.disabledText : scheme.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _native(
    BuildContext context,
    Color tint,
    Color ink,
    Color off,
    Color surface,
    Color hairline,
    bool disabled,
  ) {
    final back = icon == AppIcons.arrowLeft;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    if (ios && !PlatformInfo.isIOS26OrHigher()) {
      // iOS 18 and earlier: the classic "‹ Back". The package's fallback
      // for the glass button can't draw the chevron.
      final color = disabled ? off : tint;
      return Semantics(
        button: true,
        enabled: !disabled,
        label: semanticLabel,
        excludeSemantics: true,
        child: CupertinoButton(
          padding: const EdgeInsets.only(right: 8),
          minimumSize: const Size(_minTap, _minTap),
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(back ? CupertinoIcons.back : icon, size: 28, color: color),
              if (back)
                Text(
                  'Back',
                  style: AppTypography.typeBody.copyWith(
                    fontSize: 17,
                    color: color,
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (ios && underBlur) {
      return ExcludeSemantics(
        child: Container(
          width: _minTap,
          height: _minTap,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: surface,
            border: Border.all(color: hairline),
          ),
          child: Icon(icon, size: 20, color: disabled ? off : ink),
        ),
      );
    }
    if (ios) {
      // The system's Liquid Glass button on iOS 26+, as in the
      // navigation bar of Apple's own apps.
      return Semantics(
        button: true,
        enabled: !disabled,
        label: semanticLabel,
        excludeSemantics: true,
        child: SizedBox.square(
          dimension: _minTap,
          child: AdaptiveButton.sfSymbol(
            onPressed: onPressed,
            enabled: !disabled,
            sfSymbol: SFSymbol(
              back ? 'chevron.left' : 'xmark',
              size: 18,
              color: disabled ? off : ink,
            ),
            useSmoothRectangleBorder: false,
            borderRadius: BorderRadius.circular(_minTap / 2),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      enabled: !disabled,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: 48,
            child: Icon(
              back ? Icons.arrow_back : icon,
              size: 24,
              color: disabled ? off : ink,
            ),
          ),
        ),
      ),
    );
  }
}
