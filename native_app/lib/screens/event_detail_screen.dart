import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/event.dart';
import '../services/quest_service.dart';
import '../theme/app_colors.dart';
import '../widgets/coin_toast.dart';
import 'login_screen.dart';

/// イベントの詳細。経路・元ページ・会場チェックイン（コイン）
class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({super.key, required this.event});

  final HikoneEvent event;

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  final _quests = QuestService.instance;
  bool _checkingIn = false;

  @override
  void initState() {
    super.initState();
    // 「今日のイベントをチェック」クエスト
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final r = await _quests.claimQuietly('daily_event');
      if (r != null && mounted) showCoinToast(context, r.reward, label: 'イベントをチェック');
    });
  }

  Future<void> _open(Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) showInfoToast(context, '開けませんでした');
  }

  Future<void> _checkIn() async {
    if (!_quests.isLoggedIn) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }
    setState(() => _checkingIn = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) showInfoToast(context, 'チェックインには位置情報の許可が必要です');
        return;
      }
      final pos = await Geolocator.getCurrentPosition()
          .timeout(const Duration(seconds: 15));
      final r = await _quests.claim(
        'event_checkin',
        eventId: widget.event.id,
        lat: pos.latitude,
        lng: pos.longitude,
      );
      if (!mounted) return;
      if (r.ok) {
        showCoinToast(context, r.reward, label: 'チェックイン完了');
      } else {
        showInfoToast(context, r.message);
      }
    } on TimeoutException {
      if (mounted) showInfoToast(context, '現在地を取得できませんでした。もう一度お試しください');
    } catch (e) {
      debugPrint('チェックインに失敗: $e');
      if (mounted) showInfoToast(context, '現在地を取得できませんでした');
    } finally {
      if (mounted) setState(() => _checkingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final today = todayInJapan();
    final isToday = e.isOnDay(today);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        title: const Text('イベント', style: TextStyle(fontSize: 16)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Tag(text: e.category),
              if (isToday) const _Tag(text: '今日開催', strong: true),
              if (e.isFree == true) const _Tag(text: '無料'),
              if (e.cancelled) const _Tag(text: '中止', strong: true),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            e.title,
            style: const TextStyle(
              fontSize: 22,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          if (e.summary != null) ...[
            const SizedBox(height: 10),
            Text(
              e.summary!,
              style: const TextStyle(fontSize: 15, height: 1.7, color: AppColors.ink),
            ),
          ],
          const SizedBox(height: 20),
          _InfoRow(icon: Icons.event, text: formatEventDates(e)),
          if (e.timeText != null) _InfoRow(icon: Icons.schedule, text: e.timeText!),
          _InfoRow(
            icon: Icons.place_outlined,
            text: [e.venueName ?? '会場は元のページで確認してください', if (e.address != null) e.address!]
                .join('\n'),
          ),
          if (e.priceText != null || e.isFree != null)
            _InfoRow(
              icon: Icons.payments_outlined,
              text: e.priceText ?? (e.isFree == true ? '無料' : '有料'),
            ),
          const SizedBox(height: 20),
          if (e.position != null && isToday) ...[
            _CheckInCard(
              eventId: e.id,
              busy: _checkingIn,
              onPressed: _checkIn,
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              if (e.position != null)
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () => _open(Uri.parse(
                      'https://www.google.com/maps/dir/?api=1&destination=${e.position!.latitude},${e.position!.longitude}',
                    )),
                    icon: const Icon(Icons.directions),
                    label: const Text('会場への経路'),
                  ),
                ),
              if (e.position != null && e.sourceUrl != null) const SizedBox(width: 10),
              if (e.sourceUrl != null)
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.accent,
                      side: const BorderSide(color: AppColors.accent),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () => _open(Uri.parse(e.sourceUrl!)),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('元のページ'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            '情報の出典：${e.sourceName ?? '主催者'}。日時や内容は変わることがあるため、お出かけ前に元のページで確認してください。',
            style: const TextStyle(fontSize: 12, height: 1.6, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _CheckInCard extends StatelessWidget {
  const _CheckInCard({required this.eventId, required this.busy, required this.onPressed});

  final String eventId;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: QuestService.instance.checkedInEvents,
      builder: (context, done, _) {
        final checkedIn = done.contains(eventId);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.coinSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Icon(Icons.monetization_on, color: AppColors.coin, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  checkedIn
                      ? 'チェックイン済みです。楽しんでください！'
                      : '会場に着いたらチェックインで +50 コイン',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6B4A0E),
                  ),
                ),
              ),
              if (!checkedIn)
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.coin),
                  onPressed: busy ? null : onPressed,
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('チェックイン'),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 15, height: 1.5, color: AppColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: strong ? AppColors.accent : AppColors.accentSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: strong ? Colors.white : AppColors.accent,
        ),
      ),
    );
  }
}
