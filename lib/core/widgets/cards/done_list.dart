import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_icons.dart';
import '../../theme/app_radius.dart';
import '../../theme/app_shadows.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/theme_provider.dart';
import '../navigation/nav_tint.dart';
import 'raised_surface.dart';

/// Completed activities in one green card, a row each.
class DoneList extends ConsumerWidget {
  final List<DoneListRow> rows;

  const DoneList({super.key, required this.rows});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final radius = BorderRadius.circular(AppRadius.xl);
    // The glass tab bar turns its selected tab white over it.
    return NavTintSurface(
      child: RaisedSurface(
        borderRadius: radius,
        shadows: AppShadows.raisedLg(scheme),
        borderColor: Colors.white.withValues(alpha: 0.08),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (final (i, row) in rows.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: scheme.onPrimary.withValues(alpha: 0.2),
                    ),
                  row,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DoneListRow extends ConsumerWidget {
  final IconData icon;
  final String title;
  final String area;

  /// When it was done, if that isn't obvious.
  final String? when;

  /// How long it took.
  final String? took;
  final String semanticLabel;
  final VoidCallback? onTap;

  const DoneListRow({
    super.key,
    required this.icon,
    required this.title,
    required this.area,
    this.when,
    this.took,
    required this.semanticLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = ref.watch(activeColorSchemeProvider).onPrimary;
    final caption = AppTypography.typeCaption.copyWith(color: color);
    // Large text: the details go under the title, so neither gets squeezed.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final check = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(AppIcons.checkCircleFill, size: 16, color: color),
        const SizedBox(width: AppSpacing.space1),
        Text(took ?? when ?? 'Done', style: caption),
      ],
    );
    final details = [
      if (when != null && took != null) ...[
        Text(when!, style: caption),
        const SizedBox(height: 2),
      ],
      check,
    ];
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.typeLabel.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      area,
                      style: caption.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (stacked) ...[const SizedBox(height: 2), ...details],
                  ],
                ),
              ),
              if (!stacked) ...[
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: details,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
