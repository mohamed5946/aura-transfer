import 'package:flutter/material.dart';

/// Staggered fade-and-slide entrance, first entry only: once visible the
/// item stays visible in both scroll directions (no refresh feeling).
class StaggeredItem extends StatefulWidget {
  final int index;
  final Widget child;
  const StaggeredItem({super.key, required this.index, required this.child});

  static final Set<String> _seen = {};

  @override
  State<StaggeredItem> createState() => _StaggeredItemState();
}

class _StaggeredItemState extends State<StaggeredItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final bool _animate;

  @override
  void initState() {
    super.initState();
    final key = widget.key?.toString() ?? 'idx_${widget.index}';
    _animate = !StaggeredItem._seen.contains(key);
    StaggeredItem._seen.add(key);
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    if (_animate) {
      Future.delayed(Duration(milliseconds: 45 * (widget.index % 12)), () {
        if (mounted) _ctrl.forward();
      });
    } else {
      _ctrl.value = 1;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(curve),
        child: widget.child,
      ),
    );
  }
}
