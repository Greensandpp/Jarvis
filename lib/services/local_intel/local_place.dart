import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A resolved place. There is no built-in default city: until the owner
/// allows approximate location or picks a city, [LocalPlaceService.current]
/// is null and every card says so.
class LocalPlace {
  const LocalPlace({
    required this.city,
    this.district,
    this.state,
    this.country,
    required this.lat,
    required this.lon,
    required this.source,
    required this.updatedAt,
  });

  final String city;
  final String? district;
  final String? state;
  final String? country;
  final double lat;
  final double lon;

  /// device (approximate location + on-device geocoder) or manual.
  final String source;
  final DateTime updatedAt;

  String get label => [city, if (district != null && district != city) district, state]
      .whereType<String>()
      .where((s) => s.trim().isNotEmpty)
      .join(', ');

  Map<String, dynamic> toJson() => {
        'city': city, 'district': district, 'state': state, 'country': country,
        'lat': lat, 'lon': lon, 'source': source, 'updatedAt': updatedAt.toIso8601String(),
      };

  static LocalPlace? fromJson(Object? j) {
    if (j is! Map) return null;
    final lat = j['lat'], lon = j['lon'], city = j['city'];
    if (lat is! num || lon is! num || city is! String || city.trim().isEmpty) return null;
    return LocalPlace(
      city: city, district: j['district'] as String?, state: j['state'] as String?,
      country: j['country'] as String?, lat: lat.toDouble(), lon: lon.toDouble(),
      source: j['source'] == 'manual' ? 'manual' : 'device',
      updatedAt: DateTime.tryParse('${j['updatedAt']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Outcome of a location request, written for the owner.
class PlaceResult {
  const PlaceResult(this.place, this.message);
  final LocalPlace? place;
  final String message;
}

class LocalPlaceService {
  LocalPlaceService({http.Client? client, MethodChannel? channel})
      : _client = client ?? http.Client(),
        _channel = channel ?? const MethodChannel('greensoil/location');

  static final instance = LocalPlaceService();
  static const _key = 'local_intel_place_v1';
  static const _manualKey = 'local_intel_place_manual_v1';

  final http.Client _client;
  final MethodChannel _channel;

  /// The cached place (device or manual). Manual always wins while set.
  Future<LocalPlace?> current() async {
    final p = await SharedPreferences.getInstance();
    return LocalPlace.fromJson(_decode(p.getString(_key)));
  }

  Future<bool> isManual() async => (await SharedPreferences.getInstance()).getBool(_manualKey) == true;

  static Object? _decode(String? s) {
    if (s == null) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(LocalPlace place, {required bool manual}) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(place.toJson()));
    await p.setBool(_manualKey, manual);
  }

  /// Clears a manual city so the next detection uses the device again.
  Future<void> useDevice() async => (await SharedPreferences.getInstance()).setBool(_manualKey, false);

  /// Owner tapped "Detect my location". Asks for approximate location only.
  Future<PlaceResult> detect({String language = 'en'}) async {
    final status = await Permission.locationWhenInUse.request();
    if (!status.isGranted) {
      return PlaceResult(await current(),
          'Location was not allowed. Pick your city by name instead; nothing else needs location.');
    }
    Map<Object?, Object?>? fix;
    try {
      fix = await _channel.invokeMapMethod<Object?, Object?>('current');
    } on PlatformException catch (e) {
      final cached = await current();
      final why = switch (e.code) {
        'disabled' => 'Location is switched off on the phone.',
        'unavailable' => 'The phone has no location fix yet. Try again outdoors or pick your city.',
        _ => 'The phone could not provide a location.',
      };
      return PlaceResult(cached, cached == null ? why : '$why Showing your last saved place.');
    }
    final lat = (fix?['lat'] as num?)?.toDouble(), lon = (fix?['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) return PlaceResult(await current(), 'No location was returned.');
    Map<Object?, Object?>? names;
    try {
      names = await _channel.invokeMapMethod<Object?, Object?>('reverse', {'lat': lat, 'lon': lon, 'lang': language});
    } catch (_) {}
    final city = (names?['city'] as String?)?.trim();
    if (city == null || city.isEmpty) {
      return PlaceResult(await current(),
          'Location found, but the phone could not name the city offline. Pick your city by name.');
    }
    final place = LocalPlace(
      city: city, district: names?['district'] as String?, state: names?['state'] as String?,
      country: names?['country'] as String?, lat: lat, lon: lon, source: 'device', updatedAt: DateTime.now(),
    );
    await _save(place, manual: false);
    return PlaceResult(place, 'Location set to ${place.label}.');
  }

  /// Searches cities by name (Open-Meteo geocoding, free, no key).
  Future<List<LocalPlace>> search(String name, {String language = 'en'}) async {
    final q = name.trim();
    if (q.length < 2) return const [];
    final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search',
        {'name': q, 'count': '8', 'language': language == 'ta' ? 'ta' : 'en', 'format': 'json'});
    final res = await _client.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw StateError('City search is unavailable right now.');
    return parseSearch(res.body);
  }

  static List<LocalPlace> parseSearch(String body) {
    final j = jsonDecode(body);
    final list = j is Map ? j['results'] : null;
    if (list is! List) return const [];
    return [
      for (final r in list)
        if (r is Map && r['latitude'] is num && r['longitude'] is num && r['name'] is String)
          LocalPlace(
            city: r['name'] as String,
            district: r['admin2'] as String?,
            state: r['admin1'] as String?,
            country: r['country'] as String?,
            lat: (r['latitude'] as num).toDouble(),
            lon: (r['longitude'] as num).toDouble(),
            source: 'manual',
            updatedAt: DateTime.now(),
          ),
    ];
  }

  Future<void> chooseManual(LocalPlace place) => _save(
      LocalPlace(city: place.city, district: place.district, state: place.state, country: place.country,
          lat: place.lat, lon: place.lon, source: 'manual', updatedAt: DateTime.now()),
      manual: true);
}
