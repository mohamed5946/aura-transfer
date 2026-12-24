import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:aura_core/aura_core.dart';

enum IslandVisualState { hidden, compact, expanded }

/// Level 1: In-App Dynamic Island positioned cleanly around the punch-hole cutout.
class AuraDynamicIsland extends StatelessWidget {
  final IslandVisualState state;
  final String title;
  final String metric;
  final bool isSuccess;
  final double progress;
  final VoidCallback onTap;
  final VoidCallback? onOpenTransfers;

  const AuraDynamicIsland({
    super.key,
    required this.state,
    required this.title,
    required this.metric,
    required this.isSuccess,
    required this.progress,
    required this.onTap,
    this.onOpenTransfers,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final double width = switch (state) {
      IslandVisualState.hidden => 20,
      IslandVisualState.compact => 246,
      IslandVisualState.expanded => 296,
    };
    final double height = switch (state) {
      IslandVisualState.hidden => 20,
      IslandVisualState.compact => 34,
      IslandVisualState.expanded => 84,
    };

    return Positioned(
      top: (topInset > 12 ? topInset - 10 : 8),
      left: 0,
      right: 0,
      child: Center(
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 420),
            curve: AuraMotion.springPop,
            width: width,
            height: height,
            padding: state == IslandVisualState.hidden
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF070A12),
              borderRadius: BorderRadius.circular(
                state == IslandVisualState.expanded ? 26 : 999,
              ),
              border: Border.all(
                color: AuraColors.cyan.withValues(
                  alpha: state == IslandVisualState.hidden ? 0.0 : 0.30,
                ),
              ),
              boxShadow: state == IslandVisualState.hidden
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
              opacity: state == IslandVisualState.hidden ? 0.0 : 1.0,
              child: state == IslandVisualState.hidden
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

/// Level 2: System-wide Overlay Pill that stays alive around the camera outside Aura.
class OverlayDynamicIslandWidget extends StatefulWidget {
  const OverlayDynamicIslandWidget({super.key});

  @override
  State<OverlayDynamicIslandWidget> createState() =>
      _OverlayDynamicIslandWidgetState();
}

class _OverlayDynamicIslandWidgetState
    extends State<OverlayDynamicIslandWidget> {
  String _title = 'Aura Transfer';
  String _metric = 'Active';
  double _progress = 0.0;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen((data) {
      if (data is Map) {
        setState(() {
          _title = (data['title'] ?? _title).toString();
          _metric = (data['metric'] ?? _metric).toString();
          _progress = ((data['progress'] as num?)?.toDouble()) ?? _progress;
        });
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Center(
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF070A12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AuraColors.cyan.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.radar_rounded, color: AuraColors.cyan, size: 15),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _metric,
                style: const TextStyle(
                    color: AuraColors.cyan,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
