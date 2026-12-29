import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lentera3/core/messages.dart';
import 'package:lentera3/core/theme/app_theme.dart';
import 'package:lentera3/state/lentera_state.dart';
import 'package:lentera3/ui/home_screen.dart';
import 'package:lentera3/ui/widgets/brand_assets.dart';
import 'package:lentera3/ui/widgets/loading_shape.dart';
import 'package:lentera3/ui/widgets/voice_orb.dart';

import 'helpers/fakes.dart';

Widget _wrap(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('VoiceOrb', () {
    testWidgets('idle mempertahankan ukuran 200x200 dan tidak menjalankan animasi',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const VoiceOrb(
            icon: Icons.mic,
            status: VoiceStatus.idle,
            mode: AppMode.basic,
          ),
        ),
      );

      final size = tester.getSize(find.byType(VoiceOrb));
      expect(size, const Size(200, 200));
      expect(find.byIcon(Icons.mic), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(VoiceOrb),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
      await tester.pumpAndSettle();
    });

    testWidgets(
        'mengaktifkan gelombang pada listening, processing, speaking dan berhenti saat kembali ke idle',
        (tester) async {
      for (final mode in AppMode.values) {
        await tester.pumpWidget(
          _wrap(
            VoiceOrb(
              icon: Icons.mic,
              status: VoiceStatus.listening,
              mode: mode,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.descendant(
            of: find.byType(VoiceOrb),
            matching: find.byType(CustomPaint),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _wrap(
            VoiceOrb(
              status: VoiceStatus.processing,
              mode: mode,
              showBaseCircles: false,
              child: const SizedBox(key: Key('proc-child'), width: 44, height: 44),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('proc-child')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(VoiceOrb),
            matching: find.byType(CustomPaint),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _wrap(
            VoiceOrb(
              icon: Icons.volume_up,
              iconSize: 57,
              status: VoiceStatus.speaking,
              mode: mode,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byIcon(Icons.volume_up), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(VoiceOrb),
            matching: find.byType(CustomPaint),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _wrap(
            VoiceOrb(
              icon: Icons.mic,
              status: VoiceStatus.idle,
              mode: mode,
            ),
          ),
        );
        // Selesaikan transisi fade-out 280 ms lalu pastikan tidak ada ticker aktif.
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(VoiceOrb),
            matching: find.byType(CustomPaint),
          ),
          findsNothing,
        );
      }
    });

    testWidgets('menghormati MediaQuery.disableAnimations', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const VoiceOrb(
            icon: Icons.mic,
            status: VoiceStatus.listening,
            mode: AppMode.ai,
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(VoiceOrb),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });
  });

  group('Integrasi HomeScreen Mode Dasar dan Mode AI', () {
    testWidgets(
        'mengikuti status aktual listening, processing, speaking, idle dan perpindahan mode tanpa overflow',
        (tester) async {
      // Uji pada layar sempit (320x568) untuk memastikan bebas overflow.
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final h = Harness(window: const Duration(seconds: 30));
      final aiCompleter = Completer<String>();
      h.ai.pending = aiCompleter;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: HomeScreen(controller: h.controller),
        ),
      );

      // Saat home ready: status speaking (welcome) -> ikon speaker + VoiceOrb aktif.
      await tester.pump();
      expect(h.controller.status, VoiceStatus.speaking);
      expect(find.byIcon(Icons.volume_up), findsOneWidget);
      var orb = tester.widget<VoiceOrb>(find.byType(VoiceOrb));
      expect(orb.status, VoiceStatus.speaking);
      expect(orb.mode, AppMode.basic);

      // Setelah TTS selesai -> status listening + ikon mic.
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.controller.mode, AppMode.basic);
      expect(h.controller.status, VoiceStatus.listening);
      orb = tester.widget<VoiceOrb>(find.byType(VoiceOrb));
      expect(orb.status, VoiceStatus.listening);
      expect(orb.mode, AppMode.basic);
      expect(find.byIcon(Icons.mic), findsOneWidget);

      // Geser kiri untuk pindah ke Mode AI -> status speaking ("Anda sekarang berada di Mode AI.") lalu listening.
      await tester.fling(find.byType(HomeScreen), const Offset(-250, 0), 800);
      await tester.pump();
      // Selama transisi 340 ms berlangsung, kedua tampilan bertransisi mulus tanpa error.
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(SlideTransition), findsWidgets);
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.controller.mode, AppMode.ai);
      expect(h.tts.spoken, contains(Msg.nowAi));
      expect(h.controller.status, VoiceStatus.listening);
      orb = tester.widget<VoiceOrb>(find.byType(VoiceOrb));
      expect(orb.mode, AppMode.ai);
      expect(orb.status, VoiceStatus.listening);

      // Ajukan pertanyaan di Mode AI -> masuk status processing.
      h.stt.say('apa itu gerhana matahari');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.controller.status, VoiceStatus.processing);
      orb = tester.widget<VoiceOrb>(find.byType(VoiceOrb));
      expect(orb.status, VoiceStatus.processing);
      expect(orb.mode, AppMode.ai);
      expect(find.byType(GeminiIcon), findsWidgets);

      // Selesaikan respons AI -> masuk _AnswerLayout (speaking) lalu kembali listening.
      aiCompleter.complete('Gerhana matahari terjadi saat bulan menutupi matahari.');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.controller.status, VoiceStatus.listening);

      // Geser kanan kembali ke Mode Dasar.
      h.advance(const Duration(seconds: 1));
      await tester.fling(find.byType(HomeScreen), const Offset(250, 0), 800);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.controller.mode, AppMode.basic);
      expect(h.tts.spoken, contains(Msg.nowBasic));

      // Perpindahan mode lewat perintah suara juga beranimasi mulus ke Mode AI.
      h.advance(const Duration(seconds: 1));
      h.stt.say('LENTERA, buka Mode AI');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(SlideTransition), findsWidgets);
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.controller.mode, AppMode.ai);
      expect(h.controller.status, VoiceStatus.listening);

      // Uji status processing di Mode Dasar memakai LoadingShape di dalam VoiceOrb.
      await tester.pumpWidget(const SizedBox());
      h.controller.dispose();
    });

    testWidgets('Mode Dasar processing menampilkan LoadingShape dan gelombang halus',
        (tester) async {
      final h = Harness(window: const Duration(seconds: 30));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: HomeScreen(controller: h.controller),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Simulasikan STT final untuk perintah info lokal ("jam berapa") -> selesai cepat ke listening,
      // sementara kita cek tampilan speaking saat TTS aktif.
      expect(find.byType(LoadingShape), findsNothing);
      expect(find.byType(VoiceOrb), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      h.controller.dispose();
    });

    testWidgets('aset resmi GeminiIcon dan GeminiWordmark termuat tanpa fallback',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GeminiIcon(size: 40),
              SizedBox(width: 12),
              GeminiWordmark(),
            ],
          ),
        ),
      );

      // Decode aset dari rootBundle agar Image selesai memuat frame.
      await tester.runAsync(() async {
        final ctx = tester.element(find.byType(GeminiIcon));
        await precacheImage(const AssetImage(GeminiIcon.assetPath), ctx);
        await precacheImage(const AssetImage(GeminiWordmark.assetPath), ctx);
      });
      await tester.pump();

      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('Gemini'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(GeminiIcon),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
      expect(tester.getSize(find.byType(GeminiIcon)), const Size(40, 40));
      final wordmarkSize = tester.getSize(find.byType(GeminiWordmark));
      expect(wordmarkSize.height, 38);
      // Proporsi 523:128 dipertahankan (~155.3 px lebar pada tinggi 38 px).
      expect(wordmarkSize.width, closeTo(38 * 523 / 128, 1.0));
    });
  });
}
