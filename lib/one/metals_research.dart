import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import 'metals_brief.dart';

typedef SpotReference = ({String symbol, double usd, DateTime asOf});
typedef ResearchHeadline = ({
  String publisher,
  String title,
  Uri url,
  DateTime date,
});
typedef MetalsResearch = ({
  List<(SpotReference, bool)> spot,
  List<ResearchHeadline> news,
  List<ResearchHeadline> science,
  List<String> unavailable,
});

final fedRss = Uri.https('www.federalreserve.gov', '/feeds/press_monetary.xml');
final ecbRss = Uri.https('www.ecb.europa.eu', '/rss/press.html');
final crossrefWorks = Uri.https('api.crossref.org', '/works', {
  'query.bibliographic':
      'gold nuclei production nuclear transmutation lead gold',
  'filter': 'from-pub-date:2024-01-01,type:journal-article',
  'rows': '12',
  'select': 'title,DOI,published,publisher',
});
final cernResearch = Uri.https(
  'home.cern',
  '/alice-detects-conversion-lead-gold-lhc/',
);

SpotReference parseSpotReference(String raw, String symbol, DateTime now) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  final stamp = data['updatedAt'];
  final when = stamp is String && stamp.endsWith('Z')
      ? DateTime.tryParse(stamp)
      : null;
  final usd = data['price'];
  if (data['symbol'] != symbol ||
      data['currency'] != 'USD' ||
      usd is! num ||
      !usd.isFinite ||
      usd <= 0 ||
      when == null ||
      when.isAfter(now.add(const Duration(minutes: 2)))) {
    throw const FormatException('Malformed USD spot reference');
  }
  return (symbol: symbol, usd: usd.toDouble(), asOf: when);
}

bool isSpotCurrent(SpotReference quote, DateTime now) =>
    !quote.asOf.isAfter(now) &&
    now.difference(quote.asOf) <= const Duration(minutes: 20);

List<ResearchHeadline> parsePolicyFeed(
  String raw,
  Uri feed,
  String publisher,
  DateTime now,
) {
  final rss = XmlDocument.parse(raw.replaceFirst('\uFEFF', ''));
  final items = <ResearchHeadline>[];
  for (final item in rss.findAllElements('item')) {
    final title = item.getElement('title')?.innerText.trim() ?? '';
    final link = Uri.tryParse(item.getElement('link')?.innerText.trim() ?? '');
    if (title.isEmpty ||
        title.length > 300 ||
        link == null ||
        link.scheme != 'https' ||
        !link.hasAuthority ||
        link.origin != feed.origin ||
        link.userInfo.isNotEmpty)
      continue;
    try {
      final value = item.getElement('pubDate')?.innerText.trim() ?? '';
      final offset = RegExp(r' ([+-])(\d{2})(\d{2})$').firstMatch(value);
      if (offset != null &&
          (int.parse(offset[2]!) > 23 || int.parse(offset[3]!) > 59))
        continue;
      final date = offset == null
          ? HttpDate.parse(value)
          : HttpDate.parse('${value.substring(0, offset.start)} GMT').subtract(
              Duration(
                minutes:
                    (int.parse(offset[2]!) * 60 + int.parse(offset[3]!)) *
                    (offset[1] == '+' ? 1 : -1),
              ),
            );
      if (!date.isAfter(now))
        items.add((publisher: publisher, title: title, url: link, date: date));
    } on Exception {
      continue;
    }
  }
  items.sort((a, b) => b.date.compareTo(a.date));
  return items.take(8).toList();
}

List<ResearchHeadline> parseScienceMetadata(String raw, DateTime now) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  final items = (data['message'] as Map)['items'] as List;
  final output = <ResearchHeadline>[];
  for (final item in items.whereType<Map>()) {
    final titles = item['title'];
    final title =
        (titles is List && titles.isNotEmpty && titles.first is String)
        ? (titles.first as String).trim()
        : '';
    final parts = (item['published'] as Map?)?['date-parts'];
    final dates = parts is List && parts.isNotEmpty ? parts.first : null;
    final doi = item['DOI'];
    if (!RegExp(r'\b(gold|au)\b', caseSensitive: false).hasMatch(title) ||
        !RegExp(
          r'transmut|gold nuclei|\blead\b|nuclear fusion',
          caseSensitive: false,
        ).hasMatch(title) ||
        title.length > 300 ||
        doi is! String ||
        !RegExp(r'^10\.\d{4,9}/[-._;()/:a-zA-Z0-9]+$').hasMatch(doi) ||
        dates is! List ||
        dates.length != 3 ||
        dates.any((v) => v is! int))
      continue;
    final date = DateTime.utc(
      dates[0] as int,
      dates[1] as int,
      dates[2] as int,
    );
    if (date.year != dates[0] ||
        date.month != dates[1] ||
        date.day != dates[2] ||
        date.isAfter(now))
      continue;
    output.add((
      publisher: 'Crossref publication metadata',
      title: title,
      url: Uri.https('doi.org', '/$doi'),
      date: date,
    ));
  }
  output.sort((a, b) => b.date.compareTo(a.date));
  return output.take(6).toList();
}

typedef RetailTrend = ({
  int days,
  String fromDay,
  String toDay,
  double percent,
});

List<RetailTrend> localRetailTrends(
  MetalsEvidence evidence,
  Metal metal,
  DateTime now,
) {
  final last = evidence.week(now, metal: metal).first.quote;
  final latest = last?.rate(metal);
  if (latest == null || !evidence.isFresh(now, last)) return [];
  final result = <RetailTrend>[];
  for (final days in [7, 30, 90]) {
    final target = now.subtract(Duration(days: days));
    final targetDay = metalsDay(target);
    final earliest = metalsDay(target.subtract(const Duration(days: 3)));
    final previous = evidence.retail
        .where(
          (q) =>
              q.rate(metal) != null &&
              metalsDay(q.at).compareTo(targetDay) <= 0 &&
              metalsDay(q.at).compareTo(earliest) >= 0,
        )
        .firstOrNull;
    if (previous == null) continue;
    final prior = previous.rate(metal)!;
    result.add((
      days: days,
      fromDay: metalsDay(previous.at),
      toDay: metalsDay(last!.at),
      percent: (latest - prior) * 100 / prior,
    ));
  }
  return result;
}

class MetalsResearchLoader {
  MetalsResearchLoader({http.Client? client})
    : _client = client ?? http.Client();
  final http.Client _client;
  void close() => _client.close();

  Future<String> _read(Uri uri, String accepts) async {
    return (() async {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['Accept'] = accepts;
      final response = await _client.send(request);
      if (response.statusCode != 200)
        throw const HttpException('Reference unavailable');
      final bytes = <int>[];
      await for (final part in response.stream) {
        if (bytes.length + part.length > 800000)
          throw const FormatException('Reference too large');
        bytes.addAll(part);
      }
      return utf8.decode(bytes);
    })().timeout(const Duration(seconds: 9));
  }

  Future<MetalsResearch> load(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    final failures = <String>[];
    Future<(SpotReference, bool)?> spot(String symbol) async {
      final key = 'one_metals_reference_$symbol';
      final lastAttempt = prefs.getInt('${key}_attempt');
      if (lastAttempt == null ||
          now.millisecondsSinceEpoch - lastAttempt >= 60000) {
        await prefs.setInt('${key}_attempt', now.millisecondsSinceEpoch);
        try {
          final raw = await _read(
            Uri.https('api.gold-api.com', '/price/$symbol'),
            'application/json',
          );
          final quote = parseSpotReference(raw, symbol, DateTime.now());
          final cached = prefs.getString(key);
          if (cached != null &&
              quote.asOf.isBefore(
                parseSpotReference(cached, symbol, DateTime.now()).asOf,
              )) {
            throw const FormatException('Older reference timestamp');
          }
          await prefs.setString(key, raw);
          return (quote, false);
        } catch (_) {
          failures.add('$symbol USD spot');
        }
      }
      try {
        final raw = prefs.getString(key);
        if (raw != null)
          return (parseSpotReference(raw, symbol, DateTime.now()), true);
      } catch (_) {}
      return null;
    }

    Future<List<ResearchHeadline>> policy(Uri feed, String label) async {
      try {
        final list = parsePolicyFeed(
          await _read(feed, 'application/rss+xml, text/xml'),
          feed,
          label,
          now,
        );
        if (list.isEmpty) failures.add(label);
        return list;
      } catch (_) {
        failures.add(label);
        return [];
      }
    }

    Future<List<ResearchHeadline>> science() async {
      try {
        return parseScienceMetadata(
          await _read(crossrefWorks, 'application/json'),
          now,
        );
      } catch (_) {
        failures.add('Crossref science search');
        return [];
      }
    }

    final feeds = Future.wait([
      policy(fedRss, 'Federal Reserve monetary policy'),
      policy(ecbRss, 'European Central Bank press'),
      science(),
    ]);
    final gold = await spot('XAU');
    await Future<void>.delayed(const Duration(seconds: 1));
    final silver = await spot('XAG');
    final articles = await feeds;
    final news = [...articles[0], ...articles[1]]
      ..sort((a, b) => b.date.compareTo(a.date));
    return (
      spot: [?gold, ?silver],
      news: news.take(8).toList(),
      science: articles[2],
      unavailable: failures,
    );
  }
}
