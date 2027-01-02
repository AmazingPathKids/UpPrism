import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/widgets/feedback/offline_banner.dart';
import '../../../../core/widgets/layout/status_bar_backing.dart';
import '../../../../core/widgets/navigation/app_bottom_nav.dart';
import '../../../../core/monitoring/analytics_event.dart';
import '../../../../core/monitoring/analytics_service.dart';
import '../../../../core/network/error_catalogue.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/hold_to_confirm_button.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/overlays/app_bottom_sheet.dart';
import '../../../assessment/domain/results_sections.dart';
import '../../../auth/data/auth_gateway.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../dashboard/data/dashboard_repository.dart';
import '../../../onboarding/data/child_repository.dart';
import '../../../onboarding/domain/models/child_model.dart';
import '../../../onboarding/presentation/providers/onboarding_provider.dart';
import '../../../progress/data/assessment_history_repository.dart';
import '../../data/child_export.dart';
import '../../data/practice_reminder.dart';
import '../widgets/delete_account_dialog.dart';
import '../widgets/practice_reminder_sheet.dart';
import '../../../../core/theme/app_icons.dart';

// Profile tab (FT-053, spec 10.7.8/10.7.9). Bottom-nav tab, no back
// button. Sign-out needs no navigation: route_guards.dart sends the user to
// /sign-in the moment authProvider flips to signed out.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final child = ref.watch(childNotifierProvider);
    final theme = ref.watch(themeNotifierProvider);
    final email = ref.watch(authGatewayProvider).currentUserEmail;
    final focus = child == null
        ? null
        : ref.watch(dashboardHomeProvider(child.id)).valueOrNull?.focusAreas;
    final history = child == null
        ? null
        : ref.watch(assessmentHistoryProvider(child.id)).valueOrNull;

    return Scaffold(
      backgroundColor: scheme.background,
      body: StatusBarBacking(
        child: ListView(
          padding: EdgeInsets.only(
            bottom: AppBottomNav.contentPadding(context),
          ),
          children: [
            _Header(child: child),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (child != null) ...[
                    _SectionTitle(child.name),
                    _Group(
                      rows: [
                        _Row(
                          icon: AppIcons.target,
                          title: 'Focus areas',
                          value: focus == null
                              ? null
                              : '${focus.length} chosen',
                          onTap: focus == null || focus.isEmpty
                              ? null
                              : () => _showFocus(context, child, focus),
                        ),
                        _Row(
                          icon: AppIcons.clockCounterClockwise,
                          title: 'Questionnaire history',
                          value: history == null
                              ? null
                              : '${history.scored.length}',
                          onTap: () {
                            ref
                                    .read(
                                      progressOpensDevelopmentProvider.notifier,
                                    )
                                    .state =
                                true;
                            context.go(AppRoutes.progress);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                  ],
                  const _SectionTitle('Your account'),
                  _Group(
                    rows: [
                      _Row(
                        icon: AppIcons.envelopeSimple,
                        title: 'Email',
                        value: email,
                      ),
                      _Row(
                        icon: AppIcons.lock,
                        title: 'Password',
                        onTap: email == null
                            ? null
                            : () => _showPassword(context, ref, email),
                      ),
                      const _PracticeReminderRow(),
                      _Row(
                        icon: AppIcons.sun,
                        title: 'Appearance',
                        value:
                            '${themeName(scheme.family)}, '
                            '${_modeName(theme.themeMode)}',
                        onTap: () => _showAppearance(context, child?.id),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  const _SectionTitle('Privacy'),
                  _Group(
                    rows: [
                      _Row(
                        icon: AppIcons.shieldCheck,
                        title: 'Privacy and consent',
                        onTap: () => context.push(AppRoutes.privacy),
                      ),
                      if (child != null) _DownloadRow(child: child),
                    ],
                  ),
                  const SizedBox(height: 26),
                  const _SectionTitle('Help'),
                  _Group(
                    rows: [
                      _Row(
                        key: const ValueKey('help-support'),
                        icon: AppIcons.question,
                        title: 'Help and support',
                        onTap: () => _showHelp(context),
                      ),
                      _Row(
                        icon: AppIcons.info,
                        title: 'About UpPrism',
                        onTap: () => _showAbout(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  _SignOut(
                    onPressed: () {
                      // Fired before the async signOut(): the guard can tear
                      // this widget down as soon as auth flips.
                      ref
                          .read(analyticsServiceProvider)
                          .capture(const SignoutCompleted());
                      ref.read(analyticsServiceProvider).reset();
                      ref.read(authProvider.notifier).signOut();
                    },
                  ),
                  const SizedBox(height: 12),
                  HoldToConfirmButton(
                    key: const ValueKey('delete-account'),
                    label: 'Hold to delete account',
                    semanticLabel: 'Delete account',
                    color: _deleteColor(scheme),
                    background: _deleteColor(scheme)
                        .withValues(alpha: scheme.isDark ? 0.14 : 0.08),
                    border: Colors.transparent,
                    onConfirmed: () => _deleteAccount(context, ref, child),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// FT-055: held to open, confirmed by password, deleted on the server,
  /// then sign out. Sign-out
  /// clears this parent's data on the device (user_scope.dart).
  Future<void> _deleteAccount(
    BuildContext context,
    WidgetRef ref,
    ChildModel? child,
  ) async {
    final deleted = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierColor: AppColors.scrim,
      builder: (_) => DeleteAccountDialog(childName: child?.name),
    );
    if (deleted != true) return;
    // Best effort: the daily event shouldn't outlive the account.
    try {
      if (await ref.read(practiceReminderProvider.future) != null) {
        await ref.read(practiceReminderProvider.notifier).turnOff();
      }
    } catch (e) {
      debugPrint('Removing the practice reminder failed: $e');
    }
    if (child != null) {
      await ref
          .read(themeNotifierProvider.notifier)
          .setFamilyOverride(child.id, null);
    }
    // This device only: the account is already gone on the server.
    await ref.read(authGatewayProvider).signOut();
  }

  static String _modeName(AppThemeMode mode) => switch (mode) {
    AppThemeMode.light => 'Light',
    AppThemeMode.dark => 'Dark',
    AppThemeMode.system => 'System',
  };

  void _showFocus(
    BuildContext context,
    ChildModel child,
    List<DashboardFocus> focus,
  ) {
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => _Sheet(
        title: "${child.name}'s focus areas",
        children: [
          _Group(
            rows: [
              for (final f in focus)
                _InfoRow(
                  '${f.rank}. ${ResultsSections.nameOf(f.domainCode)}',
                  value: f.displayLevel,
                ),
            ],
          ),
          const SizedBox(height: 12),
          const _SheetNote(
            'They come from the latest questionnaire. Take it again from '
            'Progress, Development to choose new ones.',
          ),
        ],
      ),
    );
  }

  void _showPassword(BuildContext context, WidgetRef ref, String email) {
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _PasswordSheet(email: email),
    );
  }

  void _showAppearance(BuildContext context, String? childId) {
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _AppearanceSheet(childId: childId),
    );
  }

  Future<void> _showHelp(BuildContext context) async {
    String version = '';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version} (${info.buildNumber})';
    } catch (_) {}
    if (!context.mounted) return;
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _HelpSheet(version: version),
    );
  }

  Future<void> _showAbout(BuildContext context) async {
    String version = '';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version} (${info.buildNumber})';
    } catch (_) {}
    if (!context.mounted) return;
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _Sheet(
        title: 'About UpPrism',
        children: [
          _Group(
            rows: [
              const _InfoRow(
                'Support, not a diagnosis',
                body:
                    'UpPrism helps you notice what your child is doing and '
                    'practise together at home. It is not a diagnosis and '
                    'does not replace a professional.',
              ),
              if (version.isNotEmpty) _InfoRow('Version', value: version),
            ],
          ),
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  final ChildModel? child;

  const _Header({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(20, top + 18, 20, 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: scheme.panelColors,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(34)),
        boxShadow: scheme.isDark ? null : AppShadows.elev3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const OfflineHeaderBanner(),
          Semantics(
            header: true,
            child: Text(
              'Profile',
              style: AppTypography.typeDisplay.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          if (child != null) ...[
            const SizedBox(height: 18),
            _ChildCard(child: child!),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends ConsumerWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 10),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: AppTypography.typeSection.copyWith(color: scheme.textPrimary),
        ),
      ),
    );
  }
}

class _Group extends ConsumerWidget {
  final List<Widget> rows;

  const _Group({required this.rows});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final divider = scheme.divider;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.hairline),
        boxShadow: scheme.isDark ? null : AppShadows.elev1,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: divider),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Download the child's data (FT-077): fetched from the server, then handed
/// to the share sheet as a JSON file.
class _DownloadRow extends ConsumerStatefulWidget {
  final ChildModel child;
  const _DownloadRow({required this.child});

  @override
  ConsumerState<_DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends ConsumerState<_DownloadRow> {
  bool _busy = false;

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      final export = await ref
          .read(childExportRepositoryProvider)
          .export(widget.child.id);
      await ref.read(shareFileProvider)(
        encodeExport(export),
        exportFileName(widget.child.name, DateTime.now()),
        origin,
      );
    } catch (e) {
      debugPrint('Downloading the child data failed: $e');
      if (mounted) {
        showAppSnackbar(
          context,
          message: ErrorCatalogue.p06.message!,
          isError: true,
          aboveTabBar: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.child.name.trim();
    return KeyedSubtree(
      key: const ValueKey('download-data'),
      child: _Row(
        icon: AppIcons.downloadSimple,
        title: name.isEmpty ? 'Download data' : "Download $name's data",
        value: _busy ? 'Preparing' : null,
        onTap: _busy ? null : _download,
      ),
    );
  }
}

/// The daily practice slot in the phone's calendar (SCRUM-128).
class _PracticeReminderRow extends ConsumerStatefulWidget {
  const _PracticeReminderRow();

  @override
  ConsumerState<_PracticeReminderRow> createState() =>
      _PracticeReminderRowState();
}

class _PracticeReminderRowState extends ConsumerState<_PracticeReminderRow> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    try {
      await showPracticeReminder(context, ref);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reminder = ref.watch(practiceReminderProvider);
    final set = reminder.valueOrNull;
    return _Row(
      key: const ValueKey('practice-reminder'),
      icon: AppIcons.calendarBlank,
      title: 'Practice reminder',
      value: set != null
          ? TimeOfDay(hour: set.hour, minute: set.minute).format(context)
          : reminder.isLoading
          ? null
          : 'Off',
      onTap: _open,
    );
  }
}

class _Row extends ConsumerWidget {
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  const _Row({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    // Large text: the value goes under the title.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 24;
    final valueText = value == null
        ? null
        : Text(
            value!,
            maxLines: stacked ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          );
    final titleText = Text(
      title,
      style: AppTypography.typeBody.copyWith(
        fontWeight: FontWeight.w500,
        color: scheme.textPrimary,
      ),
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 55),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 22, color: scheme.primary),
            const SizedBox(width: 14),
            if (stacked && valueText != null)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [titleText, valueText],
                ),
              )
            else if (valueText != null) ...[
              Flexible(flex: 0, child: titleText),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: valueText,
                ),
              ),
            ] else
              Expanded(child: titleText),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(AppIcons.caretRight, size: 20, color: scheme.textSecondary),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: value == null ? title : '$title, $value',
      excludeSemantics: true,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

class _SignOut extends ConsumerWidget {
  final VoidCallback onPressed;

  const _SignOut({required this.onPressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Material(
      color: scheme.textPrimary.withValues(alpha: scheme.isDark ? 0.08 : 0.05),
      shape: const StadiumBorder(),
      child: InkWell(
        key: const ValueKey('sign-out'),
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Center(
            child: Text(
              'Sign out',
              style: AppTypography.typeBodyStrong.copyWith(
                fontSize: 16,
                color: scheme.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Sheet extends ConsumerWidget {
  final String title;
  final List<Widget> children;

  const _Sheet({required this.title, required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: AppTypography.typeSection.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SheetNote extends ConsumerWidget {
  final String text;

  const _SheetNote(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Text(
      text,
      style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
    );
  }
}

/// Light, Dark or System. System is the default; the look stays Sprout.
/// Shown name of a theme family. Sprout is "Original" to parents.
String themeName(ThemeFamily f) => switch (f) {
  ThemeFamily.sprout => 'Original',
  ThemeFamily.ocean => 'Ocean',
  ThemeFamily.blossom => 'Blossom',
};

/// Theme (Original, Ocean, Blossom) and mode (System, Light, Dark), each
/// with a small preview drawn in its own colours. The theme is remembered
/// per child on this device; the mode is for the whole app.
/// A row in a sheet's card: a line of text, an optional note under it and
/// an optional value on the right.
class _InfoRow extends ConsumerWidget {
  final String title;
  final String? body;
  final String? value;

  const _InfoRow(this.title, {this.body, this.value});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.typeBody.copyWith(
                    fontWeight: FontWeight.w500,
                    color: scheme.textPrimary,
                  ),
                ),
                if (body != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    body!,
                    style: AppTypography.typeBody.copyWith(
                      color: scheme.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 12),
            Text(
              value!,
              style: AppTypography.typeBody.copyWith(
                color: scheme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AppearanceSheet extends ConsumerWidget {
  final String? childId;

  const _AppearanceSheet({required this.childId});

  static const _themeNotes = {
    ThemeFamily.sprout: 'Calm teal',
    ThemeFamily.ocean: 'Soft blue',
    ThemeFamily.blossom: 'Muted rose and lilac',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final state = ref.watch(themeNotifierProvider);
    final notifier = ref.read(themeNotifierProvider.notifier);
    final dark = state.resolvedIsDark;
    return _Sheet(
      title: 'Appearance',
      children: [
        if (childId != null) ...[
          _SheetHeading('Theme'),
          for (final f in ThemeFamily.values)
            _AppearanceOption(
              key: ValueKey('theme-${f.name}'),
              label: themeName(f),
              note: _themeNotes[f]!,
              selected: scheme.family == f,
              preview: _ThemePreview(light: AppColors.of(f, isDark: dark)),
              onTap: () => notifier.setFamilyOverride(childId!, f),
            ),
          const SizedBox(height: 16),
        ],
        _SheetHeading('Mode'),
        for (final m in const [
          AppThemeMode.system,
          AppThemeMode.light,
          AppThemeMode.dark,
        ])
          _AppearanceOption(
            key: ValueKey('mode-${m.name}'),
            label: ProfilePage._modeName(m),
            note: switch (m) {
              AppThemeMode.system => 'Follows your phone',
              AppThemeMode.light => null,
              AppThemeMode.dark => null,
            },
            selected: state.themeMode == m,
            preview: _ThemePreview(
              light: AppColors.of(
                scheme.family,
                isDark: m == AppThemeMode.dark,
              ),
              dark: m == AppThemeMode.system
                  ? AppColors.of(scheme.family, isDark: true)
                  : null,
            ),
            onTap: () => notifier.setThemeMode(m),
          ),
      ],
    );
  }
}

class _SheetHeading extends ConsumerWidget {
  final String text;

  const _SheetHeading(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AppTypography.typeCaption.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// One choice: preview, label (and note), radio.
class _AppearanceOption extends ConsumerWidget {
  final String label;
  final String? note;
  final bool selected;
  final Widget preview;
  final VoidCallback onTap;

  const _AppearanceOption({
    super.key,
    required this.label,
    this.note,
    required this.selected,
    required this.preview,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: note == null ? label : '$label, $note',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              preview,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppTypography.typeBody.copyWith(
                        fontWeight: FontWeight.w500,
                        color: scheme.textPrimary,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note!,
                        style: AppTypography.typeCaption.copyWith(
                          color: scheme.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                selected ? AppIcons.radioButtonFill : AppIcons.circle,
                color: selected ? scheme.primary : scheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tiny screen in a theme's colours: soft top panel, a raised pill and
/// a card. With [dark] it's split down the middle, light left, dark right
/// (for System).
class _ThemePreview extends StatelessWidget {
  final AppColorScheme light;
  final AppColorScheme? dark;

  const _ThemePreview({required this.light, this.dark});

  static const _w = 64.0;
  static const _h = 48.0;

  @override
  Widget build(BuildContext context) {
    final border = light.hairline;
    return ExcludeSemantics(
      child: Container(
        width: _w,
        height: _h,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: dark == null
            ? _Mini(scheme: light)
            : Stack(
                children: [
                  Positioned.fill(child: _Mini(scheme: light)),
                  Positioned.fill(
                    child: ClipRect(
                      clipper: const _RightHalf(),
                      child: _Mini(scheme: dark!),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _RightHalf extends CustomClipper<Rect> {
  const _RightHalf();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height);

  @override
  bool shouldReclip(_RightHalf oldClipper) => false;
}

class _Mini extends StatelessWidget {
  final AppColorScheme scheme;

  const _Mini({required this.scheme});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: scheme.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 20,
            padding: const EdgeInsets.fromLTRB(7, 6, 7, 0),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: scheme.panelColors,
              ),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(8),
              ),
            ),
            alignment: Alignment.topLeft,
            child: Container(
              width: 22,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.textPrimary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 5, 7, 0),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 9,
                  decoration: BoxDecoration(
                    gradient: AppShadows.raisedGradient(scheme),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: 9,
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border.all(color: scheme.cardBorder),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 4, 7, 0),
            child: Container(
              width: 30,
              height: 3,
              decoration: BoxDecoration(
                color: scheme.textSecondary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sends a link to change the password to the parent's own email.
class _PasswordSheet extends ConsumerStatefulWidget {
  final String email;

  const _PasswordSheet({required this.email});

  @override
  ConsumerState<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends ConsumerState<_PasswordSheet> {
  bool _sending = false;
  bool _sent = false;
  bool _failed = false;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      await ref
          .read(authGatewayProvider)
          .sendPasswordReset(email: widget.email);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      debugPrint('Sending the password link failed: $e');
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return _Sheet(
      title: 'Change your password',
      children: [
        _SheetNote(
          _sent
              ? 'Link sent to ${widget.email}. Open it on this phone to set a '
                    'new password.'
              : "We'll email a link to ${widget.email} to set a new password.",
        ),
        if (_failed) ...[
          const SizedBox(height: 8),
          Text(
            "Couldn't send the link. Check your connection and try again.",
            style: AppTypography.typeCaption.copyWith(color: AppColors.error),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _sending
              ? null
              : _sent
              ? () => Navigator.of(context).pop()
              : _send,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: scheme.primary,
            shape: const StadiumBorder(),
          ),
          child: Text(
            _sending
                ? 'Sending…'
                : _sent
                ? 'Done'
                : 'Send the link',
            style: AppTypography.typeBodyStrong.copyWith(
              color: scheme.onPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Avatar, name, age and Edit, as on the V2 deck Profile tab.
class _ChildCard extends ConsumerWidget {
  final ChildModel child;
  const _ChildCard({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    final age = ChildAge.of(child.dateOfBirth, DateTime.now());
    final initial = child.name.isEmpty
        ? '?'
        : child.name.characters.first.toUpperCase();
    return Row(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(AppSpacing.space3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [scheme.primary, scheme.primaryStrong],
              ),
            ),
            child: FittedBox(
              child: Text(
                initial,
                style: AppTypography.typeTitle.copyWith(
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.space4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                child.name,
                style: AppTypography.typeTitle.copyWith(
                  color: scheme.textPrimary,
                ),
              ),
              if (age != null)
                Text(
                  age.label,
                  style: AppTypography.typeBody.copyWith(
                    color: scheme.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.space2),
        Semantics(
          button: true,
          label: 'Edit ${child.name}',
          excludeSemantics: true,
          child: Material(
            color: scheme.surface,
            shape: const StadiumBorder(),
            child: InkWell(
              key: const ValueKey('edit-child'),
              customBorder: const StadiumBorder(),
              onTap: () => context.push(AppRoutes.editChild),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space5,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      'Edit',
                      style: AppTypography.typeButton.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Delete account in the muted error red as drawn (spec 10.7.9); the
/// lighter error red on dark.
Color _deleteColor(AppColorScheme scheme) =>
    scheme.isDark ? AppColors.errorDark : const Color(0xFFB4493F);

const supportEmail = 'founder@amazingpathkids.com';

/// mailto link with the subject and app version filled in. Spaces as %20:
/// some mail apps show a `+` from queryParameters literally.
Uri supportMailUri(String version) {
  final body = version.isEmpty ? '' : '\n\n\nUpPrism $version';
  return Uri.parse(
    'mailto:$supportEmail'
    '?subject=${Uri.encodeComponent('UpPrism help')}'
    '&body=${Uri.encodeComponent(body)}',
  );
}

/// Opens the mail app; false when there is none (the simulator, or no
/// account set up).
typedef MailLauncher = Future<bool> Function(Uri uri);

final mailLauncherProvider = Provider<MailLauncher>(
  (_) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  },
);

/// Help and support: a few short answers and a way to email us. Without a
/// mail app it shows the address to copy instead.
class _HelpSheet extends ConsumerStatefulWidget {
  final String version;

  const _HelpSheet({required this.version});

  @override
  ConsumerState<_HelpSheet> createState() => _HelpSheetState();
}

class _HelpSheetState extends ConsumerState<_HelpSheet> {
  bool _noMailApp = false;
  bool _copied = false;

  static const _faqs = [
    (
      'Is UpPrism a diagnosis?',
      'No. It helps you notice what your child does day to day and gives '
          'you activities to practise together. If you are worried about how '
          'your child is developing, talk to your doctor or a specialist.',
    ),
    (
      'Where do the focus areas come from?',
      'From your latest questionnaire. Take it again from Progress, '
          'Development to see what has changed and choose new ones.',
    ),
    (
      'Who can see my child\'s data?',
      'Only you, signed in to your account. You can download it from '
          'Privacy, or delete your account and everything in it.',
    ),
    (
      'Something isn\'t working',
      'Email us and tell us what happened. We read every message.',
    ),
  ];

  Future<void> _email() async {
    final opened = await ref.read(mailLauncherProvider)(
      supportMailUri(widget.version),
    );
    if (!opened && mounted) setState(() => _noMailApp = true);
  }

  // The sheet covers the snackbar, so the button says it instead.
  Future<void> _copy() async {
    await Clipboard.setData(const ClipboardData(text: supportEmail));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return _Sheet(
      title: 'Help and support',
      children: [
        _Group(rows: [for (final (q, a) in _faqs) _InfoRow(q, body: a)]),
        const SizedBox(height: 20),
        if (_noMailApp) ...[
          Text(
            'No mail app opened. You can write to us at:',
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          const SizedBox(height: 4),
          SelectableText(
            supportEmail,
            key: const ValueKey('support-email'),
            style: AppTypography.typeBodyStrong.copyWith(
              color: scheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
        ],
        AppButton.primary(
          key: const ValueKey('help-email-us'),
          label: !_noMailApp
              ? 'Email us'
              : _copied
              ? 'Copied'
              : 'Copy email address',
          onPressed: _noMailApp ? _copy : _email,
        ),
      ],
    );
  }
}
