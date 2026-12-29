import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/theme/app_colors.dart';
import 'widgets/brand_assets.dart';

/// Splash 3 detik tanpa pekerjaan jaringan/izin, lalu [onFinished].
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});
  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  late final Animation<double> _logoOpacity = CurvedAnimation(
    parent: _anim,
    curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _logoScale = Tween<double>(
    begin: 0.90,
    end: 1.0,
  ).animate(
    CurvedAnimation(
      parent: _anim,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
    ),
  );

  late final Animation<Offset> _logoSlide = Tween<Offset>(
    begin: const Offset(0, 0.14),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: _anim,
      curve: const Interval(0.0, 0.60, curve: Curves.easeOutCubic),
    ),
  );

  late final Animation<double> _glowOpacity = CurvedAnimation(
    parent: _anim,
    curve: const Interval(0.10, 0.70, curve: Curves.easeOut),
  );

  late final Animation<double> _shimmer = CurvedAnimation(
    parent: _anim,
    curve: const Interval(0.38, 1.0, curve: Curves.easeInOutCubic),
  );

  late final Animation<double> _taglineOpacity = CurvedAnimation(
    parent: _anim,
    curve: const Interval(0.32, 0.85, curve: Curves.easeOutCubic),
  );

  late final Animation<Offset> _taglineSlide = Tween<Offset>(
    begin: const Offset(0, 0.25),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: _anim,
      curve: const Interval(0.32, 0.85, curve: Curves.easeOutCubic),
    ),
  );

  @override
  void initState() {
    super.initState();
    _timer = Timer(AppConfig.splashDuration, () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _anim.value = 1.0;
    } else if (_anim.status == AnimationStatus.dismissed) {
      _anim.forward();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Semantics(
        container: true,
        label: 'LENTERA. Layanan Informasi Harian Ramah Akses bagi Tunanetra.',
        child: ExcludeSemantics(
          child: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      FadeTransition(
                        opacity: _glowOpacity,
                        child: IgnorePointer(
                          child: Container(
                            width: 280,
                            height: 110,
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                colors: [
                                  AppColors.statusDot.withValues(alpha: 0.20),
                                  AppColors.ringInner.withValues(alpha: 0.08),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      FadeTransition(
                        opacity: _logoOpacity,
                        child: SlideTransition(
                          position: _logoSlide,
                          child: ScaleTransition(
                            scale: _logoScale,
                            child: AnimatedBuilder(
                              animation: _shimmer,
                              child: const LenteraWordmark(),
                              builder: (context, child) {
                                final t = _shimmer.value;
                                if (t <= 0.0 || t >= 1.0) return child!;
                                final pos = -0.4 + 1.8 * t;
                                return ShaderMask(
                                  blendMode: BlendMode.srcATop,
                                  shaderCallback: (bounds) => LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    stops: [
                                      (pos - 0.22).clamp(0.0, 1.0),
                                      pos.clamp(0.0, 1.0),
                                      (pos + 0.22).clamp(0.0, 1.0),
                                    ],
                                    colors: [
                                      Colors.transparent,
                                      const Color(0xFFC4B5FD)
                                          .withValues(alpha: 0.45),
                                      Colors.transparent,
                                    ],
                                  ).createShader(bounds),
                                  child: child,
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FadeTransition(
                    opacity: _taglineOpacity,
                    child: SlideTransition(
                      position: _taglineSlide,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 311),
                        child: Text(
                          'Layanan Informasi Harian Ramah Akses bagi Tunanetra',
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
