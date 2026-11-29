import 'package:flutter/material.dart';

import '../models/event.dart';
import '../services/event_service.dart';
import '../services/quest_service.dart';
import '../theme/app_colors.dart';
import '../widgets/coin_toast.dart';
import 'event_detail_screen.dart';
import 'login_screen.dart';

/// ホーム：今日のクエストと、今日・これからのイベント
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _Range { today, week, all }

class _HomeScreenState extends State<HomeScreen> {
  final _events = EventService();
  final _quests = QuestService.instance;

  List<HikoneEvent> _eventList = [];
  List<Quest> _questList = [];
  bool _loading = true;
  String? _error;
  _Range _range = _Range.today;
  bool _claiming = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _events.fetchUpcoming(),
        _quests.fetchQuests(),
        _quests.refresh(),
      ]);
      if (!mounted) return;
      setState(() {
        _eventList = results[0] as List<HikoneEvent>;
        _questList = results[1] as List<Quest>;
        _loading = false;
        // 今日のイベントがなければ「今週」を最初に見せる
        if (!_eventList.any((e) => e.isOnDay(todayInJapan()))) _range = _Range.week;
      });
    } catch (e) {
      debugPrint('ホームの読み込みに失敗: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '情報を読み込めませんでした。下に引っぱって再読み込みしてください。';
      });
    }
  }

  List<HikoneEvent> get _filtered {
    final today = todayInJapan();
    return switch (_range) {
      _Range.today => _eventList.where((e) => e.isOnDay(today)).toList(),
      _Range.week => _eventList
          .where((e) => List.generate(7, (i) => today.add(Duration(days: i))).any(e.isOnDay))
          .toList(),
      _Range.all => _eventList,
    };
  }

  Future<void> _openLogin() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const LoginScreen()))
      .then((_) => _quests.refresh());

  Future<void> _claimHello() async {
    setState(() => _claiming = true);
    final r = await _quests.claim('daily_hello');
    if (!mounted) return;
    setState(() => _claiming = false);
    if (r.ok) {
      showCoinToast(context, r.reward, label: '今日のあいさつ');
    } else {
      showInfoToast(context, r.message);
    }
  }

  void _openEvent(HikoneEvent e) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EventDetailScreen(event: e)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      body: RefreshIndicator(
        color: AppColors.accent,
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header()),
            SliverToBoxAdapter(child: _questSection()),
            SliverToBoxAdapter(child: _eventHeader()),
            ..._eventBody(),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final today = todayInJapan();
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatMonthDay(today)} の彦根',
                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    '今日はどこへ行く？',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<int?>(
              valueListenable: _quests.coins,
              builder: (context, coins, _) {
                if (coins == null) {
                  return TextButton(
                    onPressed: _openLogin,
                    style: TextButton.styleFrom(foregroundColor: AppColors.accent),
                    child: const Text('ログイン'),
                  );
                }
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.coinSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.monetization_on, color: AppColors.coin, size: 20),
                      const SizedBox(width: 6),
                      Text(
                        '$coins',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF6B4A0E),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _questSection() {
    final daily = _questList.where((q) => q.kind == 'daily').toList();
    final checkin = _questList.where((q) => q.kind == 'per_event').firstOrNull;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 3)),
          ],
        ),
        child: ValueListenableBuilder<Set<String>>(
          valueListenable: _quests.claimedToday,
          builder: (context, claimed, _) {
            final doneCount = daily.where((q) => claimed.contains(q.code)).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '今日のクエスト',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const Spacer(),
                    if (_quests.isLoggedIn && daily.isNotEmpty)
                      Text(
                        '$doneCount / ${daily.length} 達成',
                        style: const TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_loading && _questList.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
                  ),
                for (final q in daily)
                  _QuestRow(
                    quest: q,
                    done: claimed.contains(q.code),
                    trailing: q.code == 'daily_hello' &&
                            _quests.isLoggedIn &&
                            !claimed.contains(q.code)
                        ? FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.coin,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _claiming ? null : _claimHello,
                            child: const Text('受け取る'),
                          )
                        : null,
                  ),
                if (checkin != null)
                  _QuestRow(quest: checkin, done: false, note: 'イベントごと'),
                if (!_quests.isLoggedIn) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: _openLogin,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accent,
                        side: const BorderSide(color: AppColors.accent),
                      ),
                      child: const Text('ログインしてコインを貯める'),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _eventHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'イベント',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_Range>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: AppColors.accent,
              selectedForegroundColor: Colors.white,
              foregroundColor: AppColors.ink,
              backgroundColor: Colors.white,
            ),
            segments: const [
              ButtonSegment(value: _Range.today, label: Text('今日')),
              ButtonSegment(value: _Range.week, label: Text('7日以内')),
              ButtonSegment(value: _Range.all, label: Text('これから')),
            ],
            selected: {_range},
            onSelectionChanged: (s) => setState(() => _range = s.first),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _eventBody() {
    if (_loading && _eventList.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
          ),
        ),
      ];
    }
    if (_error != null) {
      return [SliverToBoxAdapter(child: _Message(text: _error!))];
    }
    final list = _filtered;
    if (list.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _Message(
            text: _range == _Range.today
                ? '今日のイベント情報はまだありません。「7日以内」も見てみてください。'
                : 'この期間のイベント情報はまだありません。',
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) => _EventCard(
            event: list[i],
            onTap: () => _openEvent(list[i]),
          ),
        ),
      ),
    ];
  }
}

class _QuestRow extends StatelessWidget {
  const _QuestRow({required this.quest, required this.done, this.trailing, this.note});

  final Quest quest;
  final bool done;
  final Widget? trailing;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            color: done ? AppColors.openGreen : AppColors.line,
            size: 24,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  quest.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: done ? AppColors.muted : AppColors.ink,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  quest.description,
                  style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing ??
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '+${quest.reward}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.coin,
                    ),
                  ),
                  if (note != null)
                    Text(note!, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                ],
              ),
        ],
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, required this.onTap});

  final HikoneEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final today = todayInJapan();
    final onToday = e.isOnDay(today);
    final showDay = onToday ? today : e.startsOn;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: onToday ? AppColors.accent : AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      onToday ? '今日' : '${showDay.month}月',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: onToday ? Colors.white : AppColors.accent,
                      ),
                    ),
                    Text(
                      '${showDay.day}',
                      style: TextStyle(
                        fontSize: 22,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: onToday ? Colors.white : AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (e.isMultiDay) formatEventDates(e),
                        if (e.timeText != null && !e.isMultiDay) e.timeText!,
                        if (e.venueName != null) e.venueName!,
                      ].join('　'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.muted),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _SmallTag(text: e.category),
                        if (e.isFree == true) ...[
                          const SizedBox(width: 6),
                          const _SmallTag(text: '無料', green: true),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallTag extends StatelessWidget {
  const _SmallTag({required this.text, this.green = false});

  final String text;
  final bool green;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: green ? const Color(0xFFE7F6EC) : const Color(0xFFF1F2F4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: green ? AppColors.openGreen : AppColors.muted,
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, height: 1.6, color: AppColors.muted),
      ),
    );
  }
}
