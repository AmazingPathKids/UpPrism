import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:upprism/features/profile/data/practice_reminder.dart';

import 'fake_calendar_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeCalendarGateway calendar;

  ProviderContainer open({String parent = 'user-1'}) {
    final c = ProviderContainer(
      overrides: [
        practiceOwnerProvider.overrideWithValue(parent),
        calendarGatewayProvider.overrideWithValue(calendar),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<PracticeReminderNotifier> start(ProviderContainer c) async {
    await c.read(practiceReminderProvider.future);
    return c.read(practiceReminderProvider.notifier);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calendar = FakeCalendarGateway();
  });

  test('starts today if the time is still ahead, otherwise tomorrow', () {
    final now = DateTime(2026, 12, 31, 16, 30);
    expect(nextPracticeStart(now, 17, 0), DateTime(2026, 12, 31, 17));
    expect(nextPracticeStart(now, 16, 30), DateTime(2027, 1, 1, 16, 30));
  });

  test('is kept for the next launch', () async {
    final n = await start(open());
    await n.set(calendarId: 'work', hour: 18, minute: 15);
    final again = await open().read(practiceReminderProvider.future);
    expect((again!.hour, again.minute, again.calendarId), (18, 15, 'work'));
  });

  test('follows a move in the calendar app, and Off when deleted', () async {
    final n = await start(open());
    await n.set(calendarId: 'work', hour: 18, minute: 15);
    final id = calendar.events.keys.single;
    calendar.events[id] = PracticeReminder(
      eventId: id,
      calendarId: 'work',
      hour: 9,
      minute: 0,
    );
    final moved = await open().read(practiceReminderProvider.future);
    expect(moved!.hour, 9);
    calendar.events.clear();
    expect(await open().read(practiceReminderProvider.future), isNull);
  });

  test('a change that fails keeps the old event, and only that', () async {
    final c = open();
    final n = await start(c);
    await n.set(calendarId: 'work', hour: 18, minute: 0);
    final id = calendar.events.keys.single;

    calendar.createFails = true;
    await expectLater(
      n.set(calendarId: 'work', hour: 7, minute: 0),
      throwsException,
    );
    calendar.createFails = false;
    calendar.deleteFails = true;
    await expectLater(
      n.set(calendarId: 'work', hour: 7, minute: 0),
      throwsException,
    );
    expect(calendar.events.keys, [id]);
    expect(c.read(practiceReminderProvider).value!.hour, 18);
  });

  test('another parent on this phone starts from Off', () async {
    final n = await start(open());
    await n.set(calendarId: 'work', hour: 18, minute: 0);
    final other = open(parent: 'user-2');
    expect(await other.read(practiceReminderProvider.future), isNull);
  });

  test('without access it still shows what was set', () async {
    final n = await start(open());
    await n.set(calendarId: 'work', hour: 18, minute: 0);
    calendar.allowed = false;
    expect(await open().read(practiceReminderProvider.future), isNotNull);
  });
}
