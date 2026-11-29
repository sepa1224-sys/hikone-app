import 'package:latlong2/latlong.dart';

/// イベント（events テーブル）
class HikoneEvent {
  const HikoneEvent({
    required this.id,
    required this.title,
    required this.category,
    required this.startsOn,
    this.endsOn,
    this.summary,
    this.timeText,
    this.venueName,
    this.address,
    this.position,
    this.isFree,
    this.priceText,
    this.sourceName,
    this.sourceUrl,
    this.cancelled = false,
  });

  factory HikoneEvent.fromMap(Map<String, dynamic> m) {
    final lat = m['latitude'] as num?;
    final lng = m['longitude'] as num?;
    return HikoneEvent(
      id: m['id'] as String,
      title: m['title'] as String,
      category: (m['category'] as String?) ?? 'その他',
      startsOn: DateTime.parse(m['starts_on'] as String),
      endsOn: m['ends_on'] == null ? null : DateTime.parse(m['ends_on'] as String),
      summary: m['summary'] as String?,
      timeText: m['time_text'] as String?,
      venueName: m['venue_name'] as String?,
      address: m['address'] as String?,
      position: lat == null || lng == null
          ? null
          : LatLng(lat.toDouble(), lng.toDouble()),
      isFree: m['is_free'] as bool?,
      priceText: m['price_text'] as String?,
      sourceName: m['source_name'] as String?,
      sourceUrl: m['source_url'] as String?,
      cancelled: m['status'] == 'cancelled',
    );
  }

  final String id;
  final String title;
  final String category;
  final DateTime startsOn;
  final DateTime? endsOn;
  final String? summary;
  final String? timeText;
  final String? venueName;
  final String? address;
  final LatLng? position;
  final bool? isFree;
  final String? priceText;
  final String? sourceName;
  final String? sourceUrl;
  final bool cancelled;

  DateTime get lastDay => endsOn ?? startsOn;

  /// その日に開催しているか（日付単位）
  bool isOnDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return !d.isBefore(startsOn) && !d.isAfter(lastDay);
  }

  /// 期間をまたぐ展示など（2日以上）
  bool get isMultiDay => endsOn != null && endsOn != startsOn;
}

/// 日本時間の今日（端末のタイムゾーンに関係なく）
DateTime todayInJapan() {
  final jst = DateTime.now().toUtc().add(const Duration(hours: 9));
  return DateTime(jst.year, jst.month, jst.day);
}

const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

String formatMonthDay(DateTime d) => '${d.month}/${d.day}（${_weekdays[d.weekday - 1]}）';

/// 「12/12（土）」「12/10（木）〜2/8（月）」
String formatEventDates(HikoneEvent e) {
  if (!e.isMultiDay) return formatMonthDay(e.startsOn);
  return '${formatMonthDay(e.startsOn)}〜${formatMonthDay(e.lastDay)}';
}
