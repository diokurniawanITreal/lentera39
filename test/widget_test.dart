import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lentera3/app.dart';
import 'package:lentera3/core/messages.dart';
import 'package:lentera3/core/theme/app_theme.dart';
import 'package:lentera3/state/lentera_state.dart';
import 'package:lentera3/ui/home_screen.dart';
import 'package:lentera3/ui/splash_screen.dart';
import 'package:lentera3/ui/widgets/brand_assets.dart';

import 'helpers/fakes.dart';

void main() {
  testWidgets('splash 3 detik lalu Mode Dasar tanpa menumpuk halaman',
      (tester) async {
    final h = Harness(window: const Duration(seconds: 30));
    await tester.pumpWidget(LenteraApp(controller: h.controller));

    expect(find.text('Layanan Informasi Harian Ramah Akses bagi Tunanetra'),
        findsOneWidget);

    await tester.pump(const Duration(seconds: 2, milliseconds: 900));
    expect(find.text('Mode Dasar'), findsNothing); // belum 3 detik

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Mode Dasar'), findsOneWidget);
    expect(find.text('Selamat Datang di Lentera'), findsOneWidget);
    expect(find.text('Sedang mendengarkan...'), findsOneWidget);

    // Bongkar pohon widget: controller.dispose() membatalkan semua Timer.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('SplashScreen menghormati disableAnimations dan selesai pada 3 detik',
      (tester) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SplashScreen(onFinished: () => finished = true),
        ),
      ),
    );
    expect(find.byType(LenteraWordmark), findsOneWidget);
    expect(find.text('Layanan Informasi Harian Ramah Akses bagi Tunanetra'),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 2, milliseconds: 900));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(finished, isTrue);
  });

  testWidgets('double tap di HomeScreen melewati intro dan langsung listening',
      (tester) async {
    final h = Harness(window: const Duration(seconds: 30));
    h.tts.pendingSpeak = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: HomeScreen(controller: h.controller),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(h.controller.isIntroActive, isTrue);
    expect(h.controller.status, VoiceStatus.speaking);
    expect(h.tts.spoken, [Msg.welcome]);

    // Ketuk dua kali di area layar untuk skip intro.
    final center = tester.getCenter(find.byType(HomeScreen));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 500));

    expect(h.controller.isIntroActive, isFalse);
    expect(h.controller.mode, AppMode.basic);
    expect(h.controller.status, VoiceStatus.listening);
    expect(h.tts.spoken, [Msg.welcome]);
    expect(h.stt.startCount, 1);

    await tester.pumpWidget(const SizedBox());
    h.controller.dispose();
  });
}
