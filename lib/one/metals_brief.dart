import 'dart:convert';

import 'brief_location.dart';

enum Metal { gold, silver }

enum MetalSignal {
  buy('BUY'),
  smallBuy('SMALL BUY'),
  wait('WAIT'),
  hold('HOLD'),
  sellPressure('SELL PRESSURE'),
  strongSellPressure('STRONG SELL PRESSURE');

  const MetalSignal(this.label);
  final String label;

  bool get isPressure => this == sellPressure || this == strongSellPressure;
}

enum MarketKind {
  mcx,
  globalSpot,
  exchangeRate,
  dollar,
  yields,
  inflation,
  economicNews,
  labGold,
  aura,
}

enum EvidenceDirection { supportive, neutral, adverse }

typedef MetalDecision = ({MetalSignal signal, String reason});
typedef QuoteChange = ({int paise, double percent, String fromDay});

DateTime metalsIst(DateTime at) =>
    at.toUtc().add(const Duration(hours: 5, minutes: 30));
String metalsDay(DateTime at) =>
    metalsIst(at).toIso8601String().substring(0, 10);
String metalsTime(DateTime at) =>
    '${metalsDay(at)} ${metalsIst(at).toIso8601String().substring(11, 16)} IST';

String _text(Map<String, dynamic> raw, String key, int length) {
  final value = raw[key];
  if (value is! String || value.trim().isEmpty || value.length > length) {
    throw FormatException('Invalid $key.');
  }
  return value.trim();
}

DateTime _time(Map<String, dynamic> raw) {
  final text = _text(raw, 'publishedAt', 45);
  final rawTime = DateTime.tryParse(text);
  if (rawTime == null || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(text)) {
    throw const FormatException(
      'Each rate needs a publication time with its timezone.',
    );
  }
  return rawTime.toUtc();
}

Uri _source(Map<String, dynamic> raw) {
  final uri = Uri.tryParse(_text(raw, 'url', 500));
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443) {
    throw const FormatException('A valid HTTPS source link is required.');
  }
  return uri;
}

int? _rate(Map<String, dynamic> raw, String key) {
  final n = raw[key];
  if (n == null) return null;
  if (n is! int || n < 0 || n > 100000000) {
    throw FormatException('$key must be an integer amount in paise.');
  }
  return n;
}

class RetailMetalsQuote {
  RetailMetalsQuote.fromJson(Map<String, dynamic> raw)
    : at = _time(raw),
      gold22 = _rate(raw, 'gold22PaisePerGram'),
      gold24 = _rate(raw, 'gold24PaisePerGram'),
      silver = _rate(raw, 'silverPaisePerGram'),
      tax = _rate(raw, 'gstBasisPoints'),
      making = _rate(raw, 'makingPaisePerGram') {
    if ((gold22 == null && gold24 == null && silver == null) ||
        gold22 == 0 ||
        gold24 == 0 ||
        silver == 0 ||
        (gold22 != null && gold24 != null && gold22! > gold24!) ||
        (tax != null && tax! > 10000)) {
      throw const FormatException('The retail amounts or charges are invalid.');
    }
  }

  final DateTime at;
  final int? gold22, gold24, silver, tax, making;
  int? rate(Metal metal) => metal == Metal.gold ? gold22 : silver;
}

class MarketEvidence {
  MarketEvidence.fromJson(Map<String, dynamic> raw)
    : market = MarketKind.values.byName(_text(raw, 'kind', 25)),
      metal = Metal.values.byName(_text(raw, 'metal', 10)),
      direction = EvidenceDirection.values.byName(_text(raw, 'direction', 12)),
      publisher = _text(raw, 'source', 100),
      summary = _text(raw, 'summary', 260),
      url = _source(raw),
      at = _time(raw);

  final MarketKind market;
  final Metal metal;
  final EvidenceDirection direction;
  final String publisher, summary;
  final Uri url;
  final DateTime at;
}

class MetalsEvidence {
  MetalsEvidence._(
    this.market,
    this.publisher,
    this.source,
    this.retail,
    this.context,
  );

  factory MetalsEvidence.decode(String input) {
    if (input.length > 100000)
      throw const FormatException('Evidence file is too large.');
    final raw = jsonDecode(input);
    if (raw is! Map<String, dynamic> ||
        raw['schema'] != 'greensoil.metals.v1' ||
        raw['currency'] != 'INR' ||
        raw['basis'] != 'retail_board') {
      throw const FormatException(
        'Select a local retail-board evidence packet in INR.',
      );
    }
    final city = _text(raw, 'city', 80);
    final legacy =
        city == 'Madurai' && raw['state'] == null && raw['country'] == null;
    final market = legacy
        ? BriefMarket(city, 'Tamil Nadu', 'IN', district: city)
        : BriefMarket(
            city,
            _text(raw, 'state', 80),
            _text(raw, 'country', 2),
            district: raw['district'] == null
                ? null
                : _text(raw, 'district', 80),
          );
    if (market.country != 'IN') {
      throw const FormatException(
        'Local INR evidence requires an Indian market.',
      );
    }
    final publisher = _text(raw, 'source', 100);
    final url = _source(raw);
    final rows = raw['retail'];
    final context = raw['context'];
    if (rows is! List ||
        rows.length > 150 ||
        context is! List ||
        context.length > 60) {
      throw const FormatException(
        'Invalid set of retail rates or market evidence.',
      );
    }
    try {
      final quotes = rows
          .map(
            (entry) =>
                RetailMetalsQuote.fromJson(entry as Map<String, dynamic>),
          )
          .toList();
      final seen = <DateTime>{};
      for (final quote in quotes) {
        if (!seen.add(quote.at))
          throw const FormatException(
            'Duplicate or conflicting retail timestamp.',
          );
      }
      quotes.sort((a, b) => b.at.compareTo(a.at));
      return MetalsEvidence._(
        market,
        publisher,
        url,
        List.unmodifiable(quotes),
        List.unmodifiable(
          context.map(
            (entry) => MarketEvidence.fromJson(entry as Map<String, dynamic>),
          ),
        ),
      );
    } on ArgumentError {
      throw const FormatException(
        'An evidence category or direction was invalid.',
      );
    } on TypeError {
      throw const FormatException(
        'A rate or context row had an invalid format.',
      );
    }
  }

  final BriefMarket market;
  final String publisher;
  final Uri source;
  final List<RetailMetalsQuote> retail;
  final List<MarketEvidence> context;

  List<({String day, RetailMetalsQuote? quote})> week(
    DateTime now, {
    Metal? metal,
  }) {
    final rows = <String, RetailMetalsQuote>{};
    for (final quote in retail.where(
      (q) =>
          !q.at.isAfter(now) &&
          (metal == null ||
              q.rate(metal) != null ||
              (metal == Metal.gold && q.gold24 != null)),
    )) {
      rows.putIfAbsent(metalsDay(quote.at), () => quote);
    }
    return [
      for (var i = 0; i < 7; i++)
        (
          day: metalsDay(now.subtract(Duration(days: i))),
          quote: rows[metalsDay(now.subtract(Duration(days: i)))],
        ),
    ];
  }

  QuoteChange? change(DateTime now, int? Function(RetailMetalsQuote) rate) {
    final latest = retail
        .where(
          (q) =>
              !q.at.isAfter(now) &&
              metalsDay(q.at) == metalsDay(now) &&
              rate(q) != null,
        )
        .firstOrNull;
    final price = latest == null ? null : rate(latest);
    if (price == null) return null;
    for (final previous in retail.where(
      (q) => metalsDay(q.at).compareTo(metalsDay(now)) < 0,
    )) {
      final value = rate(previous);
      if (value != null) {
        return (
          paise: price - value,
          percent: (price - value) * 100 / value,
          fromDay: metalsDay(previous.at),
        );
      }
    }
    return null;
  }

  bool isFresh(DateTime now, RetailMetalsQuote? rate) {
    if (rate == null ||
        rate.at.isAfter(now) ||
        metalsDay(rate.at) != metalsDay(now))
      return false;
    final local = metalsIst(now);
    final published = metalsIst(rate.at);
    if (local.hour * 60 + local.minute >= 15 * 60 + 45 && published.hour < 15)
      return false;
    return now.difference(rate.at) <= const Duration(hours: 8);
  }

  List<MarketEvidence> currentContext(Metal metal, DateTime now) {
    final sorted =
        context
            .where(
              (x) =>
                  x.metal == metal &&
                  !x.at.isAfter(now) &&
                  now.difference(x.at) <= const Duration(hours: 24),
            )
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    return sorted;
  }

  MetalDecision decision(Metal metal, DateTime now) {
    final quote = week(now, metal: metal).first.quote;
    final changeInRate = change(now, (q) => q.rate(metal));
    if (!isFresh(now, quote) || changeInRate == null) {
      return (
        signal: MetalSignal.wait,
        reason:
            'DATA UNAVAILABLE · fresh local rate and comparable prior day required.',
      );
    }
    final evidence = currentContext(metal, now);
    final market = evidence
        .where(
          (x) =>
              x.market == MarketKind.mcx ||
              x.market == MarketKind.globalSpot ||
              x.market == MarketKind.exchangeRate,
        )
        .toList();
    final mcxHosts = market
        .where((x) => x.market == MarketKind.mcx)
        .map((x) => x.url.host)
        .toSet();
    final spotHosts = market
        .where((x) => x.market == MarketKind.globalSpot)
        .map((x) => x.url.host)
        .toSet();
    if (!mcxHosts.any((mcx) => spotHosts.any((spot) => spot != mcx))) {
      return (
        signal: MetalSignal.wait,
        reason:
            'DATA UNAVAILABLE · current independent MCX and global spot inputs required.',
      );
    }
    final up = market
        .where((x) => x.direction == EvidenceDirection.supportive)
        .map((x) => x.market)
        .toSet();
    final down = market
        .where((x) => x.direction == EvidenceDirection.adverse)
        .map((x) => x.market)
        .toSet();
    final conflictingMacro = evidence
        .where(
          (x) => [
            MarketKind.dollar,
            MarketKind.yields,
            MarketKind.inflation,
            MarketKind.economicNews,
            if (metal == Metal.gold) MarketKind.labGold,
          ].contains(x.market),
        )
        .any(
          (x) =>
              (up.isNotEmpty && x.direction == EvidenceDirection.adverse) ||
              (down.isNotEmpty && x.direction == EvidenceDirection.supportive),
        );
    if (conflictingMacro || (up.isNotEmpty && down.isNotEmpty)) {
      return (
        signal: MetalSignal.wait,
        reason: 'Current market inputs disagree. Uncertainty is elevated.',
      );
    }
    final move = changeInRate.percent;
    if (down.length >= 2 && move <= -2) {
      return (
        signal: MetalSignal.strongSellPressure,
        reason:
            'Retail fell at least 2% and multiple market inputs point lower.',
      );
    }
    if (down.length >= 2 && move <= -.75) {
      return (
        signal: MetalSignal.sellPressure,
        reason: 'Retail and multiple market inputs point lower.',
      );
    }
    if (up.length >= 2 && move <= -1) {
      return (
        signal: MetalSignal.buy,
        reason: 'Retail pulled back while multiple market inputs point higher.',
      );
    }
    if (up.length >= 2 && move <= -.25) {
      return (
        signal: MetalSignal.smallBuy,
        reason:
            'A smaller retail pullback coincides with supportive market inputs.',
      );
    }
    if (move.abs() < .5 && up.isEmpty && down.isEmpty) {
      return (
        signal: MetalSignal.hold,
        reason: 'Retail moved less than 0.5% with neutral market inputs.',
      );
    }
    return (
      signal: MetalSignal.wait,
      reason: 'Available evidence falls short of a directional signal.',
    );
  }
}

String pressureAlertKey(Metal metal, DateTime now, MetalSignal signal) =>
    '${metalsDay(now)}:${metal.name}:${signal.name}';
