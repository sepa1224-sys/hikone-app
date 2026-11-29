import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/event.dart';

class Quest {
  const Quest({
    required this.code,
    required this.title,
    required this.description,
    required this.reward,
    required this.kind,
  });

  factory Quest.fromMap(Map<String, dynamic> m) => Quest(
        code: m['code'] as String,
        title: m['title'] as String,
        description: m['description'] as String,
        reward: m['reward'] as int,
        kind: m['kind'] as String,
      );

  final String code;
  final String title;
  final String description;
  final int reward;

  /// daily（1日1回）/ per_event（イベントごとに1回）
  final String kind;
}

/// クエスト達成の結果
class ClaimResult {
  const ClaimResult({required this.ok, this.reward = 0, this.error, this.distance});

  final bool ok;
  final int reward;
  final String? error;
  final int? distance;

  /// 画面に出す説明（失敗時）
  String get message => switch (error) {
        'already_claimed' => 'このクエストはもう達成済みです',
        'not_logged_in' => 'コインを受け取るにはログインが必要です',
        'location_required' => '現在地が分からないため、チェックインできませんでした',
        'too_far' => '会場から離れています（あと約${(distance ?? 0) - 300}m近づいてください）',
        'not_event_day' => 'チェックインできるのは開催日だけです',
        _ => 'うまく受け取れませんでした。少し時間をおいてお試しください',
      };
}

/// クエストとコイン。コイン残高はアプリ全体で共有する。
class QuestService {
  QuestService._();
  static final instance = QuestService._();

  final _client = Supabase.instance.client;

  /// コイン残高（未ログインは null）
  final coins = ValueNotifier<int?>(null);

  /// 今日達成済みの日替わりクエスト
  final claimedToday = ValueNotifier<Set<String>>({});

  /// チェックイン済みのイベント
  final checkedInEvents = ValueNotifier<Set<String>>({});

  List<Quest>? _quests;

  bool get isLoggedIn => _client.auth.currentUser != null;

  Future<List<Quest>> fetchQuests() async {
    if (_quests != null) return _quests!;
    final rows = await _client.from('quests').select().order('sort_order', ascending: true);
    return _quests = rows.map(Quest.fromMap).toList();
  }

  /// コイン残高と達成状況を読み直す
  Future<void> refresh() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      coins.value = null;
      claimedToday.value = {};
      checkedInEvents.value = {};
      return;
    }
    try {
      final today = todayInJapan().toIso8601String().substring(0, 10);
      final profileFuture =
          _client.from('profiles').select('points').eq('id', user.id).maybeSingle();
      final claimsFuture =
          _client.from('quest_claims').select('quest_code, claimed_on, event_id');
      final profile = await profileFuture;
      final claims = await claimsFuture;
      coins.value = (profile?['points'] as int?) ?? 0;
      claimedToday.value = {
        for (final c in claims)
          if (c['event_id'] == null && c['claimed_on'] == today) c['quest_code'] as String,
      };
      checkedInEvents.value = {
        for (final c in claims)
          if (c['event_id'] != null) c['event_id'] as String,
      };
    } catch (e) {
      debugPrint('コイン情報の読み込みに失敗: $e');
    }
  }

  /// クエストを達成してコインを受け取る（サーバー側で回数・場所を確認）
  Future<ClaimResult> claim(
    String code, {
    String? eventId,
    double? lat,
    double? lng,
  }) async {
    if (!isLoggedIn) return const ClaimResult(ok: false, error: 'not_logged_in');
    try {
      final res = await _client.rpc('claim_quest', params: {
        'p_code': code,
        'p_event_id': eventId,
        'p_lat': lat,
        'p_lng': lng,
      }) as Map<String, dynamic>;
      final ok = res['ok'] == true;
      if (ok) {
        coins.value = res['points'] as int?;
        if (eventId != null) {
          checkedInEvents.value = {...checkedInEvents.value, eventId};
        } else {
          claimedToday.value = {...claimedToday.value, code};
        }
      } else if (res['error'] == 'already_claimed' && eventId == null) {
        claimedToday.value = {...claimedToday.value, code};
      }
      return ClaimResult(
        ok: ok,
        reward: (res['reward'] as int?) ?? 0,
        error: res['error'] as String?,
        distance: (res['distance'] as num?)?.toInt(),
      );
    } catch (e) {
      debugPrint('クエスト達成に失敗: $e');
      return const ClaimResult(ok: false, error: 'network');
    }
  }

  /// 見るだけで達成になるクエスト（未ログイン・達成済みなら何もしない）
  Future<ClaimResult?> claimQuietly(String code) async {
    if (!isLoggedIn || claimedToday.value.contains(code)) return null;
    final r = await claim(code);
    return r.ok ? r : null;
  }
}
