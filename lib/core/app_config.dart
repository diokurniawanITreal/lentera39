/// Konfigurasi aplikasi.
class AppConfig {
  const AppConfig._();

  /// Durasi splash screen (spesifikasi: 3 detik).
  static const Duration splashDuration = Duration(seconds: 3);

  /// Batas menunggu ucapan yang valid (spesifikasi: 10 detik).
  static const Duration listenWindow = Duration(seconds: 10);

  /// Batas panjang satu sesi pengenalan (setelah pengguna mulai bicara).
  static const Duration recognizerListenFor = Duration(seconds: 20);
  static const Duration recognizerPauseFor = Duration(seconds: 3);

  static const Duration httpTimeout = Duration(seconds: 10);
  static const Duration aiTimeout = Duration(seconds: 25);

  static const String sttLocalePrefix = 'id';
  static const String ttsLanguage = 'id-ID';
}
