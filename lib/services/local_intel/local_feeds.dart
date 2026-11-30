import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import 'local_place.dart';

/// A value with where it came from and when; cached copies say so.
class Sourced<T> {
  const Sourced(this.value, {required this.source, required this.fetchedAt, this.cached = false});
  final T value;
  final String source;
  final DateTime fetchedAt;
  final bool cached;
}

class Weather {
  const Weather({required this.temperatureC, required this.code, this.humidity, this.windKmh,
      this.maxC, this.minC, this.rainChance});
  final double temperatureC;
  final int code;
  final num? humidity;
  final num? windKmh;
  final num? maxC;
  final num? minC;
  final num? rainChance;

  /// WMO weather interpretation codes (Open-Meteo documentation).
  static String describe(int code, {bool tamil = false}) {
    final (en, ta) = switch (code) {
      0 => ('Clear sky', 'தெளிவான வானம்'),
      1 || 2 => ('Partly cloudy', 'பகுதி மேகமூட்டம்'),
      3 => ('Overcast', 'மேகமூட்டம்'),
      45 || 48 => ('Fog', 'மூடுபனி'),
      51 || 53 || 55 || 56 || 57 => ('Drizzle', 'தூறல்'),
      61 || 63 || 65 || 66 || 67 => ('Rain', 'மழை'),
      71 || 73 || 75 || 77 => ('Snow', 'பனி'),
      80 || 81 || 82 => ('Rain showers', 'மழைச் சாரல்'),
      95 || 96 || 99 => ('Thunderstorm', 'இடியுடன் மழை'),
      _ => ('Unknown conditions', 'நிலை தெரியவில்லை'),
    };
    return tamil ? ta : en;
  }

  Map<String, dynamic> toJson() => {'t': temperatureC, 'c': code, 'h': humidity, 'w': windKmh,
      'max': maxC, 'min': minC, 'rain': rainChance};
  static Weather? fromJson(Object? j) => j is Map && j['t'] is num && j['c'] is num
      ? Weather(temperatureC: (j['t'] as num).toDouble(), code: (j['c'] as num).toInt(),
          humidity: j['h'] as num?, windKmh: j['w'] as num?, maxC: j['max'] as num?,
          minC: j['min'] as num?, rainChance: j['rain'] as num?)
      : null;
}

class NewsItem {
  const NewsItem({required this.title, required this.source, required this.link, this.published});
  final String title;
  final String source;
  final String link;
  final DateTime? published;
  Map<String, dynamic> toJson() => {'title': title, 'source': source, 'link': link,
      'published': published?.toIso8601String()};
  static NewsItem? fromJson(Object? j) => j is Map && j['title'] is String && j['link'] is String
      ? NewsItem(title: j['title'] as String, source: '${j['source'] ?? ''}', link: j['link'] as String,
          published: DateTime.tryParse('${j['published']}'))
      : null;
}

/// Weather (Open-Meteo) and Tamil news (Google News RSS), both free and
/// keyless, with a cache so the last good copy is shown offline and labelled.
class LocalFeeds {
  LocalFeeds({http.Client? client}) : _client = client ?? http.Client();
  static final instance = LocalFeeds();
  final http.Client _client;
  static const weatherTtl = Duration(minutes: 30);
  static const newsTtl = Duration(minutes: 20);

  Future<Sourced<Weather>?> weather(LocalPlace place, {bool force = false}) async {
    const key = 'local_intel_weather_v1';
    final p = await SharedPreferences.getInstance();
    final cached = _cached(p.getString(key));
    final sameSpot = cached != null && cached['lat'] == place.lat && cached['lon'] == place.lon;
    final at = DateTime.tryParse('${cached?['at']}');
    if (!force && sameSpot && at != null && DateTime.now().difference(at) < weatherTtl) {
      final w = Weather.fromJson(cached['w']);
      if (w != null) return Sourced(w, source: 'Open-Meteo', fetchedAt: at, cached: true);
    }
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '${place.lat}', 'longitude': '${place.lon}',
        'current': 'temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m',
        'daily': 'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
        'forecast_days': '1', 'timezone': 'Asia/Kolkata',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw StateError('weather ${res.statusCode}');
      final w = parseWeather(res.body);
      final now = DateTime.now();
      await p.setString(key, jsonEncode({'lat': place.lat, 'lon': place.lon, 'at': now.toIso8601String(), 'w': w.toJson()}));
      return Sourced(w, source: 'Open-Meteo', fetchedAt: now);
    } catch (_) {
      final w = sameSpot ? Weather.fromJson(cached['w']) : null;
      return w == null || at == null ? null : Sourced(w, source: 'Open-Meteo', fetchedAt: at, cached: true);
    }
  }

  static Weather parseWeather(String body) {
    final j = jsonDecode(body) as Map;
    final c = j['current'] as Map;
    final d = j['daily'] is Map ? j['daily'] as Map : const {};
    num? first(Object? v) => v is List && v.isNotEmpty && v.first is num ? v.first as num : null;
    return Weather(
      temperatureC: (c['temperature_2m'] as num).toDouble(),
      code: (c['weather_code'] as num).toInt(),
      humidity: c['relative_humidity_2m'] as num?,
      windKmh: c['wind_speed_10m'] as num?,
      maxC: first(d['temperature_2m_max']),
      minC: first(d['temperature_2m_min']),
      rainChance: first(d['precipitation_probability_max']),
    );
  }

  /// Tamil top stories, or local stories for [city] when given.
  Future<Sourced<List<NewsItem>>?> tamilNews({String? city, bool force = false}) async {
    final key = 'local_intel_news_v1_${city ?? 'top'}';
    final p = await SharedPreferences.getInstance();
    final cached = _cached(p.getString(key));
    final at = DateTime.tryParse('${cached?['at']}');
    List<NewsItem> items(Object? l) => l is List ? l.map(NewsItem.fromJson).whereType<NewsItem>().toList() : [];
    if (!force && at != null && DateTime.now().difference(at) < newsTtl) {
      return Sourced(items(cached?['items']), source: 'Google News (Tamil)', fetchedAt: at, cached: true);
    }
    try {
      final params = {'hl': 'ta', 'gl': 'IN', 'ceid': 'IN:ta'};
      final uri = city == null
          ? Uri.https('news.google.com', '/rss', params)
          : Uri.https('news.google.com', '/rss/search', {'q': city, ...params});
      final res = await _client.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw StateError('news ${res.statusCode}');
      final list = parseRss(utf8.decode(res.bodyBytes));
      final now = DateTime.now();
      await p.setString(key, jsonEncode({'at': now.toIso8601String(), 'items': list.map((e) => e.toJson()).toList()}));
      return Sourced(list, source: 'Google News (Tamil)', fetchedAt: now);
    } catch (_) {
      return at == null ? null : Sourced(items(cached?['items']), source: 'Google News (Tamil)', fetchedAt: at, cached: true);
    }
  }

  static List<NewsItem> parseRss(String xml, {int max = 12}) {
    final doc = XmlDocument.parse(xml);
    final out = <NewsItem>[];
    for (final item in doc.findAllElements('item')) {
      final title = item.getElement('title')?.innerText.trim() ?? '';
      final link = item.getElement('link')?.innerText.trim() ?? '';
      if (title.isEmpty || !link.startsWith('https://')) continue;
      final source = item.getElement('source')?.innerText.trim() ?? '';
      // Google appends " - Source" to titles; keep the headline only.
      final clean = source.isNotEmpty && title.endsWith(' - $source')
          ? title.substring(0, title.length - source.length - 3) : title;
      out.add(NewsItem(title: clean, source: source, link: link,
          published: _rfc822(item.getElement('pubDate')?.innerText)));
      if (out.length == max) break;
    }
    return out;
  }

  static DateTime? _rfc822(String? s) {
    if (s == null) return null;
    final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT').firstMatch(s);
    if (m == null) return null;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final mo = months.indexOf(m.group(2)!) + 1;
    if (mo == 0) return null;
    return DateTime.utc(int.parse(m.group(3)!), mo, int.parse(m.group(1)!), int.parse(m.group(4)!),
        int.parse(m.group(5)!), int.parse(m.group(6)!));
  }

  static Map<String, dynamic>? _cached(String? s) {
    if (s == null) return null;
    try {
      final j = jsonDecode(s);
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }
}
