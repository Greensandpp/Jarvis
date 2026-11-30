import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

const briefLocationKey = 'one_brief_location_v1';
const briefLocationChannel = MethodChannel('greensoil/brief_location');

class BriefMarket {
  BriefMarket(String city, String state, String country, {String? district})
    : city = _field(city),
      state = _field(state),
      country = country.trim().toUpperCase(),
      district = district == null || district.trim().isEmpty
          ? null
          : _field(district) {
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(this.country)) {
      throw const FormatException('Use a two-letter country code, such as IN.');
    }
  }

  final String city, state, country;
  final String? district;
  static String _field(String value) {
    final clean = value.trim().replaceAll(RegExp(r' +'), ' ');
    if (clean.isEmpty ||
        clean.length > 80 ||
        RegExp(r'[\x00-\x1f\x7f|]').hasMatch(clean)) {
      throw const FormatException('Enter a valid city, district and state.');
    }
    return clean;
  }

  String get scope => '${city.toLowerCase()}|${state.toLowerCase()}|$country';
  String get label => [
    city,
    if (district != null && district != city) district!,
    state,
    country,
  ].join(', ');
  String get locality => '$city, $state, $country';
  String? get zone => country == 'IN' ? 'Asia/Kolkata' : null;

  factory BriefMarket.fromMap(Map value) => BriefMarket(
    value['city'] as String,
    value['state'] as String,
    value['country'] as String,
    district: value['district'] as String?,
  );

  Map<String, Object?> toMap() => {
    'city': city,
    'district': district,
    'state': state,
    'country': country,
    'scope': scope,
  };
}

class BriefLocation {
  const BriefLocation({
    this.manual = false,
    this.auto = false,
    this.market,
    this.detectedAt,
    this.status = 'UNSET',
  });

  final bool manual, auto;
  final BriefMarket? market;
  final DateTime? detectedAt;
  final String status;
  static const maxAge = Duration(hours: 12);

  BriefMarket? currentAt(DateTime now) {
    if (manual) return market;
    final at = detectedAt;
    if (!auto ||
        status != 'VERIFIED' ||
        at == null ||
        at.isAfter(now) ||
        now.difference(at) >= maxAge)
      return null;
    return market;
  }

  static BriefLocation read(SharedPreferences prefs) {
    try {
      final value =
          jsonDecode(prefs.getString(briefLocationKey) ?? '{}') as Map;
      return BriefLocation(
        manual: value['mode'] == 'manual',
        auto: value['mode'] == 'auto',
        market: value['market'] is Map
            ? BriefMarket.fromMap(value['market'] as Map)
            : null,
        detectedAt: DateTime.tryParse(value['detectedAt'] as String? ?? ''),
        status: value['status'] as String? ?? 'UNSET',
      );
    } catch (_) {
      return const BriefLocation();
    }
  }
}

class BriefLocationService {
  BriefLocationService({
    Future<Map?> Function(bool request)? detect,
    DateTime Function()? clock,
  }) : _detect = detect ?? _nativeDetect,
       _clock = clock ?? DateTime.now,
       _checkPermission = detect == null;

  static final instance = BriefLocationService();
  final Future<Map?> Function(bool request) _detect;
  final DateTime Function() _clock;
  final bool _checkPermission;
  Future<BriefLocation>? _pending;
  DateTime? _lastAutomaticAttempt;

  Future<BriefLocation> read() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final stored = BriefLocation.read(prefs);
    if (stored.auto && stored.status == 'VERIFIED' && _checkPermission) {
      try {
        if (await Permission.locationWhenInUse.isGranted) return stored;
      } catch (_) {
        // Cached automatic fixes cannot be used if permission cannot be checked.
      }
      return BriefLocation(
        auto: true,
        market: stored.market,
        detectedAt: stored.detectedAt,
        status: 'PERMISSION_DENIED',
      );
    }
    return stored;
  }

  Future<void> setManual(BriefMarket market) async {
    await _pending;
    await _save(BriefLocation(manual: true, market: market, status: 'MANUAL'));
  }

  Future<void> clear() async {
    await _pending;
    await _save(const BriefLocation());
  }

  Future<BriefLocation> refresh({
    bool enable = false,
    bool force = false,
  }) async {
    if (_pending case final pending?) {
      if (!enable && !force) return pending;
      await pending;
      return refresh(enable: enable, force: force);
    }
    final future = _refresh(enable: enable, force: force);
    _pending = future;
    try {
      return await future;
    } finally {
      _pending = null;
    }
  }

  Future<BriefLocation> _refresh({
    required bool enable,
    required bool force,
  }) async {
    final old = await read();
    if (!old.auto && !enable) return old;
    final lastAttempt = _lastAutomaticAttempt;
    if (!enable &&
        !force &&
        lastAttempt != null &&
        _clock().difference(lastAttempt) < const Duration(minutes: 15))
      return old;
    _lastAutomaticAttempt = _clock();
    BriefLocation next;
    try {
      final result = await _detect(enable);
      if (result?['status'] != 'VERIFIED') {
        next = BriefLocation(
          auto: true,
          market: old.auto ? old.market : null,
          detectedAt: old.auto ? old.detectedAt : null,
          status: result?['status'] as String? ?? 'UNAVAILABLE',
        );
      } else {
        next = BriefLocation(
          auto: true,
          market: BriefMarket.fromMap(result!),
          detectedAt: _clock().toUtc(),
          status: 'VERIFIED',
        );
      }
    } catch (_) {
      next = BriefLocation(
        auto: true,
        market: old.auto ? old.market : null,
        detectedAt: old.auto ? old.detectedAt : null,
        status: 'UNAVAILABLE',
      );
    }
    await _save(next);
    return next;
  }

  Future<void> _save(BriefLocation location) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      briefLocationKey,
      jsonEncode({
        'mode': location.manual
            ? 'manual'
            : location.auto
            ? 'auto'
            : 'unset',
        'market': location.market?.toMap(),
        'detectedAt': location.detectedAt?.toIso8601String(),
        'status': location.status,
      }),
    );
    if (!saved) throw StateError('Could not save the Daily Brief location.');
  }

  static Future<Map?> _nativeDetect(bool request) async {
    var permission = await Permission.locationWhenInUse.status;
    if (request && !permission.isGranted) {
      permission = await Permission.locationWhenInUse.request();
    }
    if (!permission.isGranted) return {'status': 'PERMISSION_DENIED'};
    return briefLocationChannel.invokeMapMethod<String, dynamic>('detect');
  }
}
