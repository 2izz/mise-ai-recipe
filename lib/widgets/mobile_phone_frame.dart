import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Centers the mobile-first app inside a sleek rounded 430px phone showcase
/// container with a cozy ambient café backdrop whenever opened on wide
/// desktop/web screens (> 520px). On phones it renders full-bleed with zero overhead.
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
      color: isDark ? const Color(0xFF14100E) : const Color(0xFFF6E9DA),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Soft ambient café pastel blobs in the backdrop
          Positioned(
            top: -90,
            left: -60,
            child: _AmbientBlob(
              size: 320,
              color: AppTheme.coral.withValues(alpha: isDark ? 0.11 : 0.16),
            ),
          ),
          Positioned(
            bottom: -100,
            right: -60,
            child: _AmbientBlob(
              size: 360,
              color: AppTheme.butter.withValues(alpha: isDark ? 0.08 : 0.22),
            ),
          ),
          Positioned(
            top: mq.size.height * 0.35,
            right: mq.size.width * 0.08,
            child: _AmbientBlob(
              size: 210,
              color: AppTheme.matcha.withValues(alpha: isDark ? 0.08 : 0.16),
            ),
          ),

          // Centered rounded 430px phone showcase container
          Center(
            child: Container(
              key: const Key('desktop_mobile_phone_frame'),
              width: maxPhoneWidth,
              height: frameHeight,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0E0B0A) : const Color(0xFF33261F),
                borderRadius: BorderRadius.circular(48),
                boxShadow: [
                  BoxShadow(
                    color: (isDark ? Colors.black : const Color(0xFF5A402E))
                        .withValues(alpha: isDark ? 0.55 : 0.22),
                    blurRadius: 42,
                    spreadRadius: 4,
                    offset: const Offset(0, 20),
                  ),
                ],
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF473B34)
                      : const Color(0xFFFFF9F2).withValues(alpha: 0.7),
                  width: 3,
                ),
              ),
              padding: const EdgeInsets.all(10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(38),
                child: MediaQuery(
                  data: mq.copyWith(
                    size: Size(maxPhoneWidth - 20, frameHeight - 20),
                    padding: const EdgeInsets.only(top: 18, bottom: 8),
                  ),
                  child: Stack(
                    children: [
                      child,
                      // Subtle phone top notch / dynamic island pill
                      Positioned(
                        top: 6,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 86,
                              height: 16,
                              decoration: BoxDecoration(
                                color: (isDark
                                        ? Colors.black
                                        : const Color(0xFF2B201A))
                                    .withValues(alpha: 0.82),
                                borderRadius: BorderRadius.circular(99),
                              ),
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
        ],
      ),
    );
  }
}

class _AmbientBlob extends StatelessWidget {
  final double size;
  final Color color;

  const _AmbientBlob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
      ),
    );
  }
}
