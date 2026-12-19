import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../network/connectivity.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_radius.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/theme_provider.dart';

/// Dark banner at the top of a tab's header when the device has no
/// network (G-08), or when it has one but a refresh failed.
class OfflineBanner extends ConsumerWidget {
  /// Null hides Retry, for screens that refresh on their own once the
  /// connection is back.
  final Future<void> Function()? onRetry;
  final bool busy;

  /// False when the device has no network at all (G-08); true when it has
  /// one but the refresh failed.
  final bool connected;

  const OfflineBanner({
    super.key,
    this.onRetry,
    this.busy = false,
    this.connected = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.space4,
          AppSpacing.space2,
          AppSpacing.space2,
          AppSpacing.space2,
        ),
        decoration: BoxDecoration(
          color: scheme.textPrimary,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(
          children: [
            Icon(AppIcons.cloudSlash, color: scheme.background, size: 20),
            const SizedBox(width: AppSpacing.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    connected ? "Couldn't refresh" : "You're offline",
                    style: AppTypography.typeLabel.copyWith(
                      color: scheme.background,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    connected
                        ? 'Showing what was loaded last.'
                        : 'Saving and new plans need a connection.',
                    style: AppTypography.typeCaption.copyWith(
                      color: scheme.background.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
            if (onRetry != null)
              TextButton(
                onPressed: busy ? null : onRetry,
                style: TextButton.styleFrom(foregroundColor: scheme.background),
                child: const Text('Retry'),
              )
            else
              const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}

/// The banner for tabs without their own refresh: shows while the device
/// is offline and goes away by itself once the connection is back.
class OfflineHeaderBanner extends ConsumerWidget {
  const OfflineHeaderBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = !ref.isOnline;
    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: offline
          ? const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.space4),
              child: SizedBox(
                width: double.infinity,
                child: OfflineBanner(connected: false),
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}
