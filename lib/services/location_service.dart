import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress, SocketException;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../core/app_log.dart';

enum LocationFailure { denied, deniedForever, serviceOff, timeout, failed }

class LocationException implements Exception {
  const LocationException(this.failure);
  final LocationFailure failure;
}

class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    this.timestamp,
  });
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime? timestamp;
}

class NearbyPlace {
  const NearbyPlace({
    required this.name,
    required this.distanceMeters,
    this.category,
  });

  final String name;
  final double distanceMeters;
  final String? category;
}

class LocationDetails {
  const LocationDetails({
    required this.isOnline,
    this.street,
    this.buildingOrPlace,
    this.nearbyPlaces = const [],
    this.village,
    this.district,
    this.city,
    this.province,
    this.fallbackLabel,
  });

  final bool isOnline;
  final String? street;
  final String? buildingOrPlace;
  final List<NearbyPlace> nearbyPlaces;
  final String? village;
  final String? district;
  final String? city;
  final String? province;
  final String? fallbackLabel;

  bool get hasAddressData =>
      (street?.isNotEmpty ?? false) ||
      (buildingOrPlace?.isNotEmpty ?? false) ||
      (village?.isNotEmpty ?? false) ||
      (district?.isNotEmpty ?? false) ||
      (city?.isNotEmpty ?? false) ||
      (province?.isNotEmpty ?? false) ||
      (fallbackLabel?.isNotEmpty ?? false);
}

abstract class LocationProvider {
  Future<LocationFix> currentFix();

  /// Nama tempat ringkas (mis. untuk konteks cuaca), atau null bila offline /
  /// tidak dapat ditentukan.
  Future<String?> placeName(LocationFix fix);

  /// Detail lokasi sesuai kondisi koneksi internet (online: alamat rinci +
  /// maks. 3 tempat terdekat; offline: tanpa permintaan jaringan).
  Future<LocationDetails> describe(LocationFix fix);
}

class DeviceLocationService implements LocationProvider {
  DeviceLocationService({
    http.Client Function()? clientFactory,
    Future<bool> Function()? onlineChecker,
    Future<LocationFix> Function()? positionReader,
    Future<List<Placemark>> Function(double lat, double lon)? deviceGeocoder,
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _onlineChecker = onlineChecker ?? _defaultOnlineCheck,
       _positionReader = positionReader ?? _readDevicePosition,
       _deviceGeocoder = deviceGeocoder ?? placemarkFromCoordinates;

  final http.Client Function() _clientFactory;
  final Future<bool> Function() _onlineChecker;
  final Future<LocationFix> Function() _positionReader;
  final Future<List<Placemark>> Function(double lat, double lon) _deviceGeocoder;

  static const Duration _lookupTimeout = Duration(seconds: 2);
  static const Duration _httpTimeout = Duration(seconds: 5);
  static const int _maxNearbyPlaces = 3;
  static const double _searchRadiusMeters = 250;
  static const String _userAgent =
      'LENTERA-VoiceAssistant/1.0 (Flutter; accessibility)';

  static const _venueCategories = {
    'amenity',
    'building',
    'shop',
    'tourism',
    'office',
    'leisure',
    'healthcare',
    'historic',
    'railway',
    'aeroway',
  };

  static final _plusCode = RegExp(r'^[23456789CFGHJMPQRVWX]{4,}\+');

  static Future<bool> _defaultOnlineCheck() async {
    try {
      final result = await InternetAddress.lookup(
        'nominatim.openstreetmap.org',
      ).timeout(_lookupTimeout);
      return result.any((addr) => addr.rawAddress.isNotEmpty);
    } catch (_) {
      return false;
    }
  }

  static Future<LocationFix> _readDevicePosition() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(LocationFailure.deniedForever);
    }
    if (permission == LocationPermission.denied) {
      throw const LocationException(LocationFailure.denied);
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(LocationFailure.serviceOff);
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );
    return LocationFix(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracyMeters: p.accuracy,
      timestamp: p.timestamp,
    );
  }

  @override
  Future<LocationFix> currentFix() async {
    try {
      return await _positionReader();
    } on LocationException {
      rethrow;
    } on LocationServiceDisabledException {
      throw const LocationException(LocationFailure.serviceOff);
    } on PermissionDeniedException {
      throw const LocationException(LocationFailure.denied);
    } on TimeoutException {
      throw const LocationException(LocationFailure.timeout);
    } catch (e) {
      AppLog.d('Location', 'gagal: ${e.runtimeType}');
      throw const LocationException(LocationFailure.failed);
    }
  }

  @override
  Future<String?> placeName(LocationFix fix) async {
    if (!await _onlineChecker()) return null;

    final details = await _fetchOnlineDetails(fix);
    if (details.hasAddressData) {
      final parts = <String>[];
      for (final s in [
        details.village,
        details.district,
        details.city,
        details.province,
      ]) {
        final v = s?.trim() ?? '';
        if (v.isNotEmpty && !parts.contains(v)) parts.add(v);
      }
      if (parts.isNotEmpty) return parts.join(', ');
      if (details.street != null) return details.street;
      if (details.buildingOrPlace != null) return details.buildingOrPlace;
      return details.fallbackLabel;
    }
    return null;
  }

  @override
  Future<LocationDetails> describe(LocationFix fix) async {
    final online = await _onlineChecker();
    if (!online) {
      return const LocationDetails(isOnline: false);
    }
    return _fetchOnlineDetails(fix);
  }

  Future<LocationDetails> _fetchOnlineDetails(LocationFix fix) async {
    final client = _clientFactory();
    try {
      final results = await Future.wait<Object?>([
        _reverseNominatim(client, fix),
        _fetchNearbyOverpass(client, fix),
      ]);
      final nominatim = results[0] as LocationDetails?;
      final nearbyRaw = results[1] as List<NearbyPlace>;

      var base = nominatim;
      if (base == null || !base.hasAddressData) {
        final fallback = await _reverseDeviceGeocoder(fix);
        if (fallback != null && fallback.hasAddressData) {
          base = fallback;
        }
      } else if (!_hasAdministrativeParts(base)) {
        // Lengkapi field wilayah jika Nominatim hanya mengembalikan sebagian.
        final fallback = await _reverseDeviceGeocoder(fix);
        if (fallback != null) {
          base = _mergeDetails(base, fallback);
        }
      }

      if (base == null || !base.hasAddressData) {
        if (nearbyRaw.isEmpty) {
          // Layanan online tidak dapat dijangkau/gagal: otomatis fallback ke offline.
          return const LocationDetails(isOnline: false);
        }
        base = const LocationDetails(isOnline: true);
      }

      final filteredNearby = _filterAndLimitNearby(
        nearbyRaw,
        currentBuilding: base.buildingOrPlace,
        currentStreet: base.street,
      );

      return LocationDetails(
        isOnline: true,
        street: base.street,
        buildingOrPlace: base.buildingOrPlace,
        nearbyPlaces: filteredNearby,
        village: base.village,
        district: base.district,
        city: base.city,
        province: base.province,
        fallbackLabel: base.fallbackLabel,
      );
    } finally {
      client.close();
    }
  }

  bool _hasAdministrativeParts(LocationDetails d) =>
      (d.village?.isNotEmpty ?? false) &&
      (d.district?.isNotEmpty ?? false) &&
      (d.city?.isNotEmpty ?? false) &&
      (d.province?.isNotEmpty ?? false);

  LocationDetails _mergeDetails(LocationDetails primary, LocationDetails fb) {
    return LocationDetails(
      isOnline: true,
      street: primary.street ?? fb.street,
      buildingOrPlace: primary.buildingOrPlace ?? fb.buildingOrPlace,
      village: primary.village ?? fb.village,
      district: primary.district ?? fb.district,
      city: primary.city ?? fb.city,
      province: primary.province ?? fb.province,
      fallbackLabel: primary.fallbackLabel ?? fb.fallbackLabel,
    );
  }

  Future<LocationDetails?> _reverseNominatim(
    http.Client client,
    LocationFix fix,
  ) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': fix.latitude.toStringAsFixed(6),
      'lon': fix.longitude.toStringAsFixed(6),
      'addressdetails': '1',
      'namedetails': '1',
      'zoom': '18',
      'accept-language': 'id',
    });

    try {
      final res = await client
          .get(
            uri,
            headers: const {
              'User-Agent': _userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(_httpTimeout);
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      return parseNominatimResponse(decoded);
    } on TimeoutException {
      return null;
    } on SocketException {
      return null;
    } on http.ClientException {
      return null;
    } catch (e) {
      AppLog.d('Location', 'nominatim gagal: ${e.runtimeType}');
      return null;
    }
  }

  @visibleForTesting
  static LocationDetails? parseNominatimResponse(Map<String, dynamic> json) {
    final rawAddr = json['address'];
    final addr = rawAddr is Map<String, dynamic> ? rawAddr : const <String, dynamic>{};

    String? pick(List<String> keys) {
      for (final k in keys) {
        final v = addr[k]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
      return null;
    }

    final street = pick(['road', 'pedestrian', 'footway', 'residential', 'path']);
    final village = pick([
      'village',
      'suburb',
      'quarter',
      'neighbourhood',
      'hamlet',
    ]);
    final district = pick([
      'city_district',
      'district',
      'subdistrict',
      'municipality',
    ]);
    final city = pick(['city', 'town', 'county', 'regency', 'state_district']);
    final province = pick(['state', 'province']);

    var building = pick([
      'amenity',
      'building',
      'shop',
      'tourism',
      'office',
      'leisure',
      'public_building',
      'healthcare',
    ]);

    if (building == null) {
      final topName = json['name']?.toString().trim() ?? '';
      final category = json['category']?.toString().trim().toLowerCase() ?? '';
      if (topName.isNotEmpty &&
          _venueCategories.contains(category) &&
          !_sameText(topName, street) &&
          !_sameText(topName, village) &&
          !_sameText(topName, district) &&
          !_sameText(topName, city) &&
          !_sameText(topName, province)) {
        building = topName;
      }
    }

    return LocationDetails(
      isOnline: true,
      street: street,
      buildingOrPlace: building,
      village: village,
      district: district,
      city: city,
      province: province,
    );
  }

  Future<List<NearbyPlace>> _fetchNearbyOverpass(
    http.Client client,
    LocationFix fix,
  ) async {
    final lat = fix.latitude.toStringAsFixed(6);
    final lon = fix.longitude.toStringAsFixed(6);
    final r = _searchRadiusMeters.round();
    final query = '[out:json][timeout:4];('
        'nwr(around:$r,$lat,$lon)["name"]["amenity"];'
        'nwr(around:$r,$lat,$lon)["name"]["building"];'
        'nwr(around:$r,$lat,$lon)["name"]["shop"];'
        'nwr(around:$r,$lat,$lon)["name"]["tourism"];'
        'nwr(around:$r,$lat,$lon)["name"]["office"];'
        'nwr(around:$r,$lat,$lon)["name"]["leisure"];'
        'nwr(around:$r,$lat,$lon)["name"]["healthcare"];'
        ');out center 25;';

    try {
      final res = await client
          .post(
            Uri.https('overpass-api.de', '/api/interpreter'),
            headers: const {
              'User-Agent': _userAgent,
              'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
              'Accept': 'application/json',
            },
            body: {'data': query},
          )
          .timeout(_httpTimeout);
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) return const [];
      return parseOverpassElements(decoded, fix);
    } on TimeoutException {
      return const [];
    } on SocketException {
      return const [];
    } on http.ClientException {
      return const [];
    } catch (e) {
      AppLog.d('Location', 'overpass gagal: ${e.runtimeType}');
      return const [];
    }
  }

  @visibleForTesting
  static List<NearbyPlace> parseOverpassElements(
    Map<String, dynamic> json,
    LocationFix origin,
  ) {
    final elements = json['elements'];
    if (elements is! List) return const [];

    final places = <NearbyPlace>[];
    for (final raw in elements) {
      if (raw is! Map<String, dynamic>) continue;
      final tags = raw['tags'];
      if (tags is! Map) continue;

      final name = (tags['name:id'] ?? tags['name'])?.toString().trim() ?? '';
      if (name.isEmpty || _plusCode.hasMatch(name)) continue;

      double? lat;
      double? lon;
      if (raw['lat'] is num && raw['lon'] is num) {
        lat = (raw['lat'] as num).toDouble();
        lon = (raw['lon'] as num).toDouble();
      } else if (raw['center'] is Map) {
        final center = raw['center'] as Map;
        if (center['lat'] is num && center['lon'] is num) {
          lat = (center['lat'] as num).toDouble();
          lon = (center['lon'] as num).toDouble();
        }
      }
      if (lat == null || lon == null) continue;

      final dist = distanceMeters(origin.latitude, origin.longitude, lat, lon);
      final category = _firstTag(tags, const [
        'amenity',
        'shop',
        'tourism',
        'office',
        'leisure',
        'healthcare',
        'building',
      ]);
      places.add(NearbyPlace(name: name, distanceMeters: dist, category: category));
    }
    return places;
  }

  static String? _firstTag(Map<dynamic, dynamic> tags, List<String> keys) {
    for (final k in keys) {
      final v = tags[k]?.toString().trim() ?? '';
      if (v.isNotEmpty && v != 'yes') return v;
    }
    return null;
  }

  static List<NearbyPlace> _filterAndLimitNearby(
    List<NearbyPlace> raw, {
    String? currentBuilding,
    String? currentStreet,
  }) {
    final byName = <String, NearbyPlace>{};
    for (final p in raw) {
      final key = p.name.toLowerCase().trim();
      if (key.isEmpty) continue;
      if (_sameText(p.name, currentBuilding) || _sameText(p.name, currentStreet)) {
        continue;
      }
      final existing = byName[key];
      if (existing == null || p.distanceMeters < existing.distanceMeters) {
        byName[key] = p;
      }
    }
    final sorted = byName.values.toList()
      ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return sorted.take(_maxNearbyPlaces).toList(growable: false);
  }

  Future<LocationDetails?> _reverseDeviceGeocoder(LocationFix fix) async {
    try {
      final marks = await _deviceGeocoder(fix.latitude, fix.longitude)
          .timeout(const Duration(seconds: 5));
      if (marks.isEmpty) return null;
      final m = marks.first;

      String? clean(String? value) {
        final v = value?.trim() ?? '';
        if (v.isEmpty || _plusCode.hasMatch(v)) return null;
        return v;
      }

      final street = clean(m.thoroughfare) ?? clean(m.street);
      final village = clean(m.subLocality);
      final locality = clean(m.locality);
      final subAdmin = clean(m.subAdministrativeArea);
      final province = clean(m.administrativeArea);

      // Pada geocoder perangkat Indonesia, locality sering berupa kecamatan
      // atau kota bila subAdministrativeArea kosong.
      final district = (locality != null && !_sameText(locality, subAdmin))
          ? locality
          : null;
      final city = subAdmin ?? locality;

      final rawName = clean(m.name);
      final building = (rawName != null &&
              !_sameText(rawName, street) &&
              !_sameText(rawName, village) &&
              !_sameText(rawName, district) &&
              !_sameText(rawName, city) &&
              !_sameText(rawName, province))
          ? rawName
          : null;

      return LocationDetails(
        isOnline: true,
        street: street,
        buildingOrPlace: building,
        village: village,
        district: district,
        city: city,
        province: province,
      );
    } catch (e) {
      AppLog.d('Location', 'geocoding perangkat gagal: ${e.runtimeType}');
      return null;
    }
  }

  static bool _sameText(String? a, String? b) {
    final na = a?.trim().toLowerCase() ?? '';
    final nb = b?.trim().toLowerCase() ?? '';
    return na.isNotEmpty && na == nb;
  }

  /// Jarak Haversine (meter) antara dua koordinat GPS.
  @visibleForTesting
  static double distanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;
}
