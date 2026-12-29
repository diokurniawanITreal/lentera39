import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../state/lentera_state.dart';

/// Lingkaran ikon mikrofon/speaker (200/150/100) dengan animasi gelombang suara
/// melingkar yang mengikuti status aktual aplikasi (`idle`, `listening`,
/// `processing`, `speaking`) serta menyesuaikan palet Mode Dasar dan Mode AI.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({
    super.key,
    this.icon,
    this.iconSize = 60,
    this.child,
    this.status = VoiceStatus.idle,
    this.mode = AppMode.basic,
    this.showBaseCircles = true,
  }) : assert(icon != null || child != null);

  final IconData? icon;
  final double iconSize;
  final Widget? child;
  final VoiceStatus status;
  final AppMode mode;
  final bool showBaseCircles;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb> with TickerProviderStateMixin {
  late final AnimationController _waveController;
  late final AnimationController _intensityController;

  static Duration _durationFor(VoiceStatus status) {
    switch (status) {
      case VoiceStatus.speaking:
        return const Duration(milliseconds: 1350);
      case VoiceStatus.listening:
        return const Duration(milliseconds: 1800);
      case VoiceStatus.processing:
        return const Duration(milliseconds: 2200);
      case VoiceStatus.idle:
        return const Duration(milliseconds: 1800);
    }
  }

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: _durationFor(widget.status),
    );
    _intensityController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.status == VoiceStatus.idle ? 0.0 : 1.0,
    );
    _intensityController.addStatusListener(_onIntensityStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant VoiceOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status) {
      if (widget.status != VoiceStatus.idle) {
        _waveController.duration = _durationFor(widget.status);
        if (_waveController.isAnimating) {
          _waveController.repeat();
        }
      }
      _syncAnimations();
    }
  }

  void _onIntensityStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.status == VoiceStatus.idle) {
      _waveController.stop();
    }
  }

  void _syncAnimations() {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    if (disableAnimations) {
      _waveController.stop();
      _intensityController.value = 0.0;
      return;
    }

    if (widget.status == VoiceStatus.idle) {
      _intensityController.reverse();
    } else {
      _intensityController.forward();
      if (!_waveController.isAnimating) {
        _waveController.repeat();
      }
    }
  }

  @override
  void dispose() {
    _intensityController.removeStatusListener(_onIntensityStatus);
    _intensityController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  Widget _circle(double diameter, Color color) => Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  @override
  Widget build(BuildContext context) {
    final centerWidget = widget.child ??
        Icon(
          widget.icon,
          size: widget.iconSize,
          color: AppColors.textPrimary,
        );

    return SizedBox(
      width: 200,
      height: 200,
      child: AnimatedBuilder(
        animation: Listenable.merge([_waveController, _intensityController]),
        child: centerWidget,
        builder: (context, child) {
          final intensity = Curves.easeOutCubic.transform(
            _intensityController.value,
          );
          final t = _waveController.value;
          final breath = widget.showBaseCircles && intensity > 0
              ? _breathScale(widget.status, t, intensity)
              : 1.0;

          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (intensity > 0.001)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SoundWavePainter(
                        progress: t,
                        intensity: intensity,
                        status: widget.status,
                        mode: widget.mode,
                      ),
                    ),
                  ),
                ),
              if (widget.showBaseCircles) ...[
                Transform.scale(
                  scale: 1.0 + (breath - 1.0) * 0.9,
                  child: _circle(200, AppColors.ringOuter),
                ),
                Transform.scale(
                  scale: 1.0 + (breath - 1.0) * 0.65,
                  child: _circle(150, AppColors.ringMiddle),
                ),
                Transform.scale(
                  scale: 1.0 + (breath - 1.0) * 0.4,
                  child: _circle(100, AppColors.ringInner),
                ),
              ],
              child!,
            ],
          );
        },
      ),
    );
  }

  double _breathScale(VoiceStatus status, double t, double intensity) {
    final wave = switch (status) {
      VoiceStatus.speaking =>
        0.5 + 0.5 * math.sin(t * 2 * math.pi * 2 - math.pi / 2),
      VoiceStatus.listening =>
        0.5 + 0.5 * math.sin(t * 2 * math.pi - math.pi / 2),
      VoiceStatus.processing =>
        0.5 + 0.5 * math.sin(t * 2 * math.pi - math.pi / 2),
      VoiceStatus.idle => 0.0,
    };
    final maxDelta = status == VoiceStatus.speaking ? 0.04 : 0.025;
    return 1.0 + wave * maxDelta * intensity;
  }
}

class _SoundWavePainter extends CustomPainter {
  const _SoundWavePainter({
    required this.progress,
    required this.intensity,
    required this.status,
    required this.mode,
  });

  final double progress;
  final double intensity;
  final VoiceStatus status;
  final AppMode mode;

  static const _basicWaveColors = [
    AppColors.statusDot,
    Color(0xFFA78BFA),
    AppColors.ringInner,
  ];

  static const _aiWaveColors = [
    Color(0xFF4285F4),
    Color(0xFF9B72CB),
    Color(0xFFD96570),
    Color(0xFF4285F4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final isProcessing = status == VoiceStatus.processing;
    final isSpeaking = status == VoiceStatus.speaking;

    final rippleCount = isProcessing ? 2 : 3;
    final minRadius = isProcessing ? 34.0 : 52.0;
    final maxRadius = isProcessing ? 94.0 : (isSpeaking ? 120.0 : 114.0);
    final baseAlpha = isProcessing ? 0.30 : (isSpeaking ? 0.58 : 0.46);

    // Aura lembut di sekeliling orb saat aktif.
    final haloRadius = isProcessing ? 62.0 : 104.0;
    final haloAlpha = (isProcessing ? 0.14 : 0.20) * intensity;
    final haloColor =
        mode == AppMode.ai ? const Color(0xFF7B7EF6) : AppColors.statusDot;
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          haloColor.withValues(alpha: haloAlpha),
          haloColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: haloRadius));
    canvas.drawCircle(center, haloRadius, haloPaint);

    // Gelombang ripple melingkar.
    for (var i = 0; i < rippleCount; i++) {
      final phase = (progress + i / rippleCount) % 1.0;
      final eased = Curves.easeOut.transform(phase);
      final radius = minRadius + (maxRadius - minRadius) * eased;

      // Masuk halus, lalu memudar sebelum mencapai batas luar.
      final fadeIn = (phase / 0.18).clamp(0.0, 1.0);
      final fadeOut = math.pow(1.0 - phase, 1.4).toDouble();
      final cadence = isSpeaking
          ? 0.84 + 0.16 * math.sin((progress * 2 + i * 0.33) * 2 * math.pi)
          : 1.0;
      final alpha = (baseAlpha * fadeIn * fadeOut * cadence * intensity)
          .clamp(0.0, 1.0);
      if (alpha <= 0.005) continue;

      final strokeWidth = (isProcessing ? 1.8 : 2.6) * (1.0 - phase * 0.45);
      final rect = Rect.fromCircle(center: center, radius: radius);

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;

      if (mode == AppMode.ai) {
        paint.shader = SweepGradient(
          colors: _aiWaveColors
              .map((c) => c.withValues(alpha: alpha))
              .toList(growable: false),
          transform: GradientRotation(progress * 2 * math.pi + i * 0.7),
        ).createShader(rect);
      } else {
        final color = _basicWaveColors[i % _basicWaveColors.length];
        paint.color = color.withValues(alpha: alpha);
      }

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SoundWavePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.intensity != intensity ||
      oldDelegate.status != status ||
      oldDelegate.mode != mode;
}
