import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/floating_timer_bar.dart';
import 'grocery_list_screen.dart';
import 'home_screen.dart';
import 'import_modal.dart';
import 'settings_screen.dart';

class MainShell extends StatefulWidget {
  final VoidCallback? onReplaySplash;

  const MainShell({super.key, this.onReplaySplash});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;

  void _openImportModal({String? sharedPayload}) {
    HapticFeedback.mediumImpact();
    showRecipeImportModal(context, initialSharedPayload: sharedPayload);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);

    // If a video link/text arrived from the phone's Share menu, launch the importer!
    if (app.pendingSharePayload != null) {
      final payload = app.consumePendingSharePayload();
      if (payload != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openImportModal(sharedPayload: payload);
        });
      }
    }

    final screens = [
      HomeScreen(onOpenImport: () => _openImportModal()),
      HomeScreen(onOpenImport: () => _openImportModal(), favoritesOnly: true),
      const GroceryListScreen(),
      SettingsScreen(
        onSimulateShare: (url) => _openImportModal(sharedPayload: url),
        onReplaySplash: widget.onReplaySplash,
      ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            IndexedStack(index: _tabIndex, children: screens),

            // Persistent Floating Timer Pill Bar right above the capsule navbar
            Positioned(
              left: 0,
              right: 0,
              bottom: 94,
              child: FloatingTimerBar(timerManager: app.timerManager),
            ),

            // Cozy Floating Rounded Capsule Navbar with Glowing Center + Import Button
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: SafeArea(
                top: false,
                child: _FloatingCapsuleNavbar(
                  selectedIndex: _tabIndex,
                  groceryBadgeCount: app.uncheckedGroceryCount,
                  onSelectTab: (idx) {
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = idx);
                  },
                  onImportTap: () => _openImportModal(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingCapsuleNavbar extends StatelessWidget {
  final int selectedIndex;
  final int groceryBadgeCount;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onImportTap;

  const _FloatingCapsuleNavbar({
    required this.selectedIndex,
    required this.groceryBadgeCount,
    required this.onSelectTab,
    required this.onImportTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        // Capsule bar body
        Container(
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(34),
            border: Border.all(
              color: isDark ? AppTheme.mochaBorder : AppTheme.toastedBorder,
              width: 1.6,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.cardBottomLip(context),
                offset: const Offset(0, 4),
                blurRadius: 0,
              ),
              BoxShadow(
                color: (isDark ? Colors.black : const Color(0xFF7B5B43))
                    .withValues(alpha: isDark ? 0.42 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: _NavPillItem(
                  icon: Icons.menu_book_rounded,
                  label: 'Library',
                  selected: selectedIndex == 0,
                  onTap: () => onSelectTab(0),
                ),
              ),
              Expanded(
                child: _NavPillItem(
                  icon: Icons.favorite_rounded,
                  label: 'Faves',
                  selected: selectedIndex == 1,
                  onTap: () => onSelectTab(1),
                ),
              ),
              // Center spacer for glowing + Import button
              const SizedBox(width: 72),
              Expanded(
                child: _NavPillItem(
                  icon: Icons.shopping_basket_rounded,
                  label: 'List',
                  selected: selectedIndex == 2,
                  badgeCount: groceryBadgeCount,
                  onTap: () => onSelectTab(2),
                ),
              ),
              Expanded(
                child: _NavPillItem(
                  icon: Icons.tune_rounded,
                  label: 'Settings',
                  selected: selectedIndex == 3,
                  onTap: () => onSelectTab(3),
                ),
              ),
            ],
          ),
        ),

        // Glowing Center + Import Button
        Positioned(
          top: -16,
          child: BouncyTap(
            pressedScale: 0.9,
            onTap: onImportTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFF8282), AppTheme.coral],
                    ),
                    border: Border.all(
                      color: theme.colorScheme.surface,
                      width: 3,
                    ),
                    boxShadow: [
                      const BoxShadow(
                        color: AppTheme.coralDeep,
                        offset: Offset(0, 4),
                        blurRadius: 0,
                      ),
                      BoxShadow(
                        color: AppTheme.coral.withValues(alpha: 0.48),
                        blurRadius: 18,
                        spreadRadius: 1,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Import',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NavPillItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavPillItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeColor = theme.colorScheme.primary;
    final inactiveColor = theme.colorScheme.onSurface.withValues(alpha: 0.46);

    return BouncyTap(
      pressedScale: 0.92,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: 0.13)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badgeCount > 0,
              backgroundColor: AppTheme.coral,
              textColor: Colors.white,
              label: Text('$badgeCount'),
              child: Icon(
                icon,
                size: 22,
                color: selected ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? activeColor : inactiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
