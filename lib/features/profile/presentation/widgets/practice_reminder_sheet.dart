import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/buttons/app_button.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../../core/widgets/inputs/app_select_field.dart';
import '../../../../core/widgets/overlays/app_bottom_sheet.dart';
import '../../data/practice_reminder.dart';

/// Asks for calendar access if needed, then opens the reminder sheet
/// (SCRUM-128).
Future<void> showPracticeReminder(BuildContext context, WidgetRef ref) async {
  final gateway = ref.read(calendarGatewayProvider);
  List<PhoneCalendar>? calendars;
  try {
    if (await gateway.requestAccess()) {
      calendars = await gateway.writableCalendars();
      // Access may be new, so check the calendar again.
      ref.invalidate(practiceReminderProvider);
      await ref.read(practiceReminderProvider.future);
    }
  } catch (e) {
    debugPrint('Opening the calendars failed: $e');
    if (context.mounted) {
      showAppSnackbar(
        context,
        message: "We couldn't open your calendar. Please try again.",
        isError: true,
        aboveTabBar: true,
      );
    }
    return;
  }
  if (!context.mounted) return;
  await showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (_) => calendars == null || calendars.isEmpty
        ? _CannotAdd(noAccess: calendars == null)
        : PracticeReminderSheet(calendars: calendars),
  );
}

class _Frame extends ConsumerWidget {
  final String note;
  final List<Widget> children;

  const _Frame({required this.note, required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Practice reminder',
              style: AppTypography.typeSection.copyWith(
                color: scheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            note,
            style: AppTypography.typeBody.copyWith(color: scheme.textSecondary),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

class _CannotAdd extends ConsumerWidget {
  /// Otherwise there's access but no calendar to add to.
  final bool noAccess;

  const _CannotAdd({required this.noAccess});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Frame(
    note: noAccess
        ? 'To add your practice time, allow UpPrism to use your calendar in '
              'Settings.'
        : "There's no calendar on this phone to add to. Set one up in your "
              'calendar app, then try again.',
    children: [
      AppButton(
        label: noAccess ? 'Open Settings' : 'OK',
        onPressed: () {
          Navigator.of(context).pop();
          if (noAccess) ref.read(calendarGatewayProvider).openSettings();
        },
      ),
    ],
  );
}

class PracticeReminderSheet extends ConsumerStatefulWidget {
  final List<PhoneCalendar> calendars;

  const PracticeReminderSheet({super.key, required this.calendars});

  @override
  ConsumerState<PracticeReminderSheet> createState() =>
      _PracticeReminderSheetState();
}

class _PracticeReminderSheetState extends ConsumerState<PracticeReminderSheet> {
  late final bool _isOn;
  late TimeOfDay _time;
  late PhoneCalendar _calendar;
  bool _saving = false;
  bool _removing = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final set = ref.read(practiceReminderProvider).valueOrNull;
    _isOn = set != null;
    _time = set == null
        ? const TimeOfDay(hour: 17, minute: 0)
        : TimeOfDay(hour: set.hour, minute: set.minute);
    final all = widget.calendars;
    _calendar =
        all.where((c) => c.id == set?.calendarId).firstOrNull ??
        all.where((c) => c.isPrimary).firstOrNull ??
        all.first;
  }

  Future<void> _run(Future<void> Function() change, String done) async {
    setState(() => _failed = false);
    try {
      await change();
      if (!mounted) return;
      showAppSnackbar(context, message: done, aboveTabBar: true);
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Changing the practice reminder failed: $e');
      if (mounted) {
        setState(() {
          _failed = true;
          _saving = _removing = false;
        });
      }
    }
  }

  void _save() {
    setState(() => _saving = true);
    _run(
      () => ref
          .read(practiceReminderProvider.notifier)
          .set(
            calendarId: _calendar.id,
            hour: _time.hour,
            minute: _time.minute,
          ),
      'Practice time is in your calendar',
    );
  }

  void _turnOff() {
    setState(() => _removing = true);
    _run(
      ref.read(practiceReminderProvider.notifier).turnOff,
      'Practice time removed from your calendar',
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || _removing;
    return _Frame(
      note:
          'Adds a 30 minute "$practiceEventTitle" to your calendar every '
          'day, with an alert when it starts.',
      children: [
        _TimeField(
          time: _time,
          onChanged: busy ? null : (t) => setState(() => _time = t),
        ),
        const SizedBox(height: 16),
        AppSelectField<PhoneCalendar>(
          key: const ValueKey('practice-calendar'),
          label: 'Calendar',
          hint: 'Choose a calendar',
          sheetTitle: 'Calendar',
          value: _calendar,
          options: widget.calendars,
          labelBuilder: (c) => c.label,
          onChanged: busy ? null : (c) => setState(() => _calendar = c),
        ),
        if (_failed) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              "We couldn't change your calendar. Please try again.",
              style: AppTypography.typeCaption.copyWith(color: AppColors.error),
            ),
          ),
        ],
        const SizedBox(height: 20),
        AppButton(
          label: _isOn ? 'Save' : 'Add to calendar',
          isLoading: _saving,
          onPressed: busy ? null : _save,
        ),
        if (_isOn) ...[
          const SizedBox(height: 4),
          AppButton(
            label: 'Turn off',
            variant: AppButtonVariant.tertiary,
            isLoading: _removing,
            onPressed: busy ? null : _turnOff,
          ),
        ],
      ],
    );
  }
}

/// The iOS time wheel, or a field that opens the Android clock.
class _TimeField extends ConsumerWidget {
  final TimeOfDay time;
  final ValueChanged<TimeOfDay>? onChanged;

  const _TimeField({required this.time, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ref.watch(activeColorSchemeProvider);
    if (Theme.of(context).platform == TargetPlatform.iOS) {
      return IgnorePointer(
        ignoring: onChanged == null,
        child: SizedBox(
          height: 180,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: scheme.isDark ? Brightness.dark : Brightness.light,
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: AppTypography.typeBody.copyWith(
                  fontSize: 21,
                  color: scheme.textPrimary,
                ),
              ),
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.time,
              use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
              initialDateTime: DateTime(2000, 1, 1, time.hour, time.minute),
              onDateTimeChanged: (d) =>
                  onChanged?.call(TimeOfDay.fromDateTime(d)),
            ),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      label: 'Time, ${time.format(context)}',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('practice-time'),
        borderRadius: BorderRadius.circular(16),
        onTap: onChanged == null
            ? null
            : () async {
                final picked = await showTimePicker(
                  context: context,
                  initialTime: time,
                );
                if (picked != null) onChanged!(picked);
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            time.format(context),
            textAlign: TextAlign.center,
            style: AppTypography.typeDisplay.copyWith(color: scheme.primary),
          ),
        ),
      ),
    );
  }
}
