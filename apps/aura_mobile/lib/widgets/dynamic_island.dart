import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/aura_live_updates.dart';
import 'package:aura_core/aura_core.dart';

enum IslandVisualState { hidden, compact, expanded }

/// In-App Dynamic Island anchored to the real camera cutout.
///
/// Android has no system Dynamic Island API for third-party apps, so the
/// island is drawn by Aura but positioned on the exact DisplayCutout
/// coordinates and expands from there. When hidden it draws NOTHING
/// (no fake dot).
class AuraDynamicIsland extends StatelessWidget {
  final IslandVisualState state;
  final String title;
  final String metric;
  final bool isSuccess;
  final double progress;
  final VoidCallback onTap;
  final VoidCallback? onOpenTransfers;
  final AuraCutout? cutout;

  const AuraDynamicIsland({
    super.key,
    required this.state,
    required this.title,
    required this.metric,
    required this.isSuccess,
    required this.progress,
    required this.onTap,
    this.onOpenTransfers,
    this.cutout,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final hidden = state == IslandVisualState.hidden;
    // Hidden: zero-size and fully transparent — no fake dot, ever.
    // The island expands from the camera cutout's own size/position.
    final double width = switch (state) {
      IslandVisualState.hidden => cutout?.width ?? 0,
      IslandVisualState.compact => 280,
      IslandVisualState.expanded => 320,
    };
    final double height = switch (state) {
      IslandVisualState.hidden => cutout?.height ?? 0,
      IslandVisualState.compact => 38,
      IslandVisualState.expanded => 88,
    };
    final double centerX = cutout?.centerX ?? media.size.width / 2;
    // v1.0.4: the old fallback put the island BELOW the camera
    // (padding.top + 7), which is exactly the detached pill Mohamed
    // photographed. A centre punch-hole sits vertically centred in
    // the status bar, so when Android does not report the cutout the
    // island centres on viewPadding.top / 2 and hugs the camera
    // instead of hanging under it.
    final double statusBar = media.viewPadding.top > 0
        ? media.viewPadding.top
        : media.padding.top;
    final double centerY = cutout?.centerY ??
        (statusBar > 12 ? statusBar / 2 : 20);
    // Safe clamps: num.clamp throws ArgumentError ("Invalid argument(s):
    // 8.0") when lower > upper, which happens on a zero/tiny first-frame
    // size. Guard every bound so the island can never throw while building.
    final double maxLeft = math.max(0.0, media.size.width - width - 8);
    final double left =
        (centerX - width / 2).clamp(math.min(8.0, maxLeft), maxLeft);
    final double top =
        (centerY - height / 2).clamp(0.0, math.max(0.0, media.size.height));

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 420),
      curve: AuraMotion.springPop,
      top: top,
      left: left,
      child: IgnorePointer(
        ignoring: hidden,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 420),
            curve: AuraMotion.springPop,
            width: width,
            height: height,
            padding: hidden
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: hidden ? Colors.transparent : const Color(0xFF070A12),
              borderRadius: BorderRadius.circular(
                state == IslandVisualState.expanded ? 26 : 999,
              ),
              border: Border.all(
                color: AuraColors.cyan.withValues(
                  alpha: hidden ? 0.0 : 0.30,
                ),
              ),
              boxShadow: hidden
                  ? const []
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
            ),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: hidden ? 0.0 : 1.0,
              child: hidden
                  ? const SizedBox.shrink()
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSuccess
                                    ? AuraColors.emeraldDark
                                    : AuraColors.cyan,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              metric,
                              style: const TextStyle(
                                color: AuraColors.cyan,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        if (state == IslandVisualState.expanded) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: progress.clamp(0.0, 1.0),
                                    minHeight: 5,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.14),
                                    valueColor: const AlwaysStoppedAnimation(
                                        AuraColors.cyan),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: onOpenTransfers,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: const Text(
                                    'Open',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

