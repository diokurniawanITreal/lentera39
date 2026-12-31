import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lentera3/command/command_router.dart';
import 'package:lentera3/core/messages.dart';
import 'package:lentera3/services/basic_info_service.dart';
import 'package:lentera3/services/location_service.dart';
import 'package:lentera3/services/weather_service.dart';

class _UnusedWeather implements WeatherProvider {
  @override
  Future<WeatherReading> fetch(double lat, double lon) =>
      throw UnimplementedError();
}

void main() {
  final now = DateTime.utc(2026, 12, 31, 7, 0);
  final freshFix = LocationFix(
    latitude: -6.175392,
    longitude: 106.827153,
    accuracyMeters: 12,
    timestamp: now.subtract(const Duration(seconds: 5)),
  );

  group('DeviceLocationService Mode Offline', () {
    test('tidak memanggil geocoding online atau HTTP saat offline', () async {
      var httpCalled = false;
      var geocoderCalled = false;

      final service = DeviceLocationService(
        onlineChecker: () async => false,
        positionReader: () async => freshFix,
        clientFactory: () => MockClient((_) async {
          httpCalled = true;
          return http.Response('{}', 500);
        }),
        deviceGeocoder: (_, _) async {
          geocoderCalled = true;
          return const [];
        },
      );

      final fix = await service.currentFix();
      final details = await service.describe(fix);
      final place = await service.placeName(fix);

      expect(httpCalled, isFalse);
      expect(geocoderCalled, isFalse);
      expect(details.isOnline, isFalse);
      expect(details.hasAddressData, isFalse);
      expect(place, isNull);
    });

    test('BasicInfoService membacakan koordinat GPS saat offline tanpa mengarang alamat',
        () async {
      final service = DeviceLocationService(
        onlineChecker: () async => false,
        positionReader: () async => freshFix,
      );
      final info = BasicInfoService(
        location: service,
        weather: _UnusedWeather(),
        clock: () => now,
      );

      final answer = await info.answer(BasicIntent.location);
      expect(answer, contains('offline'));
      expect(answer, contains('6.1754 lintang selatan'));
      expect(answer, contains('106.8272 bujur timur'));
      expect(answer, isNot(contains('Jalan')));
    });
  });

  group('DeviceLocationService Mode Online', () {
    test('mengambil alamat detail dan maksimal 3 tempat terdekat tanpa duplikasi',
        () async {
      final mockClient = MockClient((req) async {
        if (req.url.host == 'nominatim.openstreetmap.org') {
          return http.Response(
            jsonEncode({
              'category': 'tourism',
              'name': 'Monumen Nasional',
              'address': {
                'tourism': 'Monumen Nasional',
                'road': 'Jalan Medan Merdeka Barat',
                'village': 'Gambir',
                'city_district': 'Gambir',
                'city': 'Kota Jakarta Pusat',
                'state': 'Daerah Khusus Ibukota Jakarta',
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.host == 'overpass-api.de') {
          return http.Response(
            jsonEncode({
              'elements': [
                // Sama dengan lokasi pengguna -> harus disaring.
                {
                  'lat': -6.175392,
                  'lon': 106.827153,
                  'tags': {'name': 'Monumen Nasional', 'tourism': 'attraction'},
                },
                {
                  'lat': -6.176700,
                  'lon': 106.827200,
                  'tags': {'name': 'Museum Nasional', 'tourism': 'museum'},
                },
                // Duplikat nama sama -> ambil jarak terdekat saja.
                {
                  'lat': -6.177900,
                  'lon': 106.827200,
                  'tags': {'name': 'Museum Nasional', 'building': 'yes'},
                },
                {
                  'lat': -6.176100,
                  'lon': 106.828600,
                  'tags': {'name': 'Stasiun Gambir', 'amenity': 'station'},
                },
                {
                  'center': {'lat': -6.174500, 'lon': 106.826100},
                  'tags': {'name': 'Taman Medan Merdeka', 'leisure': 'park'},
                },
                {
                  'lat': -6.173100,
                  'lon': 106.825000,
                  'tags': {'name': 'Masjid Istiqlal', 'amenity': 'place_of_worship'},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      });

      final service = DeviceLocationService(
        onlineChecker: () async => true,
        positionReader: () async => freshFix,
        clientFactory: () => mockClient,
        deviceGeocoder: (_, _) async => const [],
      );
      final info = BasicInfoService(
        location: service,
        weather: _UnusedWeather(),
        clock: () => now,
      );

      final details = await service.describe(freshFix);
      expect(details.isOnline, isTrue);
      expect(details.buildingOrPlace, 'Monumen Nasional');
      expect(details.street, 'Jalan Medan Merdeka Barat');
      expect(details.village, 'Gambir');
      expect(details.district, 'Gambir');
      expect(details.city, 'Kota Jakarta Pusat');
      expect(details.province, 'Daerah Khusus Ibukota Jakarta');
      expect(details.nearbyPlaces.length, 3);
      // Terurut jarak terdekat dan tidak mengandung Monumen Nasional.
      expect(
        details.nearbyPlaces.map((p) => p.name).toList(),
        ['Taman Medan Merdeka', 'Museum Nasional', 'Stasiun Gambir'],
      );
      expect(
        details.nearbyPlaces[0].distanceMeters,
        lessThanOrEqualTo(details.nearbyPlaces[1].distanceMeters),
      );
      expect(
        details.nearbyPlaces[1].distanceMeters,
        lessThanOrEqualTo(details.nearbyPlaces[2].distanceMeters),
      );

      final answer = await info.answer(BasicIntent.location);
      expect(
        answer,
        startsWith('Anda berada di Monumen Nasional, Jalan Medan Merdeka Barat.'),
      );
      expect(
        answer,
        contains(
          'Wilayah Kelurahan atau Desa Gambir, Kecamatan Gambir, '
          'Kota Jakarta Pusat, Provinsi Daerah Khusus Ibukota Jakarta.',
        ),
      );
      expect(
        answer,
        contains('Tempat terdekat di sekitar Anda: Taman Medan Merdeka sekitar'),
      );
      expect(answer, isNot(contains('Masjid Istiqlal'))); // dibatasi maks 3
    });
  });

  group('Perubahan koneksi, fallback, akurasi, dan error GPS', () {
    test('otomatis fallback ke mode offline bila layanan online gagal', () async {
      final failingClient = MockClient(
        (_) async => throw const SocketException('network down'),
      );
      final service = DeviceLocationService(
        onlineChecker: () async => true,
        positionReader: () async => freshFix,
        clientFactory: () => failingClient,
        deviceGeocoder: (_, _) async => throw TimeoutException('timeout'),
      );
      final info = BasicInfoService(
        location: service,
        weather: _UnusedWeather(),
        clock: () => now,
      );

      final answer = await info.answer(BasicIntent.location);
      expect(answer, contains('offline'));
      expect(answer, contains('6.1754 lintang selatan'));
    });

    test('memanfaatkan geocoder perangkat saat Nominatim gagal dan membuang Plus Code',
        () async {
      final failingHttp = MockClient((_) async => http.Response('err', 500));
      final service = DeviceLocationService(
        onlineChecker: () async => true,
        positionReader: () async => freshFix,
        clientFactory: () => failingHttp,
        deviceGeocoder: (_, _) async => const [
          Placemark(
            name: '6P58+2Q', // Plus code harus diabaikan
            thoroughfare: 'Jalan Sudirman',
            subLocality: 'Karet Semanggi',
            locality: 'Setiabudi',
            subAdministrativeArea: 'Jakarta Selatan',
            administrativeArea: 'DKI Jakarta',
          ),
        ],
      );
      final info = BasicInfoService(
        location: service,
        weather: _UnusedWeather(),
        clock: () => now,
      );

      final answer = await info.answer(BasicIntent.location);
      expect(answer, isNot(contains('6P58+2Q')));
      expect(answer, contains('Anda berada di sekitar Jalan Sudirman.'));
      expect(answer, contains('Kecamatan Setiabudi'));
      expect(answer, contains('Jakarta Selatan'));
    });

    test('memberi tahu akurasi rendah dan data lokasi lama', () async {
      final staleLowAccuracy = LocationFix(
        latitude: -6.2,
        longitude: 106.8,
        accuracyMeters: 350,
        timestamp: now.subtract(const Duration(minutes: 5)),
      );
      final service = DeviceLocationService(
        onlineChecker: () async => false,
        positionReader: () async => staleLowAccuracy,
      );
      final info = BasicInfoService(
        location: service,
        weather: _UnusedWeather(),
        clock: () => now,
      );

      final answer = await info.answer(BasicIntent.location);
      expect(answer, contains('berumur 5 menit'));
      expect(answer, contains('Akurasi lokasi rendah, sekitar 350 meter'));
    });

    test('menangani GPS mati, izin ditolak, timeout, dan gagal lokasi dengan jelas',
        () async {
      Future<String> runFailure(Object error) {
        final service = DeviceLocationService(
          onlineChecker: () async => false,
          positionReader: () async => throw error,
        );
        return BasicInfoService(
          location: service,
          weather: _UnusedWeather(),
          clock: () => now,
        ).answer(BasicIntent.location);
      }

      expect(
        await runFailure(const LocationException(LocationFailure.serviceOff)),
        Msg.locServiceOff,
      );
      expect(
        await runFailure(const LocationException(LocationFailure.denied)),
        Msg.locPermission,
      );
      expect(
        await runFailure(const LocationException(LocationFailure.deniedForever)),
        Msg.locPermissionForever,
      );
      expect(
        await runFailure(TimeoutException('gps timeout')),
        Msg.locTimeout,
      );
      expect(
        await runFailure(StateError('unexpected')),
        Msg.locFailed,
      );
    });
  });
}
