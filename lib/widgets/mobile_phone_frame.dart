import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Centers the mobile-first app inside a refined 430px phone container when
/// viewed on wide desktop viewports (> 520px). On phones it renders full-bleed.
class MobilePhoneFrame extends StatelessWidget {
  final Widget child;
  static const double maxPhoneWidth = 430;
  static const double desktopBreakpoint = 520;

  const MobilePhoneFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (mq.size.width <= desktopBreakpoint) {
      return child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final frameHeight = (mq.size.height - 48).clamp(620.0, 900.0);

    return ColoredBox(
      color: isDark ? const Color(0xFF0C0B0A) : const Color(0xFFF0ECE6),
      child: Center(
        child: Container(
          key: const Key('desktop_mobile_phone_frame'),
          width: maxPhoneWidth,
          height: frameHeight,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0A0908) : AppTheme.espressoInk,
            borderRadius: BorderRadius.circular(46),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
                blurRadius: 40,
                offset: const Offset(0, 18),
              ),
            ],
            border: Border.all(
              color: isDark ? AppTheme.hairlineDark : Colors.white.withValues(alpha: 0.7),
              width: 1.5,
            ),
          ),
          padding: const EdgeInsets.all(10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: MediaQuery(
              data: mq.copyWith(
                size: Size(maxPhoneWidth - 20, frameHeight - 20),
                padding: const EdgeInsets.only(top: 16, bottom: 8),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
