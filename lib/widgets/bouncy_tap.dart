import 'package:flutter/material.dart';

import 'tactile_press.dart';

/// Backwards-compatible alias delegating to [TactilePress] (`0.97` over `110ms`,
/// [Curves.easeOutCubic], [HapticFeedback.lightImpact]).
class BouncyTap extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final bool enableHaptics;

  const BouncyTap({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
    this.enableHaptics = true,
  });

  @override
  Widget build(BuildContext context) {
    return TactilePress(
      onTap: onTap,
      pressedScale: pressedScale,
      enableHaptics: enableHaptics,
      child: child,
    );
  }
}
