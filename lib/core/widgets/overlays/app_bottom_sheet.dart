import 'dart:async';
import 'dart:math' as math;

import 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show AdaptiveBottomSheet, AdaptiveSheetDetent, PlatformInfo;
// DetentSheet does the drag and the snapping to detents for the package's
// own sheets; it isn't exported on its own.
// ignore: implementation_imports
import 'package:adaptive_platform_ui/src/widgets/detent_sheet.dart'
    show DetentSheet, SheetGrabber;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/theme_provider.dart';

export 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show AdaptiveSheetDetent;

/// Shows a secondary task in a bottom sheet that meets the screen edges on
/// every iOS version (the iOS sheet, opaque in our surface colour) and a
/// Material sheet on Android. It opens at the height of its contents (scrolling
/// when they're taller than the screen) and dismisses when dragged down.
/// Pass [detents] to rest at fixed heights instead.
///
/// Also the base for the select/dropdown field pattern (see
/// inputs/app_select_field.dart) — don't bury choices in a long wheel
/// picker.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = true,
  List<AdaptiveSheetDetent>? detents,

  /// Opens above the bottom-nav shell, so the tab bar doesn't cover it.
  bool useRootNavigator = false,

  /// Actions kept in reach below the scrolling contents.
  WidgetBuilder? footer,

  /// Defaults to the surface colour. Use the page background when the
  /// contents are surface-coloured cards.
  Color Function(AppColorScheme scheme)? background,
}) async {
  final scheme = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(activeColorSchemeProvider);
  // Read while the sheet is open too, so it follows a switch between light
  // and dark along with its contents.
  Color colorOf(AppColorScheme s) => background?.call(s) ?? s.surface;
  final media = MediaQuery.of(context);
  final body = _Body(builder: builder, aboveFooter: footer != null);
  final actions = footer == null ? null : _Footer(builder: footer);
  final footerMeasured = actions == null
      ? Future<double?>.value(0)
      : _measure(context, actions, media.size.width);

  var resting = detents;
  if (resting == null) {
    final (bodyHeight, actionsHeight) = await (
      _measure(context, body, media.size.width),
      footerMeasured,
    ).wait;
    if (!context.mounted) return null;
    final content = bodyHeight == null || actionsHeight == null
        ? null
        : bodyHeight + actionsHeight;
    final ios = PlatformInfo.isIOS;
    // Height the sheet's fractions are of, and what it adds to the contents.
    final available =
        media.size.height - media.padding.top - (ios ? _iosTopGap : 0);
    final chrome = showDragHandle ? (ios ? _iosGrabber : _materialHandle) : 0.0;
    final fit = content == null
        ? 0.5
        : ((content + chrome) / available).clamp(0.2, _tallest);
    resting = [AdaptiveSheetDetent.fraction(fit)];
  }

  final footerHeight = await footerMeasured ?? 0;
  if (!context.mounted) return null;
  Widget contents(BuildContext context, ScrollController controller) {
    final scrolling = SingleChildScrollView(
      controller: controller,
      child: body,
    );
    return _SheetColor(
      colorOf: colorOf,
      child: actions == null
          ? scrolling
          : LayoutBuilder(
              // Dragged shorter than the footer, the footer slides off the
              // bottom instead of overflowing.
              builder: (context, constraints) {
                final height = math.max(constraints.maxHeight, footerHeight);
                return ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: height,
                    maxHeight: height,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: scrolling),
                        actions,
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  // On iOS 26+ the package floats short sheets off the screen edges, so iOS
  // uses our own route: edge to edge at every height.
  if (PlatformInfo.isIOS) {
    return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
      _EdgeSheetRoute<T>(
        detents: resting,
        showDragHandle: showDragHandle,
        colorOf: colorOf,
        scrollableBuilder: contents,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
      ),
    );
  }
  return AdaptiveBottomSheet.show<T>(
    context: context,
    detents: resting,
    showDragHandle: showDragHandle,
    useRootNavigator: useRootNavigator,
    backgroundColor: colorOf(scheme),
    scrollableBuilder: contents,
  );
}

// adaptive_platform_ui's sheet geometry.
const _iosTopGap = 10.0;
const _iosGrabber = 20.0;

/// Top corner radius of the iOS 26 sheet.
const _sheetRadius = 36.0;
const _materialHandle = kMinInteractiveDimension;

/// Just under full height, so a long sheet stays the same kind of sheet
/// (full height alone is the page sheet on iOS) and scrolls.
const _tallest = 0.98;

class _Body extends StatelessWidget {
  final WidgetBuilder builder;

  /// The footer keeps clear of the home indicator instead.
  final bool aboveFooter;

  const _Body({required this.builder, required this.aboveFooter});

  @override
  Widget build(BuildContext context) {
    // The sheet keeps clear of the home indicator here. Contents see no
    // bottom padding, so a SafeArea inside doesn't add it twice.
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.space2,
        AppSpacing.space2,
        AppSpacing.space2,
        aboveFooter ? AppSpacing.space2 : AppSpacing.space4 + bottom,
      ),
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: Builder(builder: builder),
      ),
    );
  }
}

class _SheetColor extends ConsumerWidget {
  final Color Function(AppColorScheme) colorOf;
  final Widget child;

  const _SheetColor({required this.colorOf, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
    color: colorOf(ref.watch(activeColorSchemeProvider)),
    child: child,
  );
}

class _Footer extends StatelessWidget {
  final WidgetBuilder builder;

  const _Footer({required this.builder});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      AppSpacing.space2,
      AppSpacing.space2,
      AppSpacing.space2,
      AppSpacing.space2 + MediaQuery.paddingOf(context).bottom,
    ),
    child: MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      child: Builder(builder: builder),
    ),
  );
}

/// Lays the contents out once, off screen, to find their height.
Future<double?> _measure(BuildContext context, Widget child, double width) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return Future.value(null);
  final done = Completer<double?>();
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Offstage(
      // No height limit, as in the sheet, or a lone button would stretch to
      // the whole screen.
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        child: SizedBox(
          width: width,
          child: Material(
            type: MaterialType.transparency,
            child: KeyedSubtree(key: key, child: child),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    done.complete(box?.hasSize == true ? box!.size.height : null);
    entry.remove();
  });
  WidgetsBinding.instance.scheduleFrame();
  return done.future;
}

/// The iOS sheet, edge to edge and opaque at every height, with the rounded
/// top of the iOS 26 sheet.
class _EdgeSheetRoute<T> extends PopupRoute<T> {
  _EdgeSheetRoute({
    required this.detents,
    required this.showDragHandle,
    required this.colorOf,
    required this.scrollableBuilder,
    required this.barrierLabel,
  });

  final List<AdaptiveSheetDetent> detents;
  final bool showDragHandle;
  final Color Function(AppColorScheme) colorOf;
  final ScrollableWidgetBuilder scrollableBuilder;

  @override
  final String barrierLabel;

  @override
  Color get barrierColor => const Color(0x33000000);

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 450);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: media.padding.top + _iosTopGap,
        bottom: media.viewInsets.bottom,
      ),
      child: MediaQuery(
        data: media
            .removeViewInsets(removeBottom: true)
            .removePadding(removeTop: true),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          child: DetentSheet(
            detents: detents,
            isDismissible: true,
            dragHandle: showDragHandle ? const SheetGrabber() : null,
            chromeBuilder: (context, extent, child) => ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(_sheetRadius),
              ),
              child: _SheetColor(colorOf: colorOf, child: child),
            ),
            scrollableBuilder: scrollableBuilder,
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.fastEaseInToSlowEaseOut,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(curved),
      child: child,
    );
  }
}
