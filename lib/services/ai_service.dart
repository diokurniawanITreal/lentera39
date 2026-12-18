import 'dart:async';
import 'dart:io' show SocketException;

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:http/http.dart' as http;

import '../core/app_config.dart';

enum AiFailure {
  notConfigured,
  offline,
  timeout,
  rateLimited,
  server,
  empty,
  cancelled,
}

class AiException implements Exception {
  const AiException(this.failure);
  final AiFailure failure;
}

abstract class AiService {
  Future<String> ask(String question);

  /// Membatalkan permintaan yang sedang berjalan (mis. saat pindah mode).
  void cancel();
}

/// Klien Gemini melalui Firebase AI Logic SDK (`firebase_ai`).
class GeminiProxyService implements AiService {
  GeminiProxyService({
    http.Client Function()? clientFactory,
    Duration? timeout,
  }) : _factory = clientFactory ?? http.Client.new,
       _timeout = timeout ?? AppConfig.aiTimeout;

  static const String _modelName = 'gemini-2.5-flash';
  static const String _systemPrompt =
      'Kamu adalah asisten suara untuk penyandang tunanetra di aplikasi LENTERA. '
      'Jawab dalam bahasa Indonesia yang jelas, ringkas (maksimal sekitar 120 kata), '
      'dan enak DIDENGAR. Jangan memakai markdown, tabel, daftar bernomor panjang, '
      'emoji, tautan, atau penanda sitasi seperti [1]. '
      'Sebutkan bila tidak yakin dan jangan mengaku selalu benar.';

  final http.Client Function() _factory;
  final Duration _timeout;

  http.Client? _active;
  bool _cancelled = false;

  @override
  Future<String> ask(String question) async {
    final trimmed = question.trim();
    if (trimmed.isEmpty) {
      throw const AiException(AiFailure.empty);
    }

    _cancelled = false;
    final client = _factory();
    _active = client;
    try {
      final model = FirebaseAI.googleAI().generativeModel(
        model: _modelName,
        systemInstruction: Content.system(_systemPrompt),
        generationConfig: GenerationConfig(maxOutputTokens: 1024),
        httpClient: client,
      );
      final response = await model
          .generateContent([Content.text(trimmed)])
          .timeout(_timeout);
      if (_cancelled) throw const AiException(AiFailure.cancelled);
      final answer = response.text?.trim() ?? '';
      if (answer.isEmpty) {
        throw const AiException(AiFailure.empty);
      }
      return answer;
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw const AiException(AiFailure.timeout);
    } on FirebaseAIException catch (e) {
      if (_cancelled) throw const AiException(AiFailure.cancelled);
      throw AiException(_mapFirebaseAiError(e));
    } on FirebaseAISdkException {
      throw AiException(_cancelled ? AiFailure.cancelled : AiFailure.server);
    } on FirebaseException {
      throw const AiException(AiFailure.notConfigured);
    } on SocketException {
      throw AiException(_cancelled ? AiFailure.cancelled : AiFailure.offline);
    } on http.ClientException {
      throw AiException(_cancelled ? AiFailure.cancelled : AiFailure.offline);
    } on FormatException {
      throw const AiException(AiFailure.server);
    } finally {
      client.close();
      if (identical(_active, client)) _active = null;
    }
  }

  AiFailure _mapFirebaseAiError(FirebaseAIException error) {
    return switch (error) {
      QuotaExceeded() => AiFailure.rateLimited,
      InvalidApiKey() ||
      ServiceApiNotEnabled() ||
      UnsupportedUserLocation() => AiFailure.notConfigured,
      ServerException() => AiFailure.server,
      _ => AiFailure.server,
    };
  }

  @override
  void cancel() {
    _cancelled = true;
    _active?.close();
  }
}
