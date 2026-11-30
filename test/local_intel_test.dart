import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:private_agent/screens/local_intel/local_intel_screen.dart';
import 'package:private_agent/services/local_intel/brief_schedule.dart';
import 'package:private_agent/services/local_intel/local_feeds.dart';
import 'package:private_agent/services/local_intel/local_place.dart';
import 'package:private_agent/services/local_intel/metals.dart';

/// Fixtures were recorded from the live free sources on 30 Nov 2026.
String fx(String name) => File('test/fixtures/local_intel/$name').readAsStringSync();

num _field(String file, List<String> path) {
  Object? v = jsonDecode(fx(file));
  for (final k in path) {
    v = (v as Map)[k];
  }
  return v as num;
}

void main() {
  final xau = _field('gold_xau.json', ['price']).toDouble();
  final xag = _field('gold_xag.json', ['price']).toDouble();
  final usdInr = _field('fx_usd.json', ['rates', 'INR']).toDouble();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('parsers on recorded live responses', () {
    test('gold-api spot and USD-INR', () {
      expect(MetalsService.parseSpot(fx('gold_xau.json'), 'XAU'), closeTo(xau, 1e-9));
      expect(MetalsService.parseSpot(fx('gold_xag.json'), 'XAG'), closeTo(xag, 1e-9));
      expect(MetalsService.parseUsdInr(fx('fx_usd.json')), closeTo(usdInr, 1e-9));
      expect(xau, inInclusiveRange(1000, 10000));
      expect(usdInr, inInclusiveRange(50, 150));
      expect(() => MetalsService.parseSpot(fx('gold_xag.json'), 'XAU'), throwsFormatException,
          reason: 'a silver answer is never read as gold');
      expect(() => MetalsService.parseUsdInr('{"result":"error"}'), throwsFormatException);
    });

    test('city search keeps district and state; no built-in city', () async {
      final r = LocalPlaceService.parseSearch(fx('geocode_coimbatore.json'));
      expect(r.first.city, 'Coimbatore');
      expect(r.first.district, 'Coimbatore district');
      expect(r.first.state, 'Tamil Nadu');
      expect(await LocalPlaceService(client: MockClient((_) async => http.Response('', 500))).current(), isNull);
    });

    test('Tamil Google News RSS: headline without source suffix, source and time', () {
      final items = LocalFeeds.parseRss(fx('news_ta.xml'));
      expect(items, isNotEmpty);
      for (final n in items) {
        expect(n.link, startsWith('https://'));
        expect(n.source, isNotEmpty);
        expect(n.title.endsWith(' - ${n.source}'), isFalse);
        expect(n.published, isNotNull);
      }
      expect(items.map((e) => e.source), contains('DinaMani'));
    });

    test('Open-Meteo current + daily (documented schema; live call was rate limited here)', () {
      final w = LocalFeeds.parseWeather('{"current":{"temperature_2m":29.4,"relative_humidity_2m":71,'
          '"weather_code":61,"wind_speed_10m":12.3},"daily":{"temperature_2m_max":[32.1],'
          '"temperature_2m_min":[24.0],"precipitation_probability_max":[80]}}');
      expect(w.temperatureC, 29.4);
      expect(Weather.describe(w.code), 'Rain');
      expect(Weather.describe(w.code, tamil: true), 'மழை');
      expect(w.rainChance, 80);
    });
  });

  group('signal rules', () {
    final now = DateTime.utc(2026, 11, 30, 6);
    SignalResult sig(List<double> p, {int sources = 2, DateTime? at}) =>
        metalSignal(p, latestAt: at ?? now, now: now, sources: sources);

    test('WAIT when data is thin or stale', () {
      expect(sig([1, 1, 1, 1]).signal, MetalSignal.wait);
      expect(sig([1, 1, 1, 1, 1], at: now.subtract(const Duration(hours: 40))).signal, MetalSignal.wait);
      expect(metalSignal([1, 1, 1, 1, 1], latestAt: null, now: now, sources: 2).signal, MetalSignal.wait);
    });

    test('each signal is reachable and explained', () {
      expect(sig([100, 100, 100, 100, 100, 100, 100]).signal, MetalSignal.hold);
      expect(sig([100, 100, 100, 100, 100, 100, 104]).signal, MetalSignal.wait, reason: 'expensive');
      expect(sig([100, 100, 100, 100, 100, 96.5, 96.7]).signal, MetalSignal.buy);
      expect(sig([100, 100, 100, 100, 100, 97.8, 97.9]).signal, MetalSignal.smallBuy);
      expect(sig([100, 100, 99.5, 99, 98.5, 98.2, 97.9]).signal, MetalSignal.sellPressure);
      expect(sig([100, 99, 98, 97.5, 97, 96.8, 95.5]).signal, MetalSignal.strongSellPressure);
      final r = sig([100, 100, 100, 100, 100, 100, 100]);
      expect(r.evidence.first, contains('7-day change'));
      expect(r.evidence.last, contains('Not a guarantee'));
    });

    test('a single automated source cannot produce BUY', () {
      final r = sig([100, 100, 100, 100, 100, 96.5, 96.7], sources: 1);
      expect(r.signal, MetalSignal.smallBuy);
      expect(r.evidence.join(' '), contains('Single automated source'));
    });
  });

  group('metals service', () {
    test('refresh converts spot to INR per gram, keeps one row per IST day and 30 days', () async {
      final client = MockClient((req) async => switch (req.url.path) {
            '/price/XAU' => http.Response(fx('gold_xau.json'), 200),
            '/price/XAG' => http.Response(fx('gold_xag.json'), 200),
            _ => http.Response(fx('fx_usd.json'), 200),
          });
      final m = MetalsService(client: client);
      final at = DateTime.utc(2026, 11, 30, 4, 15); // 09:45 IST
      final r = await m.refresh(now: at);
      expect(r.error, isNull);
      final d = r.days.single;
      expect(d.date, '2026-11-30');
      expect(d.gold24Spot, closeTo(xau * usdInr / gramsPerTroyOunce, 1e-6));
      expect(d.gold22Spot, closeTo(d.gold24Spot! * 22 / 24, 1e-9));
      expect(d.sovereignSpot, closeTo(d.gold22Spot! * 8, 1e-9));
      expect(d.silverKgSpot, closeTo(d.silverSpot! * 1000, 1e-9));
      await m.refresh(now: at.add(const Duration(hours: 1)));
      expect((await m.history()).length, 1, reason: 'same IST day updates in place');
      for (var i = 1; i <= 35; i++) {
        await m.refresh(now: at.add(Duration(days: i)));
      }
      expect((await m.history()).length, 30);
    });

    test('a failed source invents nothing and says so', () async {
      final m = MetalsService(client: MockClient((_) async => http.Response('busy', 503)));
      final r = await m.refresh();
      expect(r.days, isEmpty);
      expect(r.error, contains('could not be fetched'));
    });

    test('local rate needs a named source and counts as a second source', () async {
      final m = MetalsService(client: MockClient((_) async => http.Response('', 500)));
      final now = DateTime.utc(2026, 11, 30, 5);
      await m.setLocal(gold22: 7350, source: 'Shop board', now: now);
      final d = (await m.history()).single;
      expect(d.local22, 7350);
      expect(d.localSource, 'Shop board');
      expect(MetalsService.sourcesFor(d.copyWith(gold24Spot: 8000)), 2);
      expect(MetalsService.istDate(DateTime.utc(2026, 11, 30, 19)), '2026-12-01');
    });
  });

  test('brief times default to 09:45 and 15:45 IST and schedule the next occurrence', () async {
    final s = await BriefSchedule.instance.load();
    expect(s.on, isFalse, reason: 'reminders are opt-in');
    expect((s.morning, s.afternoon), (9 * 60 + 45, 15 * 60 + 45));
    final at = BriefSchedule.nextIst(9 * 60 + 45, DateTime.utc(2026, 11, 30, 3, 0)); // 08:30 IST
    expect(at, DateTime.utc(2026, 11, 30, 4, 15));
    final tomorrow = BriefSchedule.nextIst(9 * 60 + 45, DateTime.utc(2026, 11, 30, 5, 0)); // 10:30 IST
    expect(tomorrow, DateTime.utc(2026, 12, 1, 4, 15));
  });

  testWidgets('screen with no data is honest everywhere', (tester) async {
    final offline = MockClient((_) async => http.Response('', 503));
    await tester.pumpWidget(MaterialApp(home: LocalIntelScreen(
      autoRefresh: false,
      places: LocalPlaceService(client: offline),
      feeds: LocalFeeds(client: offline),
      metals: MetalsService(client: offline),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('No location yet'), findsOneWidget);
    expect(find.textContaining('Set a location to see local weather'), findsOneWidget);
    expect(find.textContaining('No price saved for today'), findsOneWidget);
    expect(find.text('Gold signal: WAIT'), findsOneWidget);
    expect(find.text('Silver signal: WAIT'), findsOneWidget);
    expect(find.textContaining('Madurai'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
