import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/chip_assistant_sheet.dart';
import '../widgets/floating_timer_bar.dart';
import '../widgets/tactile_press.dart';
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
    HapticFeedback.lightImpact();
    showRecipeImportModal(context, initialSharedPayload: sharedPayload);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);

    // If a video link/text arrived from the phone's Share menu, launch the importer.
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

            // Persistent Floating Timer Pill Bar right above the bottom bar
            Positioned(
              left: 0,
              right: 0,
              bottom: 84,
              child: FloatingTimerBar(timerManager: app.timerManager),
            ),

            // Draggable Peeking Side-Edge Mascot ("Chip") -> opens "Ask Chip" chat
            const PeekingChipOverlay(),

            // Refined Editorial iOS Bottom Navigation Bar
            Positioned(
              left: 16,
              right: 16,
              bottom: 12,
              child: SafeArea(
                top: false,
                child: _EditorialBottomBar(
                  selectedIndex: _tabIndex,
                  groceryBadgeCount: app.uncheckedGroceryCount,
                  onSelectTab: (idx) {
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

class _EditorialBottomBar extends StatelessWidget {
  final int selectedIndex;
  final int groceryBadgeCount;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onImportTap;

  const _EditorialBottomBar({
    required this.selectedIndex,
    required this.groceryBadgeCount,
    required this.onSelectTab,
    required this.onImportTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: AppTheme.editorialCard(context, radius: 22),
      child: Row(
        children: [
          Expanded(
            child: _NavItem(
              icon: Icons.menu_book_outlined,
              activeIcon: Icons.menu_book_rounded,
              label: 'Recipes',
              selected: selectedIndex == 0,
              onTap: () => onSelectTab(0),
            ),
          ),
          Expanded(
            child: _NavItem(
              icon: Icons.favorite_border_rounded,
              activeIcon: Icons.favorite_rounded,
              label: 'Favorites',
              selected: selectedIndex == 1,
              onTap: () => onSelectTab(1),
            ),
          ),
          // Center Terracotta + Import Action
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: TactilePress(
              onTap: onImportTap,
              child: Tooltip(
                message: 'Import Recipe',
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: _NavItem(
              icon: Icons.shopping_bag_outlined,
              activeIcon: Icons.shopping_bag_rounded,
              label: 'Groceries',
              selected: selectedIndex == 2,
              badgeCount: groceryBadgeCount,
              onTap: () => onSelectTab(2),
            ),
          ),
          Expanded(
            child: _NavItem(
              icon: Icons.tune_outlined,
              activeIcon: Icons.tune_rounded,
              label: 'Settings',
              selected: selectedIndex == 3,
              onTap: () => onSelectTab(3),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeColor = theme.colorScheme.primary;
    final inactiveColor = theme.colorScheme.onSurface.withValues(alpha: 0.48);

    return TactilePress(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badgeCount > 0,
              backgroundColor: theme.colorScheme.primary,
              textColor: Colors.white,
              label: Text('$badgeCount'),
              child: Icon(
                selected ? activeIcon : icon,
                size: 21,
                color: selected ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? activeColor : inactiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
