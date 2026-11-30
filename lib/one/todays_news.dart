import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'brief_location.dart';

typedef NewsEdition = ({bool tamil, String topic});
typedef DatedHeadline = ({
  String title,
  String source,
  DateTime publishedAt,
  Uri link,
});

NewsEdition? todayNewsIntent(String text) {
  final lower = text.toLowerCase();
  final tamilScript = RegExp(r'[\u0B80-\u0BFF]').hasMatch(text);
  final tanglish = RegExp(
    r'\b(innaikku|innaiku|innaiki|inniku|innikki|inaiku|inikki)\b',
  ).hasMatch(lower);
  final today =
      tanglish ||
      RegExp(r'\btoday\b|இன்று|இன்னைக்கு|இன்னிக்கி').hasMatch(lower);
  final news = RegExp(r'\b(news|headlines?)\b|செய்தி').hasMatch(lower);
  if (!today || !news) return null;
  final topic = switch (lower) {
    _ when RegExp(r'\blocal\b|உள்ளூர்').hasMatch(lower) => 'local',
    _ when lower.contains('tamil nadu') || lower.contains('தமிழ்நாடு') =>
      'Tamil Nadu',
    _ when lower.contains('world') || lower.contains('உலக') => 'world',
    _ when lower.contains('business') || lower.contains('வணிக') => 'business',
    _ when lower.contains('sports') || lower.contains('விளையாட்டு') => 'sports',
    _ => '',
  };
  return (tamil: tamilScript || tanglish, topic: topic);
}

DateTime _ist(DateTime at) =>
    at.toUtc().add(const Duration(hours: 5, minutes: 30));
String _date(DateTime at) => _ist(at).toIso8601String().substring(0, 10);

bool isNewsSource(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host == 'news.google.com' &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    uri.path.startsWith('/rss/articles/');

List<DatedHeadline> parseTodayHeadlines(String rss, DateTime now) {
  final doc = XmlDocument.parse(rss);
  final items = <DatedHeadline>[];
  final seen = <String>{};
  for (final item
      in doc.rootElement.getElement('channel')?.findElements('item') ??
          <XmlElement>[]) {
    String field(String key) => item.getElement(key)?.innerText.trim() ?? '';
    final title = field('title');
    final source = field('source');
    final link = Uri.tryParse(field('link'));
    if (title.isEmpty ||
        title.length > 400 ||
        source.isEmpty ||
        source.length > 120 ||
        link == null ||
        !isNewsSource(link))
      continue;
    final DateTime date;
    try {
      date = HttpDate.parse(field('pubDate'));
    } on Exception {
      continue;
    }
    if (date.isAfter(now) || _date(date) != _date(now) || !seen.add(title))
      continue;
    items.add((title: title, source: source, publishedAt: date, link: link));
  }
  items.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
  return items.take(5).toList();
}

Future<({String display, String spoken})> getTodayNews(
  NewsEdition edition, {
  required bool externalLookups,
  http.Client? client,
  DateTime Function()? clock,
  BriefMarket? market,
}) async {
  final tamil = edition.tamil;
  ({String display, String spoken}) message(String text) =>
      (display: text, spoken: text);
  if (!externalLookups)
    return message(
      tamil
          ? 'அமைப்புகளில் இணையத் தேடல் முடக்கப்பட்டுள்ளது.'
          : 'External lookups are disabled in Settings.',
    );
  final local = edition.topic == 'local';
  final selected = local
      ? market ??
            (await BriefLocationService.instance.read()).currentAt(
              clock?.call() ?? DateTime.now(),
            )
      : null;
  if (local && selected == null) {
    return message(
      tamil
          ? 'உள்ளூர் செய்திகளுக்கு நகரத்தைத் தேர்ந்தெடுக்கவும்.'
          : 'Set a Daily Brief city to check local news.',
    );
  }
  final country = selected?.country ?? 'IN';
  final topic = selected == null
      ? edition.topic
      : '"${selected.city.replaceAll('"', '')}" ${selected.state}';
  final httpClient = client ?? http.Client();
  try {
    final uri =
        Uri.https('news.google.com', topic.isEmpty ? '/rss' : '/rss/search', {
          'hl': tamil ? 'ta' : 'en-$country',
          'gl': country,
          'ceid': '$country:${tamil ? 'ta' : 'en'}',
          if (topic.isNotEmpty) 'q': '$topic when:1d',
        });
    final response = await httpClient
        .send(http.Request('GET', uri)..followRedirects = false)
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200)
      throw const HttpException('News feed unavailable');
    final buffer = StringBuffer();
    await (() async {
      await for (final chunk in response.stream.transform(utf8.decoder)) {
        if (buffer.length + chunk.length > 1024 * 1024)
          throw const FormatException('RSS response too large');
        buffer.write(chunk);
      }
    })().timeout(const Duration(seconds: 6));
    final now = clock?.call() ?? DateTime.now();
    final articles = parseTodayHeadlines(buffer.toString(), now);
    if (articles.isEmpty)
      return message(
        tamil
            ? 'இன்றைய தேதியிட்ட செய்திகளை இப்போது உறுதிசெய்ய முடியவில்லை.'
            : 'I could not verify any headlines published today.',
      );
    final heading =
        (tamil ? 'இன்றைய தலைப்புச் செய்திகள்' : 'Today’s headlines') +
        (selected == null ? '' : ' · ${selected.city}');
    final rows = articles.map(
      (a) =>
          '${a.title}\n${a.source} · '
          '${_ist(a.publishedAt).toIso8601String().substring(11, 16)} IST\n${a.link}',
    );
    return (
      display: '$heading · ${_date(now)} IST\n\n${rows.join('\n\n')}',
      spoken: '$heading. ${articles.map((a) => a.title).join('. ')}.',
    );
  } on Exception {
    return message(
      tamil
          ? 'இன்றைய செய்திகளை இப்போது பெற முடியவில்லை. இணைய இணைப்பைச் சரிபார்க்கவும்.'
          : 'I could not retrieve today’s headlines. Check your internet connection.',
    );
  } finally {
    if (client == null) httpClient.close();
  }
}
