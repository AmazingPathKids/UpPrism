import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/theme/app_icons.dart';

enum CommunicationAlertChoice { proceed, takeBreak }

/// "Communication works a little differently" (FT-027, V2 deck slide 4):
/// shown before domain 8 to explain that a Not yet leads to a simpler
/// step. Centred card over a dimmed, lightly blurred background; the blur
/// drops to a plain dim when the device asks for less motion or more
/// contrast. Null when dismissed some other way. [onClosed] runs once it has
/// fully faded out.
Future<CommunicationAlertChoice?> showCommunicationAlert(
  BuildContext context, {
  required String childName,
  VoidCallback? onClosed,
}) {
  final route = RawDialogRoute<CommunicationAlertChoice>(
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    pageBuilder: (context, _, _) {
      final media = MediaQuery.of(context);
      final plain = media.disableAnimations || media.highContrast;
      final scrim = ColoredBox(
        color: AppColors.scrim,
        child: const SizedBox.expand(),
      );
      return Stack(
        children: [
          Positioned.fill(
            child: plain
                ? scrim
                : BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                    child: scrim,
                  ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.space4),
                child: CommunicationAlert(childName: childName),
              ),
            ),
          ),
        ],
      );
    },
  );
  if (onClosed != null) route.completed.whenComplete(onClosed);
  return Navigator.of(context, rootNavigator: true).push(route);
}

class CommunicationAlert extends ConsumerWidget {
  final String childName;

  const CommunicationAlert({super.key, required this.childName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final body = AppTypography.typeBody.copyWith(color: scheme.textSecondary);

    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.xl + 4),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.space5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Domain 8 of 8',
              style: AppTypography.typeLabel.copyWith(
                color: scheme.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.space1),
            Semantics(
              header: true,
              child: Text(
                'Communication works a little differently',
                style: AppTypography.typeTitle.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.space3),
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'If you answer '),
                  TextSpan(
                    text: 'Not yet',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.textPrimary,
                    ),
                  ),
                  TextSpan(
                    text:
                        ', the next question asks about a simpler step of the '
                        'same skill. This helps us find where $childName is '
                        'right now.',
                  ),
                ],
              ),
              style: body,
            ),
            const SizedBox(height: AppSpacing.space4),
            // Example: one step leading to the next.
            ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ExampleStep(
                    title: 'Uses short phrases?',
                    example: 'like "more milk"',
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.space3,
                        vertical: AppSpacing.space2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: AppRadius.pillRadius,
                      ),
                      child: Text(
                        '○○○ Not yet',
                        style: AppTypography.typeLabel.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    border: scheme.hairline,
                    fill: scheme.surface,
                  ),
                  Center(
                    child: Icon(
                      AppIcons.arrowDown,
                      size: 20,
                      color: scheme.textSecondary,
                    ),
                  ),
                  _ExampleStep(
                    title: 'Uses single words?',
                    example: 'like "milk"',
                    trailing: Text(
                      'Asked next',
                      style: AppTypography.typeLabel.copyWith(
                        color: scheme.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    border: scheme.hairline,
                    fill: scheme.surface,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.space4),
            Text(
              'You may see a few extra questions here. Your earlier answer '
              'stays on screen, locked.',
              style: body,
            ),
            const SizedBox(height: AppSpacing.space5),
            AppButton.primary(
              label: 'Continue',
              trailingIcon: AppIcons.arrowRight,
              onPressed: () =>
                  Navigator.of(context).pop(CommunicationAlertChoice.proceed),
            ),
            const SizedBox(height: AppSpacing.space2),
            AppButton.tertiary(
              label: 'Take a break',
              expand: true,
              onPressed: () =>
                  Navigator.of(context).pop(CommunicationAlertChoice.takeBreak),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExampleStep extends ConsumerWidget {
  final String title;
  final String example;
  final Widget trailing;
  final Color border;
  final Color fill;

  const _ExampleStep({
    required this.title,
    required this.example,
    required this.trailing,
    required this.border,
    required this.fill,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.space4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppRadius.lg + 4),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.typeCardTitle.copyWith(
                    color: scheme.textPrimary,
                  ),
                ),
                Text(
                  example,
                  style: AppTypography.typeLabel.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.space2),
          trailing,
        ],
      ),
    );
  }
}
