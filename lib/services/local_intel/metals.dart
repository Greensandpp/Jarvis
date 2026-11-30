import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const gramsPerTroyOunce = 31.1034768;
const sovereignGrams = 8.0;

/// One IST trading day. Spot values are international spot converted to INR
/// (no import duty, GST or making charges). Local values are only what the
/// owner entered, with the source they named; never estimated.
class MetalDay {
  const MetalDay({
    required this.date,
    this.gold24Spot,
    this.silverSpot,
    this.usdInr,
    this.local22,
    this.local24,
    this.localSilver,
    this.localSource,
    this.fetchedAt,
  });

  final String date; // yyyy-MM-dd in IST
  final double? gold24Spot; // INR per gram, 24K spot equivalent
  final double? silverSpot; // INR per gram, spot equivalent
  final double? usdInr;
  final double? local22; // INR per gram, owner entered
  final double? local24;
  final double? localSilver;
  final String? localSource;
  final DateTime? fetchedAt;

  double? get gold22Spot => gold24Spot == null ? null : gold24Spot! * 22 / 24;
  double? get sovereignSpot => gold22Spot == null ? null : gold22Spot! * sovereignGrams;
  double? get silverKgSpot => silverSpot == null ? null : silverSpot! * 1000;

  MetalDay copyWith({double? gold24Spot, double? silverSpot, double? usdInr, double? local22,
          double? local24, double? localSilver, String? localSource, DateTime? fetchedAt}) =>
      MetalDay(
        date: date,
        gold24Spot: gold24Spot ?? this.gold24Spot,
        silverSpot: silverSpot ?? this.silverSpot,
        usdInr: usdInr ?? this.usdInr,
        local22: local22 ?? this.local22,
        local24: local24 ?? this.local24,
        localSilver: localSilver ?? this.localSilver,
        localSource: localSource ?? this.localSource,
        fetchedAt: fetchedAt ?? this.fetchedAt,
      );

  Map<String, dynamic> toJson() => {
        'date': date, 'g24': gold24Spot, 'ag': silverSpot, 'fx': usdInr, 'l22': local22,
        'l24': local24, 'lag': localSilver, 'lsrc': localSource, 'at': fetchedAt?.toIso8601String(),
      };

  static MetalDay? fromJson(Object? j) {
    if (j is! Map || j['date'] is! String) return null;
    double? d(Object? v) => v is num && v.isFinite && v > 0 ? v.toDouble() : null;
    return MetalDay(
      date: j['date'] as String, gold24Spot: d(j['g24']), silverSpot: d(j['ag']), usdInr: d(j['fx']),
      local22: d(j['l22']), local24: d(j['l24']), localSilver: d(j['lag']),
      localSource: j['lsrc'] as String?, fetchedAt: DateTime.tryParse('${j['at']}'),
    );
  }
}

enum MetalSignal { buy, smallBuy, wait, hold, sellPressure, strongSellPressure }

extension MetalSignalText on MetalSignal {
  String get label => switch (this) {
        MetalSignal.buy => 'BUY',
        MetalSignal.smallBuy => 'SMALL BUY',
        MetalSignal.wait => 'WAIT',
        MetalSignal.hold => 'HOLD',
        MetalSignal.sellPressure => 'SELL PRESSURE',
        MetalSignal.strongSellPressure => 'STRONG SELL PRESSURE',
      };
  String get tamil => switch (this) {
        MetalSignal.buy => 'வாங்கலாம்',
        MetalSignal.smallBuy => 'சிறிதளவு வாங்கலாம்',
        MetalSignal.wait => 'காத்திருக்கவும்',
        MetalSignal.hold => 'தற்போதைய நிலை தொடரவும்',
        MetalSignal.sellPressure => 'விலை இறக்க அழுத்தம்',
        MetalSignal.strongSellPressure => 'வலுவான விலை இறக்க அழுத்தம்',
      };
}

class SignalResult {
  const SignalResult(this.signal, this.evidence);
  final MetalSignal signal;
  final List<String> evidence;
}

/// Pure rules over daily prices (oldest first). Evidence, not a guarantee.
/// - WAIT when fewer than 5 days, today's price is stale (> 36 h) or the price
///   is 2% or more above its 7-day average (expensive).
/// - STRONG SELL PRESSURE: down 4% or more over 7 days and still falling 1%+ today.
/// - SELL PRESSURE: down 2% or more over 7 days and still falling today.
/// - BUY: 2% or more below the 7-day average and steady or rising today.
/// - SMALL BUY: 1% to 2% below the 7-day average and steady or rising today.
/// - HOLD: otherwise (within about 1% of the average).
/// With a single automated source and no recent owner-entered local rate, BUY
/// is reduced to SMALL BUY.
SignalResult metalSignal(List<double> prices, {required DateTime? latestAt, required DateTime now,
    required int sources, String unit = 'gram'}) {
  final e = <String>[];
  if (prices.length < 5) {
    return SignalResult(MetalSignal.wait, ['Only ${prices.length} day(s) of prices saved; 5 are needed.']);
  }
  if (latestAt == null || now.difference(latestAt) > const Duration(hours: 36)) {
    return const SignalResult(MetalSignal.wait, ['Latest price is older than 36 hours.']);
  }
  final week = prices.length > 7 ? prices.sublist(prices.length - 7) : prices;
  final last = week.last, first = week.first, prev = week[week.length - 2];
  final avg = week.reduce((a, b) => a + b) / week.length;
  final ch7 = (last - first) / first * 100, ch1 = (last - prev) / prev * 100, vsAvg = (last - avg) / avg * 100;
  String pc(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}%';
  e.add('${week.length}-day change ${pc(ch7)}; 1-day change ${pc(ch1)}; vs ${week.length}-day average ${pc(vsAvg)}.');
  MetalSignal s;
  if (ch7 <= -4 && ch1 <= -1) {
    s = MetalSignal.strongSellPressure;
  } else if (ch7 <= -2 && ch1 < 0) {
    s = MetalSignal.sellPressure;
  } else if (vsAvg >= 2) {
    s = MetalSignal.wait;
    e.add('Price is well above its recent average.');
  } else if (vsAvg <= -2 && ch1 >= 0) {
    s = MetalSignal.buy;
  } else if (vsAvg <= -1 && ch1 >= 0) {
    s = MetalSignal.smallBuy;
  } else {
    s = MetalSignal.hold;
  }
  if (sources < 2) {
    e.add('Single automated source; add today\'s local jeweller rate to cross-check.');
    if (s == MetalSignal.buy) s = MetalSignal.smallBuy;
  }
  e.add('Rules on saved daily prices only. Not a guarantee or advice.');
  return SignalResult(s, e);
}

/// International spot (gold-api.com) converted with USD-INR (open.er-api.com),
/// both free and keyless. One observation per IST day, 30 days kept.
class MetalsService {
  MetalsService({http.Client? client}) : _client = client ?? http.Client();
  static final instance = MetalsService();
  static const _key = 'local_intel_metals_v1';
  final http.Client _client;

  static String istDate(DateTime t) {
    final ist = t.toUtc().add(const Duration(hours: 5, minutes: 30));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${ist.year}-${two(ist.month)}-${two(ist.day)}';
  }

  Future<List<MetalDay>> history() async {
    final p = await SharedPreferences.getInstance();
    try {
      final l = jsonDecode(p.getString(_key) ?? '[]');
      final days = (l is List ? l : const []).map(MetalDay.fromJson).whereType<MetalDay>().toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      return days;
    } catch (_) {
      return [];
    }
  }

  Future<void> _store(List<MetalDay> days) async {
    days.sort((a, b) => a.date.compareTo(b.date));
    final keep = days.length > 30 ? days.sublist(days.length - 30) : days;
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(keep.map((d) => d.toJson()).toList()));
  }

  Future<void> _upsert(String date, MetalDay Function(MetalDay) change) async {
    final days = await history();
    final i = days.indexWhere((d) => d.date == date);
    final next = change(i >= 0 ? days[i] : MetalDay(date: date));
    if (i >= 0) {
      days[i] = next;
    } else {
      days.add(next);
    }
    await _store(days);
  }

  static double parseSpot(String body, String symbol) {
    final j = jsonDecode(body);
    if (j is! Map || j['symbol'] != symbol || j['currency'] != 'USD' || j['price'] is! num) {
      throw const FormatException('Unexpected spot response');
    }
    final v = (j['price'] as num).toDouble();
    if (!v.isFinite || v <= 0) throw const FormatException('Invalid spot price');
    return v;
  }

  static double parseUsdInr(String body) {
    final j = jsonDecode(body);
    final r = j is Map && j['result'] == 'success' && j['rates'] is Map ? (j['rates'] as Map)['INR'] : null;
    if (r is! num || r <= 0) throw const FormatException('Unexpected FX response');
    return r.toDouble();
  }

  /// Fetches today's spot. On failure the saved history is returned unchanged
  /// and the message says why; nothing is invented.
  Future<({List<MetalDay> days, String? error})> refresh({DateTime? now}) async {
    final t = now ?? DateTime.now();
    try {
      final responses = await Future.wait([
        _client.get(Uri.https('api.gold-api.com', '/price/XAU')),
        _client.get(Uri.https('api.gold-api.com', '/price/XAG')),
        _client.get(Uri.https('open.er-api.com', '/v6/latest/USD')),
      ]).timeout(const Duration(seconds: 15));
      if (responses.any((r) => r.statusCode != 200)) throw StateError('source unavailable');
      final xau = parseSpot(responses[0].body, 'XAU'), xag = parseSpot(responses[1].body, 'XAG');
      final fx = parseUsdInr(responses[2].body);
      await _upsert(istDate(t), (d) => d.copyWith(
          gold24Spot: xau * fx / gramsPerTroyOunce, silverSpot: xag * fx / gramsPerTroyOunce,
          usdInr: fx, fetchedAt: t));
      return (days: await history(), error: null);
    } catch (_) {
      return (days: await history(), error: 'Live prices could not be fetched. Showing saved prices only.');
    }
  }

  /// Owner-entered local jeweller rates for today (INR per gram).
  Future<void> setLocal({double? gold22, double? gold24, double? silver, required String source, DateTime? now}) =>
      _upsert(istDate(now ?? DateTime.now()), (d) => d.copyWith(
          local22: gold22, local24: gold24, localSilver: silver, localSource: source.trim()));

  static int sourcesFor(MetalDay? today) =>
      today == null ? 0 : (today.gold24Spot != null ? 1 : 0) + (today.local22 != null || today.local24 != null ? 1 : 0);
}
