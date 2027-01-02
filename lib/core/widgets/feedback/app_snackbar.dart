import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_radius.dart';
import '../../theme/app_typography.dart';
import '../../theme/theme_provider.dart';
import '../navigation/app_bottom_nav.dart';

/// A short confirmation snackbar (3-5s), with an optional action (e.g.
/// "Undo"). Reads the active [AppColorScheme] via the ambient
/// [ProviderScope] at the [context]'s position — no BuildContext-less
/// styling hacks.
///
/// Pass [aboveTabBar] on the tab pages: the bar floats over the content, so
/// the snackbar would sit behind it.
void showAppSnackbar(
  BuildContext context, {
  required String message,
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
  bool aboveTabBar = false,
  Duration duration = const Duration(seconds: 4),
}) {
  final container = ProviderScope.containerOf(context);
  final scheme = container.read(activeColorSchemeProvider);

  // The scaffold already keeps clear of the home indicator.
  final bottom = aboveTabBar
      ? math.max(
          10.0,
          AppBottomNav.contentPadding(context) -
              MediaQueryData.fromView(View.of(context)).padding.bottom,
        )
      : 10.0;

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(15, 5, 15, bottom),
        backgroundColor: isError ? AppColors.error : scheme.surface,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdRadius),
        content: Text(
          message,
          style: AppTypography.body.copyWith(
            color: isError ? Colors.white : scheme.textPrimary,
          ),
        ),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: isError ? Colors.white : scheme.primary,
                onPressed: onAction,
              )
            : null,
      ),
    );
}
