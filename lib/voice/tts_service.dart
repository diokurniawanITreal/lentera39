import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_tts/flutter_tts.dart';

import '../core/app_config.dart';
import '../core/app_log.dart';
import '../core/speech_text.dart';
import 'speech_ports.dart';

class TtsService implements SpeechOutput {
  final FlutterTts _tts = FlutterTts();
  Completer<void>? _chunkDone;
  Future<void>? _initFuture;
  bool _ready = false;
  int _generation = 0;

  static const Duration _sentencePause = Duration(milliseconds: 180);
  static const double _defaultSpeechRate = 0.47;
  static const double _defaultPitch = 0.98;

  Future<void> _init() {
    if (_ready) return Future.value();
    return _initFuture ??= _performInit();
  }

  Future<void> _performInit() async {
    _tts.setCompletionHandler(_finishChunk);
    _tts.setCancelHandler(_finishChunk);
    _tts.setErrorHandler((message) {
      AppLog.d('TTS', 'error');
      _finishChunk();
    });

    try {
      final available = await _tts.isLanguageAvailable(AppConfig.ttsLanguage);
      if (available == false) {
        AppLog.d('TTS', 'bahasa Indonesia tidak tersedia, memakai bawaan');
      } else {
        await _tts.setLanguage(AppConfig.ttsLanguage);
      }

      await _selectBestIndonesianVoice();

      final rate = await _calibratedSpeechRate();
      await _tts.setSpeechRate(rate);
      await _tts.setPitch(_defaultPitch);
      await _tts.setVolume(1.0);

      if (Platform.isAndroid) {
        // QUEUE_FLUSH memastikan ujaran baru menggantikan antrean lama tanpa bertumpuk.
        await _tts.setQueueMode(0);
      } else if (Platform.isIOS) {
        await _tts.setSharedInstance(true);
        // TTS dan STT bergantian pada sesi audio yang sama.
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playAndRecord,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          ],
          IosTextToSpeechAudioMode.defaultMode,
        );
      }
    } catch (e) {
      AppLog.d('TTS', 'init sebagian gagal: ${e.runtimeType}');
    } finally {
      _ready = true;
      _initFuture = null;
    }
  }

  Future<double> _calibratedSpeechRate() async {
    try {
      final range = await _tts.getSpeechRateValidRange;
      // Sedikit lebih tenang dari kecepatan normal agar informasi mudah diikuti.
      final target = range.normal * 0.94;
      return target.clamp(range.min, range.max).toDouble();
    } catch (_) {
      return _defaultSpeechRate;
    }
  }

  Future<void> _selectBestIndonesianVoice() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return;
      final best = pickBestIndonesianVoice(raw);
      if (best != null) {
        await _tts.setVoice(best);
      }
    } catch (e) {
      AppLog.d('TTS', 'pemilihan suara gagal: ${e.runtimeType}');
    }
  }

  /// Memilih suara bahasa Indonesia paling natural dari daftar suara perangkat.
  @visibleForTesting
  static Map<String, String>? pickBestIndonesianVoice(List<dynamic> voices) {
    Map<String, String>? bestVoice;
    var bestScore = -1000;

    for (final entry in voices) {
      if (entry is! Map) continue;
      final name = entry['name']?.toString() ?? '';
      final locale = entry['locale']?.toString() ?? '';
      if (name.isEmpty || locale.isEmpty) continue;

      final normLocale = locale.toLowerCase().replaceAll('_', '-');
      if (normLocale != 'id-id' &&
          normLocale != 'id' &&
          !normLocale.startsWith('id-')) {
        continue;
      }

      final lowerName = name.toLowerCase();
      final quality = (entry['quality']?.toString() ?? '').toLowerCase();
      final networkRequired =
          (entry['network_required']?.toString() ?? '').toLowerCase() == 'true';

      var score = 0;
      if (normLocale == 'id-id') score += 50;
      if (quality.contains('premium')) score += 45;
      if (quality.contains('enhanced')) score += 40;
      if (lowerName.contains('neural') ||
          lowerName.contains('wavenet') ||
          lowerName.contains('studio') ||
          lowerName.contains('natural') ||
          lowerName.contains('hd')) {
        score += 35;
      }
      if (lowerName.contains('id-id-x-')) score += 25;
      // Utamakan suara lokal agar tetap responsif dan andal saat offline.
      if (!networkRequired && !lowerName.contains('-network')) score += 10;
      if (lowerName.contains('compact') ||
          lowerName.contains('espeak') ||
          lowerName.contains('pico')) {
        score -= 40;
      }

      if (score > bestScore) {
        bestScore = score;
        bestVoice = {'name': name, 'locale': locale};
      }
    }
    return bestVoice;
  }

  /// Menyesuaikan simbol/singkatan agar diucapkan natural oleh engine TTS
  /// bahasa Indonesia tanpa mengubah teks yang tampil di layar.
  @visibleForTesting
  static String prepareForSpeech(String text) {
    var t = text.trim();
    if (t.isEmpty) return '';
    t = t.replaceAll(
      RegExp(r'\s*°\s*C\b', caseSensitive: false),
      ' derajat Celsius',
    );
    t = t.replaceAll(
      RegExp(r'\s*°\s*F\b', caseSensitive: false),
      ' derajat Fahrenheit',
    );
    t = t.replaceAll('%', ' persen');
    t = t.replaceAll(
      RegExp(r'\bkm/j\b|\bkm/jam\b', caseSensitive: false),
      ' kilometer per jam',
    );
    t = t.replaceAll(RegExp(r'\s*[—–]\s*'), ', ');
    t = t.replaceAll(RegExp(r'\s+-\s+'), ', ');
    t = t.replaceAll(RegExp(r'\s+'), ' ');
    return t.trim();
  }

  void _finishChunk() {
    final c = _chunkDone;
    _chunkDone = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  @override
  Future<void> speak(String text) async {
    final generation = ++_generation;
    _finishChunk();
    await _init();
    if (generation != _generation) return;

    // Hentikan pembacaan sebelumnya agar tidak ada dua suara bersamaan.
    try {
      await _tts.stop();
    } catch (_) {}
    if (generation != _generation) return;

    final prepared = prepareForSpeech(text);
    final chunks = SpeechText.split(prepared, maxLen: 220);
    for (var i = 0; i < chunks.length; i++) {
      if (generation != _generation) return;
      final chunk = chunks[i];
      final done = Completer<void>();
      _chunkDone = done;
      final result = await _tts.speak(chunk);
      if (generation != _generation) {
        _finishChunk();
        return;
      }
      if (result != 1) {
        _finishChunk();
        AppLog.d('TTS', 'speak ditolak engine');
        throw StateError('TTS gagal memulai');
      }
      await done.future.timeout(
        Duration(seconds: 20 + chunk.length ~/ 5),
        onTimeout: _finishChunk,
      );
      if (generation != _generation) return;
      if (i < chunks.length - 1) {
        await Future<void>.delayed(_sentencePause);
      }
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    _finishChunk();
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
