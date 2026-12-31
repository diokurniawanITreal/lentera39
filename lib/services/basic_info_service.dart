import '../command/command_router.dart';
import '../core/indonesian_speech.dart';
import '../core/messages.dart';
import 'location_service.dart';
import 'weather_service.dart';

/// Menghasilkan kalimat jawaban (siap dibacakan) untuk layanan Mode Dasar.
abstract class InfoAnswerer {
  Future<String> answer(BasicIntent intent);
}

class BasicInfoService implements InfoAnswerer {
  BasicInfoService({
    required this._location,
    required this._weather,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LocationProvider _location;
  final WeatherProvider _weather;
  final DateTime Function() _clock;

  static const Duration _staleLocationThreshold = Duration(minutes: 2);

  @override
  Future<String> answer(BasicIntent intent) {
    switch (intent) {
      case BasicIntent.time:
        return Future.value(IndonesianSpeech.time(_clock()));
      case BasicIntent.date:
        return Future.value(IndonesianSpeech.date(_clock()));
      case BasicIntent.location:
        return _locationAnswer();
      case BasicIntent.weather:
        return _weatherAnswer(rainQuestion: false);
      case BasicIntent.rain:
        return _weatherAnswer(rainQuestion: true);
    }
  }

  String _locationMessage(LocationFailure f) {
    switch (f) {
      case LocationFailure.denied:
        return Msg.locPermission;
      case LocationFailure.deniedForever:
        return Msg.locPermissionForever;
      case LocationFailure.serviceOff:
        return Msg.locServiceOff;
      case LocationFailure.timeout:
        return Msg.locTimeout;
      case LocationFailure.failed:
        return Msg.locFailed;
    }
  }

  Future<String> _locationAnswer() async {
    final LocationFix fix;
    try {
      fix = await _location.currentFix();
    } on LocationException catch (e) {
      return _locationMessage(e.failure);
    }

    final details = await _location.describe(fix);
    final staleNotice = _staleNotice(fix);
    final accuracyNotice = fix.accuracyMeters > 200
        ? ' Akurasi lokasi rendah, sekitar ${fix.accuracyMeters.round()} meter.'
        : '';

    if (!details.isOnline || !details.hasAddressData) {
      final coords = _formatCoordinates(fix);
      final prefix = !details.isOnline
          ? 'Perangkat sedang offline. Koordinat GPS Anda berada di $coords.'
          : 'Nama alamat tidak ditemukan dari layanan lokasi. Koordinat Anda berada di $coords.';
      return '$staleNotice$prefix$accuracyNotice'.trim();
    }

    final buf = StringBuffer();
    if (staleNotice.isNotEmpty) buf.write(staleNotice);

    final seen = <String>{};
    bool addUnique(String? raw) {
      final clean = raw?.trim() ?? '';
      if (clean.isEmpty) return false;
      return seen.add(clean.toLowerCase());
    }

    final building = addUnique(details.buildingOrPlace)
        ? details.buildingOrPlace!.trim()
        : null;
    final street =
        addUnique(details.street) ? details.street!.trim() : null;

    if (building != null && street != null) {
      buf.write('Anda berada di $building, $street.');
    } else if (building != null) {
      buf.write('Anda berada di $building.');
    } else if (street != null) {
      buf.write('Anda berada di sekitar $street.');
    } else if (details.fallbackLabel != null &&
        addUnique(details.fallbackLabel)) {
      buf.write('Anda berada di ${details.fallbackLabel!.trim()}.');
    }

    final adminParts = <String>[];
    if (addUnique(details.village)) {
      adminParts.add(_withPrefix(details.village!.trim(), const [
        'kelurahan',
        'desa',
        'kampung',
        'nagari',
        'gampong',
      ], 'Kelurahan atau Desa'));
    }
    if (addUnique(details.district)) {
      adminParts.add(_withPrefix(details.district!.trim(), const [
        'kecamatan',
        'distrik',
        'kapanewon',
        'kemantren',
      ], 'Kecamatan'));
    }
    if (addUnique(details.city)) {
      adminParts.add(details.city!.trim());
    }
    if (addUnique(details.province)) {
      adminParts.add(_withPrefix(details.province!.trim(), const [
        'provinsi',
        'daerah',
      ], 'Provinsi'));
    }

    if (adminParts.isNotEmpty) {
      if (buf.isNotEmpty) buf.write(' ');
      if (building == null && street == null && details.fallbackLabel == null) {
        buf.write('Anda berada di wilayah ${adminParts.join(', ')}.');
      } else {
        buf.write('Wilayah ${adminParts.join(', ')}.');
      }
    }

    final nearby = details.nearbyPlaces
        .where((p) => addUnique(p.name))
        .take(3)
        .toList(growable: false);
    if (nearby.isNotEmpty) {
      if (buf.isNotEmpty) buf.write(' ');
      buf.write('Tempat terdekat di sekitar Anda: ${_formatNearby(nearby)}.');
    }

    if (accuracyNotice.isNotEmpty) {
      buf.write(accuracyNotice);
    }

    return buf.toString().trim();
  }

  String _staleNotice(LocationFix fix) {
    final ts = fix.timestamp;
    if (ts == null) return '';
    final age = _clock().difference(ts);
    if (age < _staleLocationThreshold) return '';
    final minutes = age.inMinutes;
    return 'Catatan, data lokasi ini berumur $minutes menit, bukan pembaruan terbaru. ';
  }

  String _formatCoordinates(LocationFix fix) {
    final lat = fix.latitude.abs().toStringAsFixed(4);
    final latDir = fix.latitude >= 0 ? 'lintang utara' : 'lintang selatan';
    final lon = fix.longitude.abs().toStringAsFixed(4);
    final lonDir = fix.longitude >= 0 ? 'bujur timur' : 'bujur barat';
    return '$lat $latDir, $lon $lonDir';
  }

  String _withPrefix(String value, List<String> existingPrefixes, String prefix) {
    final lower = value.toLowerCase();
    for (final p in existingPrefixes) {
      if (lower.startsWith('$p ') || lower == p) return value;
    }
    return '$prefix $value';
  }

  String _formatNearby(List<NearbyPlace> places) {
    final items = places
        .map((p) => '${p.name.trim()} sekitar ${_formatDistance(p.distanceMeters)}')
        .toList(growable: false);
    if (items.length == 1) return items.first;
    if (items.length == 2) return '${items[0]} dan ${items[1]}';
    return '${items[0]}, ${items[1]}, dan ${items[2]}';
  }

  String _formatDistance(double meters) {
    if (meters < 10) return '${meters.round().clamp(1, 9)} meter';
    final rounded = (meters / 5).round() * 5;
    return '$rounded meter';
  }

  Future<String> _weatherAnswer({required bool rainQuestion}) async {
    final LocationFix fix;
    try {
      fix = await _location.currentFix();
    } on LocationException catch (e) {
      // Lokasi dibutuhkan untuk cuaca; jelaskan keterbatasannya.
      return _locationMessage(e.failure);
    }
    final WeatherReading w;
    try {
      w = await _weather.fetch(fix.latitude, fix.longitude);
    } on WeatherException catch (e) {
      return e.failure == WeatherFailure.offline
          ? Msg.offline
          : Msg.weatherFailed;
    }
    final place = await _location.placeName(fix);
    final where = place == null ? 'lokasi Anda' : place.split(', ').first;
    final temp = w.temperature.round();

    final detail = StringBuffer('Suhu $temp derajat Celsius');
    final feels = w.apparentTemperature?.round();
    if (feels != null && (feels - temp).abs() >= 2) {
      detail.write(', terasa seperti $feels derajat');
    }
    if (w.humidity != null) {
      detail.write(', kelembapan ${w.humidity} persen');
    }
    detail.write('.');

    if (rainQuestion) {
      return w.isRaining
          ? 'Ya, saat ini di $where sedang ${w.description}. $detail'
          : 'Tidak, saat ini di $where tidak hujan. Cuaca ${w.description}. $detail';
    }
    return 'Cuaca di $where saat ini ${w.description}. $detail';
  }
}
