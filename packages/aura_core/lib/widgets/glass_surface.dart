import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/aura_theme.dart';

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 18,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0x8F1E293B)
                : const Color(0xD6FFFFFF),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.white.withValues(alpha: 0.85),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.06),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return card;
    return SpringTap(onTap: onTap!, child: card);
  }
}

/// Spring-physics tactile scale button (Apple-inspired press feel).
class SpringTap extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const SpringTap({super.key, required this.child, required this.onTap});

  @override
  State<SpringTap> createState() => _SpringTapState();
}

class _SpringTapState extends State<SpringTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: AuraMotion.fast,
        curve: AuraMotion.springPop,
        child: widget.child,
      ),
    );
  }
}

/// Glowing Cobalt-to-Cyan circular progress halo with subtle pulsing radar rings.
class AuraProgressHalo extends StatefulWidget {
  final double progress; // 0.0 - 1.0
  final double size;
  final String headline;
  final String speedText;
  final String caption;
  final bool pulsing;

  const AuraProgressHalo({
    super.key,
    required this.progress,
    this.size = 220,
    required this.headline,
    required this.speedText,
    required this.caption,
    this.pulsing = true,
  });

  @override
  State<AuraProgressHalo> createState() => _AuraProgressHaloState();
}

class _AuraProgressHaloState extends State<AuraProgressHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.pulsing)
            AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) => CustomPaint(
                size: Size.square(widget.size),
                painter: _RadarPainter(
                  phase: _pulseCtrl.value,
                  color: isDark ? AuraColors.cyan : AuraColors.cobalt,
                ),
              ),
            ),
          TweenAnimationBuilder<double>(
            tween: Tween(end: widget.progress),
            duration: const Duration(milliseconds: 140),
            builder: (_, val, __) => CustomPaint(
              size: Size.square(widget.size),
              painter: _RingPainter(
                progress: val,
                trackColor: isDark
                    ? Colors.white.withValues(alpha: 0.09)
                    : Colors.black.withValues(alpha: 0.07),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.headline,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              Text(
                widget.speedText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? AuraColors.cyan : AuraColors.cobalt,
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                width: widget.size * 0.68,
                child: Text(
                  widget.caption,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final double phase;
  final Color color;
  _RadarPainter({required this.phase, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (int i = 0; i < 3; i++) {
      final p = (phase + i / 3) % 1.0;
      final radius = (size.width * 0.36) + (size.width * 0.24 * p);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = color.withValues(alpha: (1.0 - p) * 0.25);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) => old.phase != phase;
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  _RingPainter({required this.progress, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.width / 2) - 10;
    const stroke = 9.0;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final gradPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 3 * math.pi / 2,
        colors: [AuraColors.cobalt, AuraColors.cyan, AuraColors.cobalt],
      ).createShader(rect);

    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      gradPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}
