import 'package:flutter_test/flutter_test.dart';
import 'package:lentera3/voice/tts_service.dart';

void main() {
  group('TtsService.pickBestIndonesianVoice', () {
    test('memilih suara id-ID berkualitas tinggi dibanding suara standar/non-Indonesia', () {
      final voices = [
        {'name': 'en-us-x-sfg-local', 'locale': 'en-US', 'quality': 'enhanced'},
        {'name': 'id-compact', 'locale': 'id_ID', 'quality': 'default'},
        {
          'name': 'id-id-x-idc-network',
          'locale': 'id-ID',
          'network_required': 'true',
        },
        {
          'name': 'id-id-x-idc-local',
          'locale': 'id-ID',
          'network_required': 'false',
        },
      ];

      expect(TtsService.pickBestIndonesianVoice(voices), {
        'name': 'id-id-x-idc-local',
        'locale': 'id-ID',
      });
    });

    test(
      'memilih suara premium/enhanced iOS bahasa Indonesia bila tersedia',
      () {
        final voices = [
          {'name': 'Damayanti', 'locale': 'id-ID', 'quality': 'default'},
          {'name': 'Damayanti', 'locale': 'id-ID', 'quality': 'enhanced'},
        ];

        expect(TtsService.pickBestIndonesianVoice(voices), {
          'name': 'Damayanti',
          'locale': 'id-ID',
        });
      },
    );

    test('mengembalikan null jika tidak ada suara bahasa Indonesia', () {
      final voices = [
        {'name': 'en-US-language', 'locale': 'en-US'},
      ];
      expect(TtsService.pickBestIndonesianVoice(voices), isNull);
    });
  });

  group('TtsService.prepareForSpeech', () {
    test(
      'mengubah satuan suhu, persen, kecepatan, dan tanda pisah agar natural',
      () {
        expect(
          TtsService.prepareForSpeech(
            'Suhu 28°C, kelembapan 75%, angin 12 km/jam — cerah.',
          ),
          'Suhu 28 derajat Celsius, kelembapan 75 persen, angin 12 kilometer per jam, cerah.',
        );
      },
    );
  });
}
