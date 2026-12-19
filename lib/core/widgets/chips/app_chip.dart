import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_radius.dart';
import '../../theme/app_typography.dart';
import '../../theme/theme_provider.dart';
import '../cards/raised_surface.dart';

/// A neutral chip labeling a developmental domain.
class DomainChip extends ConsumerWidget {
  final String domain;
  final IconData? icon;

  const DomainChip({super.key, required this.domain, this.icon});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);

    return Semantics(
      label: domain,
      child: Container(
        constraints: const BoxConstraints(minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: AppRadius.pillRadius,
          border: Border.all(color: scheme.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: scheme.textSecondary),
              const SizedBox(width: 6),
            ],
            // Flexible (not a bare Text) so the label wraps instead of
            // hard-overflowing when something constrains this chip's
            // width — e.g. at large system text scale inside a Row that
            // doesn't give it unlimited space. Domain chips are still
            // meant to be short one-line labels in normal use; this is
            // the fallback for when they're not.
            Flexible(
              child: Text(
                domain,
                softWrap: true,
                style: AppTypography.caption.copyWith(
                  color: scheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A selectable filter chip. Selected = the raised teal finish with
/// on-primary text; unselected = theme `surface` with a translucent edge.
///
/// Named `AppFilterChip` (not `FilterChip`) to avoid colliding with
/// Flutter's own `material.dart` `FilterChip`.
class AppFilterChip extends ConsumerWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool>? onChanged;

  const AppFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final disabled = onChanged == null;

    final raised = selected && !disabled;
    final textColor = disabled
        ? scheme.disabledText
        : (selected ? scheme.onPrimary : scheme.textPrimary);

    final tap = disabled ? null : () => onChanged!(!selected);
    // The chip itself is 38 tall; the tap area stays 48 around it.
    return Semantics(
      button: true,
      selected: selected,
      enabled: !disabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: tap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            child: _wrap(
              raised: raised,
              fill: scheme.surface,
              border: scheme.hairline,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: AppRadius.pillRadius,
                  onTap: tap,
                  child: Container(
                    // Grows with the label at large text sizes.
                    constraints: const BoxConstraints(minHeight: 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    // Row+Flexible (not a bare centered Text) so the label
                    // wraps instead of hard-overflowing when constrained.
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            softWrap: true,
                            textAlign: TextAlign.center,
                            style: AppTypography.label.copyWith(
                              color: textColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Selected chips use the shared raised finish; everything else is flat.
  Widget _wrap({
    required bool raised,
    required Color fill,
    required Color border,
    required Widget child,
  }) {
    if (raised) {
      return RaisedSurface(glow: false, child: child);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: AppRadius.pillRadius,
        border: Border.all(color: border, width: 1),
      ),
      child: child,
    );
  }
}
