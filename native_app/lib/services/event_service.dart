import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/event.dart';

/// イベントの取得
class EventService {
  final _client = Supabase.instance.client;

  /// 今日以降に開催中・開催予定のイベント（開始日順）
  Future<List<HikoneEvent>> fetchUpcoming() async {
    final today = todayInJapan().toIso8601String().substring(0, 10);
    final rows = await _client
        .from('events')
        .select()
        .eq('status', 'published')
        .or('ends_on.gte.$today,and(ends_on.is.null,starts_on.gte.$today)')
        .order('starts_on', ascending: true)
        .limit(200);
    return rows.map(HikoneEvent.fromMap).toList();
  }
}
