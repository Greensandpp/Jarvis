import '../../trading/indicators.dart';
import '../../trading/risk_engine.dart';

/// The nine original Command Center specialists.
enum Specialist {
  analyst('AI Analyst Agent', 'ORACLE'),
  indicator('Indicator Agent', 'VECTOR'),
  telegram('Telegram Agent', 'RELAY'),
  ledger('P&L Ledger Agent', 'LEDGER'),
  market('Market Intelligence Agent', 'PULSE'),
  bot('Trading Bot Agent', 'PILOT'),
  risk('Risk Management Agent', 'SENTINEL'),
  data('Data & Sync Agent', 'NEXUS'),
  security('Security Agent', 'AEGIS');

  const Specialist(this.title, this.code);
  final String title;
  final String code;

  /// Only Risk, Data and Security may veto; a veto always ends in NO TRADE.
  bool get mayVeto => this == risk || this == data || this == security;
}

enum Stance { bull, bear, noTrade, abstain }

class Opinion {
  const Opinion(this.agent, this.stance, this.confidence, this.reasons, {this.veto = false});
  final Specialist agent;
  final Stance stance;
  final int confidence; // 0..100
  final List<String> reasons;
  final bool veto;
}

class Rebuttal {
  const Rebuttal(this.from, this.to, this.text);
  final Specialist from;
  final Specialist to;
  final String text;
}

class CouncilVerdict {
  const CouncilVerdict({required this.decision, required this.opinions, required this.rebuttals,
      required this.dissent, required this.arbiter});
  final String decision; // NO TRADE · PAPER CANDIDATE: BULLISH (CE) · PAPER CANDIDATE: BEARISH (PE)
  final List<Opinion> opinions;
  final List<Rebuttal> rebuttals;
  final List<Opinion> dissent; // opinions that disagree with the decision, kept verbatim
  final List<String> arbiter;

  bool get noTrade => decision == 'NO TRADE';

  String describe() {
    final b = StringBuffer('Neutral arbiter: $decision\n');
    for (final a in arbiter) {
      b.writeln('  - $a');
    }
    b.writeln('\nSpecialists');
    for (final o in opinions) {
      b.writeln('${o.agent.code} ${o.agent.title}: ${_stance(o.stance)}${o.veto ? ' · VETO' : ''} (${o.confidence}%)');
      for (final r in o.reasons) {
        b.writeln('  - $r');
      }
    }
    if (rebuttals.isNotEmpty) {
      b.writeln('\nRebuttals');
      for (final r in rebuttals) {
        b.writeln('${r.from.code} to ${r.to.code}: ${r.text}');
      }
    }
    if (dissent.isNotEmpty) {
      b.writeln('\nDissent kept');
      for (final o in dissent) {
        b.writeln('${o.agent.code}: ${_stance(o.stance)} - ${o.reasons.first}');
      }
    }
    b.write('\nPAPER review only. No order is placed by any agent.');
    return b.toString();
  }

  static String _stance(Stance s) => switch (s) {
        Stance.bull => 'BULLISH',
        Stance.bear => 'BEARISH',
        Stance.noTrade => 'NO TRADE',
        Stance.abstain => 'ABSTAIN',
      };
}

/// Facts the council may use. Everything else is unknown and said to be.
class CouncilCase {
  const CouncilCase({required this.setup, this.candles = const [], this.quoteAgeSeconds,
      this.marketNote, this.rules});
  final TradeSetup setup;
  final List<Candle> candles;

  /// Null when no live feed verified the quote (manual entry).
  final int? quoteAgeSeconds;

  /// Owner-supplied market context, or null (PULSE then abstains).
  final String? marketNote;
  final TradingRules? rules;
}

/// One bounded round of positions, one round of rebuttals, then a neutral
/// arbiter. Deterministic, offline, and incapable of placing an order.
CouncilVerdict runCouncil(CouncilCase c) {
  final rules = c.rules ?? TradingRules();
  final gate = evaluateTrade(c.setup, rules);
  final ind = c.candles.length >= 10 ? analyzeCandles(c.candles) : null;
  final ops = <Opinion>[];
  final wantBull = c.setup.side.toUpperCase() != 'SHORT';

  // VECTOR: indicators only.
  if (ind == null) {
    ops.add(Opinion(Specialist.indicator, Stance.abstain, 0,
        ['Fewer than 10 candles supplied (${c.candles.length}); no indicator view.']));
  } else {
    final s = ind.bias.startsWith('BULL') ? Stance.bull : ind.bias.startsWith('BEAR') ? Stance.bear : Stance.noTrade;
    ops.add(Opinion(Specialist.indicator, ind.tradeable ? s : Stance.noTrade, ind.score,
        ['Bias ${ind.bias}, confluence ${ind.score}/100.', ...ind.reasons.take(3)]));
  }

  // ORACLE: synthesis of the stated setup and the indicator view.
  final indStance = ops.first.stance;
  final wanted = wantBull ? Stance.bull : Stance.bear;
  if (ind == null) {
    ops.add(Opinion(Specialist.analyst, Stance.noTrade, 40,
        ['Setup confidence ${c.setup.confidence.round()}% is unconfirmed without candles.']));
  } else if (indStance == wanted) {
    ops.add(Opinion(Specialist.analyst, wanted, ((c.setup.confidence + ind.score) / 2).round(),
        ['Setup direction agrees with the indicator bias.', 'Stated confidence ${c.setup.confidence.round()}%.']));
  } else {
    ops.add(Opinion(Specialist.analyst, Stance.noTrade, 60,
        ['Setup is ${wantBull ? 'long CE' : 'long PE'} but indicators say ${ind.bias}.']));
  }

  // PULSE: only owner-supplied context; never invented.
  final note = c.marketNote?.trim();
  ops.add(note == null || note.isEmpty
      ? const Opinion(Specialist.market, Stance.abstain, 0, ['No verified market feed or note supplied.'])
      : Opinion(Specialist.market, Stance.abstain, 30, ['Context noted, not scored: $note']));

  // SENTINEL: the PAPER risk gate decides; any failed rule is a veto.
  // A pass is permission, not direction: SENTINEL never votes a side.
  ops.add(gate.trade
      ? Opinion(Specialist.risk, Stance.abstain, 70,
          ['Risk gate passed: ${gate.lots} lot(s), est. risk ₹${gate.estimatedRisk.round()} incl. fees.',
            ...gate.warnings])
      : Opinion(Specialist.risk, Stance.noTrade, 100, gate.reasons.isEmpty ? ['Risk gate refused.'] : gate.reasons,
          veto: true));

  // NEXUS: data adequacy.
  final dataIssues = <String>[
    if (c.candles.isNotEmpty && c.candles.length < 20) 'Only ${c.candles.length} candles; 20 or more needed for a stable read.',
    if (c.quoteAgeSeconds != null && c.quoteAgeSeconds! > rules.maxQuoteAgeSeconds)
      'Quote is ${c.quoteAgeSeconds}s old (limit ${rules.maxQuoteAgeSeconds}s).',
  ];
  if (dataIssues.isNotEmpty) {
    ops.add(Opinion(Specialist.data, Stance.noTrade, 100, dataIssues, veto: true));
  } else {
    ops.add(Opinion(Specialist.data, Stance.abstain, 50, [
      c.quoteAgeSeconds == null
          ? 'Prices were entered by hand; freshness is not verified by a live feed.'
          : 'Quote age ${c.quoteAgeSeconds}s within limit.',
    ]));
  }

  // LEDGER: day loss against the hard limit.
  final used = c.setup.realizedLossToday / rules.dailyHardLoss;
  ops.add(used >= 0.8
      ? Opinion(Specialist.ledger, Stance.noTrade, 90,
          ['₹${c.setup.realizedLossToday.round()} lost today is ${(used * 100).round()}% of the ₹${rules.dailyHardLoss.round()} limit.'])
      : Opinion(Specialist.ledger, Stance.abstain, 40,
          ['Day loss ₹${c.setup.realizedLossToday.round()} of ₹${rules.dailyHardLoss.round()} limit.']));

  // AEGIS: the boundary itself.
  ops.add(rules.paperOnly
      ? const Opinion(Specialist.security, Stance.abstain, 100, ['PAPER-only boundary intact; no execution path exists.'])
      : const Opinion(Specialist.security, Stance.noTrade, 100, ['Live execution is not permitted.'], veto: true));

  // PILOT and RELAY never decide.
  ops.add(const Opinion(Specialist.bot, Stance.abstain, 0, ['Will not execute. Production bots are untouched.']));
  ops.add(const Opinion(Specialist.telegram, Stance.abstain, 0, ['Announces only verified PAPER entries; none from a debate.']));

  // Rebuttals: each side answers the other's most confident case, once.
  Opinion? top(bool Function(Opinion) f) {
    final l = ops.where(f).toList()..sort((a, b) => b.confidence.compareTo(a.confidence));
    return l.isEmpty ? null : l.first;
  }
  final pro = top((o) => o.stance == Stance.bull || o.stance == Stance.bear);
  final con = top((o) => o.stance == Stance.noTrade || (pro != null && (o.stance == Stance.bull || o.stance == Stance.bear) && o.stance != pro.stance));
  final risk = ops.firstWhere((o) => o.agent == Specialist.risk);
  final rebuttals = <Rebuttal>[
    if (pro != null && con != null) ...[
      Rebuttal(con.agent, pro.agent, con.reasons.first),
      Rebuttal(pro.agent, con.agent, pro.reasons.first),
    ] else if (pro != null) ...[
      // Unanimous: SENTINEL still challenges with its own facts, once.
      Rebuttal(Specialist.risk, pro.agent, 'Challenge: ${risk.reasons.first} Is the edge worth this risk?'),
      Rebuttal(pro.agent, Specialist.risk, 'Response: ${pro.reasons.first}'),
    ],
  ];

  // Neutral arbiter.
  final arbiter = <String>[];
  final vetoes = ops.where((o) => o.veto).toList();
  String decision;
  if (vetoes.isNotEmpty) {
    decision = 'NO TRADE';
    arbiter.add('Veto by ${vetoes.map((v) => v.agent.code).join(', ')}: ${vetoes.first.reasons.first}');
  } else if (ind == null) {
    decision = 'NO TRADE';
    arbiter.add('No indicator view: a direction cannot be judged from the setup alone.');
  } else {
    int score(Stance s) => ops.where((o) => o.stance == s).fold(0, (a, o) => a + o.confidence);
    final bull = score(Stance.bull), bear = score(Stance.bear), no = score(Stance.noTrade);
    arbiter.add('Weighted support: bullish $bull, bearish $bear, no-trade $no.');
    final best = bull >= bear ? Stance.bull : Stance.bear;
    final lead = (bull - bear).abs();
    if (best != wanted) {
      decision = 'NO TRADE';
      arbiter.add('The weight of evidence opposes the proposed ${wantBull ? 'CE' : 'PE'} direction.');
    } else if (lead < 60 || no >= (best == Stance.bull ? bull : bear)) {
      decision = 'NO TRADE';
      arbiter.add('No clear majority over the no-trade case.');
    } else {
      decision = best == Stance.bull ? 'PAPER CANDIDATE: BULLISH (CE)' : 'PAPER CANDIDATE: BEARISH (PE)';
      arbiter.add('Clear lead of $lead with no veto. Review in PAPER only.');
    }
  }
  final agreed = decision == 'NO TRADE' ? {Stance.noTrade} : {decision.contains('BULL') ? Stance.bull : Stance.bear};
  final dissent = ops.where((o) => o.stance != Stance.abstain && !agreed.contains(o.stance)).toList();
  return CouncilVerdict(decision: decision, opinions: ops, rebuttals: rebuttals, dissent: dissent, arbiter: arbiter);
}
