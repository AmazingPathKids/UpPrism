import 'package:upprism/features/profile/data/practice_reminder.dart';

/// A phone with two calendars.
class FakeCalendarGateway implements CalendarGateway {
  final events = <String, PracticeReminder>{};
  bool allowed = true;
  bool createFails = false;
  bool deleteFails = false;
  int asked = 0;
  int settingsOpened = 0;
  int _next = 0;

  @override
  Future<bool> hasAccess() async => allowed;

  @override
  Future<bool> requestAccess() async {
    asked++;
    return allowed;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<List<PhoneCalendar>> writableCalendars() async => const [
    PhoneCalendar(id: 'work', name: 'Work', account: 'Google'),
    PhoneCalendar(
      id: 'family',
      name: 'Family',
      account: 'iCloud',
      isPrimary: true,
    ),
  ];

  @override
  Future<String> createDaily({
    required String calendarId,
    required DateTime start,
  }) async {
    if (createFails) throw Exception('calendar');
    final id = 'event-${_next++}';
    events[id] = PracticeReminder(
      eventId: id,
      calendarId: calendarId,
      hour: start.hour,
      minute: start.minute,
    );
    return id;
  }

  @override
  Future<PracticeReminder?> find(PracticeReminder saved) async =>
      events[saved.eventId];

  @override
  Future<void> delete(String eventId) async {
    if (deleteFails) {
      deleteFails = false;
      throw Exception('calendar');
    }
    events.remove(eventId);
  }
}
