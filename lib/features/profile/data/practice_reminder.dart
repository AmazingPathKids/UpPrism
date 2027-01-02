import 'dart:convert';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../auth/presentation/providers/auth_provider.dart';

/// The daily practice slot in the parent's own calendar (SCRUM-128). The
/// calendar on the phone is the only place it lives: nothing is sent to our
/// server, and the event never names the child.
const practiceEventTitle = 'UpPrism: Practice Time';
const practiceSlot = Duration(minutes: 30);

@immutable
class PracticeReminder {
  final String eventId;
  final String calendarId;
  final int hour;
  final int minute;

  const PracticeReminder({
    required this.eventId,
    required this.calendarId,
    required this.hour,
    required this.minute,
  });

  factory PracticeReminder.fromJson(Map<String, dynamic> json) =>
      PracticeReminder(
        eventId: json['event_id'] as String,
        calendarId: json['calendar_id'] as String,
        hour: json['hour'] as int,
        minute: json['minute'] as int,
      );

  Map<String, dynamic> toJson() => {
    'event_id': eventId,
    'calendar_id': calendarId,
    'hour': hour,
    'minute': minute,
  };
}

/// A calendar on the phone that events can be added to.
@immutable
class PhoneCalendar {
  final String id;
  final String name;

  /// The account it belongs to, such as iCloud or a Google address.
  final String? account;
  final bool isPrimary;

  const PhoneCalendar({
    required this.id,
    required this.name,
    this.account,
    this.isPrimary = false,
  });

  String get label => account == null || account!.isEmpty || account == name
      ? name
      : '$name ($account)';
}

/// The phone's calendars, behind a seam for tests.
abstract class CalendarGateway {
  /// Never asks.
  Future<bool> hasAccess();

  /// Asks the first time; after a no, only Settings can change it.
  Future<bool> requestAccess();
  Future<void> openSettings();
  Future<List<PhoneCalendar>> writableCalendars();
  Future<String> createDaily({
    required String calendarId,
    required DateTime start,
  });

  /// [saved] as it is in the calendar now, or null if it's gone.
  Future<PracticeReminder?> find(PracticeReminder saved);
  Future<void> delete(String eventId);
}

class DeviceCalendarGateway implements CalendarGateway {
  const DeviceCalendarGateway();

  DeviceCalendar get _plugin => DeviceCalendar.instance;

  @override
  Future<bool> hasAccess() async =>
      await _plugin.hasPermissions() == CalendarPermissionStatus.granted;

  @override
  Future<bool> requestAccess() async =>
      await _plugin.requestPermissions() == CalendarPermissionStatus.granted;

  @override
  Future<void> openSettings() => _plugin.openAppSettings();

  @override
  Future<List<PhoneCalendar>> writableCalendars() async => [
    for (final c in await _plugin.listCalendars())
      if (!c.readOnly && !c.hidden)
        PhoneCalendar(
          id: c.id,
          name: c.name,
          account: c.accountName,
          isPrimary: c.isPrimary,
        ),
  ];

  @override
  Future<String> createDaily({
    required String calendarId,
    required DateTime start,
  }) => _plugin.createEvent(
    calendarId: calendarId,
    title: practiceEventTitle,
    startDate: start,
    endDate: start.add(practiceSlot),
    recurrenceRule: DailyRecurrence(),
    reminders: const [Duration.zero],
  );

  @override
  Future<PracticeReminder?> find(PracticeReminder saved) async {
    var event = await _plugin.getEvent(saved.eventId);
    if (event == null) {
      // The id can change when an account syncs. Only the same slot in the
      // same calendar counts: a shared one may hold someone else's.
      final now = DateTime.now();
      final soon = await _plugin.listEvents(
        now,
        now.add(const Duration(days: 2)),
        calendarIds: [saved.calendarId],
      );
      event = soon.where((e) {
        final start = e.startDate.toLocal();
        return e.isRecurring &&
            e.title == practiceEventTitle &&
            start.hour == saved.hour &&
            start.minute == saved.minute;
      }).firstOrNull;
    }
    if (event == null) return null;
    final start = event.startDate.toLocal();
    return PracticeReminder(
      eventId: event.eventId,
      calendarId: event.calendarId,
      hour: start.hour,
      minute: start.minute,
    );
  }

  @override
  Future<void> delete(String eventId) async {
    try {
      await _plugin.deleteRecurring(eventId, EventSpan.allEvents);
    } on DeviceCalendarException catch (e) {
      if (e.errorCode != DeviceCalendarError.notFound) rethrow;
    }
  }
}

final calendarGatewayProvider = Provider<CalendarGateway>(
  (ref) => const DeviceCalendarGateway(),
);

/// The next time the clock shows [hour]:[minute], today or tomorrow.
DateTime nextPracticeStart(DateTime now, int hour, int minute) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  return today.isAfter(now)
      ? today
      : DateTime(now.year, now.month, now.day + 1, hour, minute);
}

/// Whose reminder it is.
final practiceOwnerProvider = Provider<String?>(
  (ref) => ref.watch(authProvider.select((s) => s.user?.id)),
);

/// The reminder set on this phone by the signed-in parent, or null when off.
final practiceReminderProvider =
    AsyncNotifierProvider<PracticeReminderNotifier, PracticeReminder?>(
      PracticeReminderNotifier.new,
    );

class PracticeReminderNotifier extends AsyncNotifier<PracticeReminder?> {
  late String _key;

  CalendarGateway get _calendar => ref.read(calendarGatewayProvider);

  @override
  Future<PracticeReminder?> build() async {
    // Per parent: another account on this phone starts from Off.
    final userId = ref.watch(practiceOwnerProvider);
    _key = 'practice_reminder_$userId';
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    final PracticeReminder saved;
    try {
      saved = PracticeReminder.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
    try {
      // Without access there's no way to check, so show what was set.
      if (!await _calendar.hasAccess()) return saved;
      // Moved or deleted in the calendar app.
      final current = await _calendar.find(saved);
      await _store(current);
      return current;
    } catch (e) {
      debugPrint('Checking the practice reminder failed: $e');
      return saved;
    }
  }

  /// Adds the daily slot, replacing the one already there. The old one goes
  /// only after the new one is in; if it can't be removed the new one is
  /// taken back, so there are never two.
  Future<void> set({
    required String calendarId,
    required int hour,
    required int minute,
  }) async {
    final saved = state.valueOrNull;
    final old = saved == null ? null : await _calendar.find(saved);
    final eventId = await _calendar.createDaily(
      calendarId: calendarId,
      start: nextPracticeStart(DateTime.now(), hour, minute),
    );
    if (old != null) {
      try {
        await _calendar.delete(old.eventId);
      } catch (_) {
        await _calendar.delete(eventId);
        rethrow;
      }
    }
    final next = PracticeReminder(
      eventId: eventId,
      calendarId: calendarId,
      hour: hour,
      minute: minute,
    );
    await _store(next);
    state = AsyncData(next);
  }

  Future<void> turnOff() async {
    final saved = state.valueOrNull;
    final current = saved == null ? null : await _calendar.find(saved);
    if (current != null) await _calendar.delete(current.eventId);
    await _store(null);
    state = const AsyncData(null);
  }

  Future<void> _store(PracticeReminder? reminder) async {
    final prefs = await SharedPreferences.getInstance();
    if (reminder == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, jsonEncode(reminder.toJson()));
    }
  }
}
