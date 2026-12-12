import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/supabase_service.dart';

/// One finished activity in the child's history (FT-049). Engagement only:
/// it says what was done, never that the child got better at something.
class HistoryEntry {
  final String sessionId;
  final String activityId;
  final String title;
  final String domainCode;
  final DateTime completedAt;

  /// Time spent on the steps (FT-045).
  final Duration duration;

  /// too_easy, just_right or too_difficult; null when not answered.
  final String? difficulty;

  /// low, moderate or high; null when not answered.
  final String? engagement;

  const HistoryEntry({
    required this.sessionId,
    required this.activityId,
    required this.title,
    required this.domainCode,
    required this.completedAt,
    required this.duration,
    this.difficulty,
    this.engagement,
  });

  factory HistoryEntry.fromRow(Map<String, dynamic> row) => HistoryEntry(
    sessionId: row['session_id'] as String,
    activityId: row['activity_id'] as String,
    title: row['title'] as String,
    domainCode: row['domain_code'] as String,
    completedAt: DateTime.parse(row['completed_at'] as String),
    duration: Duration(seconds: (row['duration_seconds'] as num).toInt()),
    difficulty: row['difficulty'] as String?,
    engagement: row['engagement'] as String?,
  );
}

abstract class ActivityHistoryRepository {
  /// Up to [limit] finished activities for [childId], newest first. Pass the
  /// last entry already shown as [after] for the next page.
  Future<List<HistoryEntry>> page(
    String childId, {
    HistoryEntry? after,
    int limit = 20,
  });
}

class SupabaseActivityHistoryRepository implements ActivityHistoryRepository {
  const SupabaseActivityHistoryRepository();

  @override
  Future<List<HistoryEntry>> page(
    String childId, {
    HistoryEntry? after,
    int limit = 20,
  }) async {
    final rows = await SupabaseService.client.rpc(
      'activity_history',
      params: {
        'p_child_id': childId,
        'p_before_completed_at': after?.completedAt.toUtc().toIso8601String(),
        'p_before_session_id': after?.sessionId,
        'p_limit': limit,
      },
    );
    return [
      for (final r in rows as List)
        HistoryEntry.fromRow(Map<String, dynamic>.from(r as Map)),
    ];
  }
}

final activityHistoryRepositoryProvider = Provider<ActivityHistoryRepository>(
  (_) => const SupabaseActivityHistoryRepository(),
);
