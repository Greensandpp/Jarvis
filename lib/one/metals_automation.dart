import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'brief_location.dart';
import 'metals_brief.dart';

const metalsChannel = MethodChannel('greensoil/metals_schedule');
const metalsSourceKey = 'one_metals_authorized_source_v1';
const metalsFallbackKey = 'one_metals_fallback_source_v1';
const metalsLiveKey = 'one_metals_live_snapshot_v1';
const metalsAlertsKey = 'one_metals_alerts_opt_in';
const metalsVoiceKey = 'one_metals_alert_voice';

String scopedMetalsKey(String key, String scope) => '$key.$scope';

Uri authorizedMetalsEndpoint(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty ||
      uri.host.length > 253 ||
      !RegExp(
        r'^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*$',
      ).hasMatch(uri.host) ||
      [
        'local',
        'localhost',
        'internal',
        'test',
        'invalid',
      ].contains(uri.host.split('.').last) ||
      uri.path.isEmpty) {
    throw const FormatException(
      'Enter an authorized HTTPS endpoint without credentials, query parameters or redirects.',
    );
  }
  return uri;
}

class MetalsFeed {
  const MetalsFeed(this.endpoint);
  final Uri endpoint;

  Future<({String raw, MetalsEvidence evidence})> fetch({
    http.Client? client,
    required String scope,
  }) async {
    // Scope the request to the exact owner-approved, credential-free endpoint.
    final httpClient = client ?? http.Client();
    try {
      return await (() async {
        final request = http.Request('GET', endpoint)
          ..followRedirects = false
          ..headers['Accept'] = 'application/json'
          ..headers['Cache-Control'] = 'no-cache';
        final response = await httpClient.send(request);
        if (response.statusCode != 200 ||
            response.headers['content-type']
                    ?.split(';')
                    .first
                    .trim()
                    .toLowerCase() !=
                'application/json') {
          throw const FormatException(
            'The source did not return an authorized JSON snapshot.',
          );
        }
        const maxBytes = 100000;
        if ((response.contentLength ?? 0) > maxBytes) {
          throw const FormatException(
            'The source snapshot exceeded the size limit.',
          );
        }
        final bytes = <int>[];
        await for (final part in response.stream) {
          if (bytes.length + part.length > maxBytes) {
            throw const FormatException(
              'The source snapshot exceeded the size limit.',
            );
          }
          bytes.addAll(part);
        }
        final raw = utf8.decode(bytes);
        final evidence = MetalsEvidence.decode(raw);
        if (evidence.market.scope != scope) {
          throw const FormatException(
            'The evidence market did not match the selected city.',
          );
        }
        if (evidence.source.origin != endpoint.origin) {
          throw const FormatException(
            'The retail publisher URL did not match the approved origin.',
          );
        }
        return (raw: raw, evidence: evidence);
      })().timeout(const Duration(seconds: 14));
    } finally {
      if (client == null) httpClient.close();
    }
  }
}

typedef FeedPacket = ({String raw, MetalsEvidence evidence});
typedef FeedReview = ({FeedPacket? packet, String status});

/// Comparable observations stay within the same local retail market. A second
/// configured source must corroborate the current session to enable alerts.
FeedReview verifyMetalsSources(
  FeedPacket? primary,
  FeedPacket? fallback, {
  required bool dual,
  required DateTime now,
}) {
  RetailMetalsQuote? current(FeedPacket packet, Metal metal) {
    final quote = packet.evidence.week(now, metal: metal).first.quote;
    return packet.evidence.isFresh(now, quote) ? quote : null;
  }

  bool complete(FeedPacket? packet) =>
      packet != null &&
      Metal.values.every((metal) {
        final q = current(packet, metal);
        return q != null &&
            (metal == Metal.gold
                ? q.gold22 != null && q.gold24 != null
                : q.silver != null);
      });

  if (!dual) {
    return (
      packet: primary,
      status: primary == null ? 'SOURCE_UNAVAILABLE' : 'SINGLE_SOURCE',
    );
  }
  if (!complete(primary) || !complete(fallback)) {
    return (
      packet: complete(primary)
          ? primary
          : (complete(fallback) ? fallback : primary ?? fallback),
      status: 'UNCONFIRMED_FALLBACK',
    );
  }
  final p = primary!;
  final f = fallback!;
  if (p.evidence.market.scope != f.evidence.market.scope ||
      p.evidence.source.host == f.evidence.source.host) {
    return (packet: p, status: 'UNCONFIRMED_FALLBACK');
  }
  for (final metal in Metal.values) {
    final x = current(p, metal)!;
    final y = current(f, metal)!;
    if (x.at.difference(y.at).abs() > const Duration(hours: 2)) {
      return (packet: p, status: 'UNCONFIRMED_FALLBACK');
    }
    // Conservative QA disagreement limits. Corroboration is a data gate,
    // not a directional score or proof that feeds have independent ownership.
    final pairs = metal == Metal.gold
        ? [(x.gold22!, y.gold22!), (x.gold24!, y.gold24!)]
        : [(x.silver!, y.silver!)];
    final threshold = metal == Metal.gold ? .01 : .02;
    if (pairs.any(
      (pair) =>
          (pair.$1 - pair.$2).abs() / ((pair.$1 + pair.$2) / 2) > threshold,
    )) {
      return (packet: p, status: 'RETAIL_CONFLICT');
    }
  }
  return (packet: p, status: 'CORROBORATED');
}

bool signalEligible(String status) =>
    status == 'SINGLE_SOURCE' || status == 'CORROBORATED';

Future<FeedReview> fetchMetalsSources(
  String? primary,
  String? fallback,
  String scope,
) async {
  if (primary == null && fallback == null)
    return (packet: null, status: 'SOURCE_NOT_CONFIGURED');
  Future<FeedPacket?> fetch(String? value) async {
    if (value == null) return null;
    try {
      return await MetalsFeed(
        authorizedMetalsEndpoint(value),
      ).fetch(scope: scope);
    } catch (_) {
      return null;
    }
  }

  final results = await Future.wait([
    fetch(primary ?? fallback),
    fetch(primary == null ? null : fallback),
  ]);
  return verifyMetalsSources(
    results[0],
    results[1],
    dual: primary != null && fallback != null,
    now: DateTime.now(),
  );
}

Map<String, Object?> _cachePacket(
  String? primary,
  String? fallback,
  FeedReview review,
) => {
  'endpoint': primary,
  'fallback': fallback,
  'payload': review.packet?.raw,
  'status': review.status,
  'checkedAt': DateTime.now().toUtc().toIso8601String(),
};

Future<({MetalsEvidence? data, bool feedFailed, String status})>
refreshMetalsSource(String scope) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  String? source(String key) => prefs.getString(scopedMetalsKey(key, scope));
  final primary = source(metalsSourceKey);
  final fallback = source(metalsFallbackKey);
  final review = await fetchMetalsSources(primary, fallback, scope);
  await prefs.reload();
  if (BriefLocation.read(prefs).currentAt(DateTime.now())?.scope != scope ||
      primary != source(metalsSourceKey) ||
      fallback != source(metalsFallbackKey)) {
    return (data: null, feedFailed: true, status: 'SOURCE_CHANGED');
  }
  // Keep the previously verified packet as historical when every source fails.
  final old = _readCache(prefs, scope, primary, fallback);
  final entry = _cachePacket(primary, fallback, review);
  if (review.packet == null && old != null) entry['payload'] = old['payload'];
  if (!await prefs.setString(
    scopedMetalsKey(metalsLiveKey, scope),
    jsonEncode(entry),
  )) {
    return (data: null, feedFailed: true, status: 'SAVE_FAILED');
  }
  return (
    data: review.packet?.evidence,
    feedFailed: !signalEligible(review.status),
    status: review.status,
  );
}

Map<String, dynamic>? _readCache(
  SharedPreferences prefs,
  String scope,
  String? primary,
  String? fallback,
) {
  if (primary == null && fallback == null) return null;
  try {
    final raw = prefs.getString(scopedMetalsKey(metalsLiveKey, scope));
    if (raw == null) return null;
    final packet = jsonDecode(raw) as Map<String, dynamic>;
    return packet['endpoint'] == primary && packet['fallback'] == fallback
        ? packet
        : null;
  } catch (_) {
    return null;
  }
}

Future<MetalsEvidence?> cachedAuthorizedMetals({
  required String scope,
  bool includeFailedSource = false,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  String? source(String key) => prefs.getString(scopedMetalsKey(key, scope));
  final primary = source(metalsSourceKey);
  final fallback = source(metalsFallbackKey);
  final packet = _readCache(prefs, scope, primary, fallback);
  final status =
      packet?['status'] as String? ??
      (fallback == null ? 'SINGLE_SOURCE' : 'UNCONFIRMED_FALLBACK');
  if (!includeFailedSource && !signalEligible(status)) return null;
  try {
    final evidence = MetalsEvidence.decode(packet?['payload'] as String);
    final origins = [
      for (final url in [primary, fallback])
        if (url != null) authorizedMetalsEndpoint(url).origin,
    ];
    return evidence.market.scope == scope &&
            origins.contains(evidence.source.origin)
        ? evidence
        : null;
  } catch (_) {
    return null;
  }
}

String spokenMetalsSignal(MetalSignal signal, bool tamil) => !tamil
    ? signal.label
    : switch (signal) {
        MetalSignal.buy => 'வாங்கும் சமிக்ஞை',
        MetalSignal.smallBuy => 'சிறிய அளவில் வாங்கும் சமிக்ஞை',
        MetalSignal.wait => 'காத்திருக்கவும்',
        MetalSignal.hold => 'வைத்திருக்கவும்',
        MetalSignal.sellPressure => 'விற்பனை அழுத்தம்',
        MetalSignal.strongSellPressure => 'அதிக விற்பனை அழுத்தம்',
      };

List<Map<String, Object>> metalsAlertPayload(
  MetalsEvidence? data,
  DateTime now,
  String language,
) {
  final tamil = language == 'ta-IN';
  return [
    for (final metal in Metal.values)
      () {
        final decision = data?.decision(metal, now);
        final signal = decision?.signal ?? MetalSignal.wait;
        final material =
            data?.isFresh(now, data.week(now, metal: metal).first.quote) ==
                true &&
            decision != null &&
            !decision.reason.startsWith('DATA UNAVAILABLE');
        final name = tamil
            ? (metal == Metal.gold ? 'தங்கம்' : 'வெள்ளி')
            : (metal == Metal.gold ? 'Gold' : 'Silver');
        return <String, Object>{
          'metal': metal.name,
          'signal': signal.name,
          'actionable': material,
          'message': material
              ? '$name · ${spokenMetalsSignal(signal, tamil)}'
              : '$name · ${tamil ? 'காத்திருக்கவும். புதிய தரவு கிடைக்கவில்லை' : 'WAIT · fresh evidence unavailable'}',
        };
      }(),
  ];
}

Future<Map<String, dynamic>?> dispatchMetalsAlerts(
  MetalsEvidence? data, {
  required bool background,
  required String scope,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  if (prefs.getBool(metalsAlertsKey) != true ||
      BriefLocation.read(prefs).currentAt(DateTime.now())?.scope != scope ||
      (data != null && data.market.scope != scope))
    return null;
  final voice = prefs.getString(metalsVoiceKey);
  final language = (voice == 'ta-IN' || voice == 'en-IN') ? voice! : 'off';
  return metalsChannel.invokeMapMethod<String, dynamic>('publish', {
    'signals': metalsAlertPayload(data, DateTime.now(), language),
    'language': language,
    'background': background,
    'scope': scope,
  });
}

Future<void> runScheduledMetalsReview() async {
  var outcome = 'FAILED';
  try {
    final settings = await metalsChannel.invokeMapMethod<String, dynamic>(
      'feedSettings',
    );
    final scope = settings?['scope'] as String?;
    if (scope == null) {
      outcome = 'LOCATION_UNAVAILABLE';
      return;
    }
    final source = settings?['source'] as String?;
    final fallback = settings?['fallback'] as String?;
    if (source == null && fallback == null) {
      outcome = 'SOURCE_NOT_CONFIGURED';
      return;
    }
    final review = await fetchMetalsSources(source, fallback, scope);
    final accepted = await metalsChannel.invokeMethod<bool>('saveFeedResult', {
      'source': source,
      'scope': scope,
      'fallback': fallback,
      'payload': review.packet?.raw,
      'status': review.status,
    });
    if (accepted != true) {
      outcome = 'SOURCE_CHANGED_OR_SAVE_FAILED';
      return;
    }
    outcome = review.status;
    final data = signalEligible(review.status) ? review.packet?.evidence : null;
    if (settings?['alerts'] == true) {
      final voice = settings?['language'];
      final language = voice == 'ta-IN' || voice == 'en-IN'
          ? voice as String
          : 'off';
      await metalsChannel.invokeMethod<void>('publish', {
        'signals': metalsAlertPayload(data, DateTime.now(), language),
        'language': language,
        'source': source,
        'scope': scope,
        'fallback': fallback,
      });
    }
  } catch (_) {
    outcome = 'FAILED';
  } finally {
    await metalsChannel.invokeMethod<void>('finished', {'outcome': outcome});
  }
}
