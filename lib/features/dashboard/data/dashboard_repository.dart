import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/supabase_service.dart';
import '../../activities/data/activity_repository.dart';

/// One focus area on the dashboard, with its level from the latest check-in.
class DashboardFocus {
  final String domainCode;
  final int rank;

  /// Emerging, Building or Consistent; null if the check-in has no result.
  final String? displayLevel;

  const DashboardFocus({
    required this.domainCode,
    required this.rank,
    this.displayLevel,
  });

  factory DashboardFocus.fromJson(Map<String, dynamic> j) => DashboardFocus(
    domainCode: j['domain_code'] as String,
    rank: (j['rank'] as num).toInt(),
    displayLevel: j['display_level'] as String?,
  );
}

/// One of the day's picks. Slot 1 is Today's pick.
class DashboardActivity {
  final String recommendationId;
  final String activityId;
  final String activityKey;
  final String title;
  final String domainCode;
  final String reasonCode;
  final int slot;
  final int durationMinutes;
  final String difficulty;
  final bool done;

  const DashboardActivity({
    required this.recommendationId,
    required this.activityId,
    required this.activityKey,
    required this.title,
    required this.domainCode,
    required this.reasonCode,
    required this.slot,
    required this.durationMinutes,
    required this.difficulty,
    required this.done,
  });

  bool get isTodaysPick => slot == 1;

  factory DashboardActivity.fromJson(Map<String, dynamic> j) =>
      DashboardActivity(
        recommendationId: j['recommendation_id'] as String,
        activityId: j['activity_id'] as String,
        activityKey: j['activity_key'] as String,
        title: j['title'] as String,
        domainCode: j['domain_code'] as String,
        reasonCode: j['reason_code'] as String,
        slot: (j['slot'] as num).toInt(),
        durationMinutes: (j['duration_minutes'] as num).toInt(),
        difficulty: j['difficulty'] as String,
        done: j['done'] as bool? ?? false,
      );
}

/// A completed activity, for the recent list.
class DashboardCompletion {
  final String sessionId;
  final String activityId;
  final String title;
  final String domainCode;
  final DateTime completedAt;

  const DashboardCompletion({
    required this.sessionId,
    required this.activityId,
    required this.title,
    required this.domainCode,
    required this.completedAt,
  });

  factory DashboardCompletion.fromJson(Map<String, dynamic> j) =>
      DashboardCompletion(
        sessionId: j['session_id'] as String,
        activityId: j['activity_id'] as String,
        title: j['title'] as String,
        domainCode: j['domain_code'] as String,
        completedAt: DateTime.parse(j['completed_at'] as String),
      );
}

/// Everything the home screen shows for one child (FT-040). Lists are
/// empty, never null, when there's nothing yet; no AI fields, so it works
/// whether or not the written summary is available.
class DashboardHome {
  final String childId;
  final String childName;
  final String? childGender;
  final int ageMonths;
  final List<DashboardFocus> focusAreas;
  final DateTime day;

  /// False when the day has no picks yet.
  final bool planned;
  final List<DashboardActivity> today;
  final int doneToday;

  /// Finished on [day] but not one of its picks.
  final List<DashboardCompletion> alsoDone;

  /// Monday to Sunday: the day and how many activities were completed.
  final List<(DateTime, int)> week;
  final List<DashboardCompletion> recent;
  final int completedThisWeek;
  final int completedTotal;

  const DashboardHome({
    required this.childId,
    required this.childName,
    required this.childGender,
    required this.ageMonths,
    required this.focusAreas,
    required this.day,
    required this.planned,
    required this.today,
    required this.doneToday,
    this.alsoDone = const [],
    required this.week,
    required this.recent,
    required this.completedThisWeek,
    required this.completedTotal,
  });

  DashboardActivity? get todaysPick =>
      today.where((a) => a.isTodaysPick).firstOrNull;

  factory DashboardHome.fromJson(Map<String, dynamic> j) {
    final child = Map<String, dynamic>.from(j['child'] as Map);
    final today = Map<String, dynamic>.from(j['today'] as Map);
    final stats = Map<String, dynamic>.from(j['stats'] as Map);
    List<Map<String, dynamic>> list(Object? v) => [
      for (final e in (v as List? ?? const []))
        Map<String, dynamic>.from(e as Map),
    ];
    return DashboardHome(
      childId: child['id'] as String,
      childName: child['name'] as String,
      childGender: child['gender'] as String?,
      ageMonths: (child['age_months'] as num).toInt(),
      focusAreas: [
        for (final f in list(j['focus_areas'])) DashboardFocus.fromJson(f),
      ],
      day: DateTime.parse(today['date'] as String),
      planned: today['planned'] as bool? ?? false,
      today: [
        for (final a in list(today['activities']))
          DashboardActivity.fromJson(a),
      ]..sort((a, b) => a.slot.compareTo(b.slot)),
      doneToday: (today['done'] as num?)?.toInt() ?? 0,
      alsoDone: [
        for (final r in list(today['also_done']))
          DashboardCompletion.fromJson(r),
      ],
      week: [
        for (final w in list(j['week']))
          (
            DateTime.parse(w['date'] as String),
            (w['completed'] as num).toInt(),
          ),
      ],
      recent: [
        for (final r in list(j['recent'])) DashboardCompletion.fromJson(r),
      ],
      completedThisWeek: (stats['completed_this_week'] as num?)?.toInt() ?? 0,
      completedTotal: (stats['completed_total'] as num?)?.toInt() ?? 0,
    );
  }
}

abstract class DashboardRepository {
  /// The dashboard for [childId] on [day] (today by default), in the
  /// parent's local days.
  Future<DashboardHome> home(String childId, {DateTime? day});
}

class SupabaseDashboardRepository implements DashboardRepository {
  const SupabaseDashboardRepository();

  @override
  Future<DashboardHome> home(String childId, {DateTime? day}) async {
    final d = day ?? DateTime.now();
    final row = await SupabaseService.client.rpc(
      'dashboard_home',
      params: {
        'p_child_id': childId,
        'p_for_date': _date(d),
        'p_utc_offset_minutes': d.timeZoneOffset.inMinutes,
      },
    );
    return DashboardHome.fromJson(Map<String, dynamic>.from(row as Map));
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (_) => const SupabaseDashboardRepository(),
);

/// Today's dashboard for a child. If the day has no picks yet and the three
/// focus areas are set, makes today's plan first (FT-036), then reads again,
/// so the first open of the day isn't empty.
final dashboardHomeProvider = FutureProvider.autoDispose
    .family<DashboardHome, String>((ref, childId) async {
      final repo = ref.watch(dashboardRepositoryProvider);
      final home = await repo.home(childId);
      if (home.planned || home.focusAreas.length != 3) return home;
      await ref.read(activityRepositoryProvider).todaysPlan(childId);
      return repo.home(childId);
    });

/// A past day, opened from the week strip (FT-060). Only reads: a day that
/// had no plan stays that way.
final dashboardDayProvider = FutureProvider.autoDispose
    .family<DashboardHome, ({String childId, DateTime day})>(
      (ref, key) => ref
          .watch(dashboardRepositoryProvider)
          // Noon, so the offset is that day's even when the clocks change.
          .home(
            key.childId,
            day: DateTime(key.day.year, key.day.month, key.day.day, 12),
          ),
    );
