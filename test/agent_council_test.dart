import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_agent/services/council/agent_council.dart';
import 'package:private_agent/trading/indicators.dart';
import 'package:private_agent/trading/risk_engine.dart';

/// 30 rising 5-minute candles: higher highs and lows, close above EMA/MA.
List<Candle> uptrend() => [
      for (var i = 0; i < 30; i++)
        Candle('t$i', 100 + i * 1.0, 101.6 + i * 1.0, 99.6 + i * 1.0, 101.2 + i * 1.0, 1000),
    ];

TradeSetup good() => TradeSetup(entry: 100, stopLoss: 94, confidence: 80, entryMinutesIst: 10 * 60,
    candleClosed: true, htfConfirmed: true, quoteAgeSeconds: 5);

void main() {
  test('all nine original specialists speak, Risk/Data/Security alone may veto', () {
    final v = runCouncil(CouncilCase(setup: good(), candles: uptrend(), quoteAgeSeconds: 5));
    expect(v.opinions.map((o) => o.agent).toSet(), Specialist.values.toSet());
    expect(Specialist.values.where((s) => s.mayVeto).toSet(),
        {Specialist.risk, Specialist.data, Specialist.security});
    expect(v.opinions.where((o) => o.veto).every((o) => o.agent.mayVeto), isTrue);
  });

  test('agreeing indicators, a passed gate and no veto give a PAPER candidate, never an order', () {
    final v = runCouncil(CouncilCase(setup: good(), candles: uptrend(), quoteAgeSeconds: 5));
    expect(v.decision, 'PAPER CANDIDATE: BULLISH (CE)', reason: v.describe());
    expect(v.describe(), contains('No order is placed'));
    expect(v.rebuttals, isNotEmpty);
  });

  test('a Risk veto ends in NO TRADE and the bullish dissent is kept', () {
    final s = good()..confidence = 60; // below the 70% rule
    final v = runCouncil(CouncilCase(setup: s, candles: uptrend(), quoteAgeSeconds: 5));
    expect(v.decision, 'NO TRADE');
    expect(v.arbiter.first, contains('SENTINEL'));
    expect(v.dissent.map((o) => o.agent), contains(Specialist.indicator));
  });

  test('Data vetoes stale quotes and thin candles; missing inputs never become a trade', () {
    expect(runCouncil(CouncilCase(setup: good(), candles: uptrend(), quoteAgeSeconds: 300)).arbiter.first,
        contains('NEXUS'));
    expect(runCouncil(CouncilCase(setup: good(), candles: uptrend().take(12).toList(), quoteAgeSeconds: 5)).decision,
        'NO TRADE');
    final none = runCouncil(CouncilCase(setup: good()));
    expect(none.decision, 'NO TRADE');
    expect(none.opinions.firstWhere((o) => o.agent == Specialist.market).stance, Stance.abstain,
        reason: 'no market feed is invented');
  });

  test('direction disagreement is NO TRADE even when the gate passes', () {
    final s = good()..side = 'SHORT'..entry = 100..stopLoss = 106;
    final v = runCouncil(CouncilCase(setup: s, candles: uptrend(), quoteAgeSeconds: 5));
    expect(v.decision, 'NO TRADE');
  });

  test('the council has no network, order or execution path', () {
    final src = File('lib/services/council/agent_council.dart').readAsStringSync();
    for (final banned in ['http', 'placeOrder', 'place_order', 'Socket', 'launchUrl', 'MethodChannel']) {
      expect(src.contains(banned), isFalse, reason: banned);
    }
  });
}
