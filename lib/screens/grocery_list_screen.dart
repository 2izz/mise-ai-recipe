import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/grocery_item.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/kawaii_doodles.dart';

class GroceryListScreen extends StatelessWidget {
  const GroceryListScreen({super.key});

  String _aisleEmoji(String aisle) {
    final a = aisle.toLowerCase();
    if (a.contains('produce')) return '🥕';
    if (a.contains('meat') || a.contains('seafood')) return '🥩';
    if (a.contains('dairy')) return '🥛';
    if (a.contains('baking')) return '🧁';
    if (a.contains('spice')) return '🧂';
    if (a.contains('international')) return '🥢';
    return '🥫';
  }

  Future<void> _showAddItemDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final amtCtrl = TextEditingController(text: '1');
    String aisle = 'Produce';

    final aisles = [
      'Produce',
      'Meat & Seafood',
      'Dairy',
      'Baking',
      'Pantry',
      'International',
      'Spices',
    ];

    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: const Text('Add Grocery Item 🧺'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Item name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                decoration: const InputDecoration(labelText: 'Amount (e.g. 250 g)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: aisle,
                decoration: const InputDecoration(labelText: 'Aisle'),
                items: [
                  for (final a in aisles)
                    DropdownMenuItem(value: a, child: Text('${_aisleEmoji(a)} $a')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => aisle = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (added == true && nameCtrl.text.trim().isNotEmpty && context.mounted) {
      await AppStateScope.read(context).addCustomGroceryItem(
        name: nameCtrl.text.trim(),
        amountDisplay: amtCtrl.text.trim(),
        aisle: aisle,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final theme = Theme.of(context);
    final items = app.groceryItems;
    final hasChecked = items.any((e) => e.isChecked);

    final grouped = <String, List<GroceryItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.aisle, () => []).add(item);
    }
    final aisles = grouped.keys.toList()..sort();

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MARKET BASKET 🧺',
                        style: theme.textTheme.labelMedium?.copyWith(
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w800,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('Grocery List', style: theme.textTheme.displaySmall),
                    ],
                  ),
                ),
                if (hasChecked)
                  TextButton(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      app.clearCheckedGroceryItems();
                    },
                    child: const Text('Clear Done'),
                  ),
                BouncyTap(
                  onTap: () => _showAddItemDialog(context),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: AppTheme.bentoDecoration(
                      context,
                      color: theme.colorScheme.primary,
                      borderColor: AppTheme.coralDeep,
                      lipColor: AppTheme.coralDeep,
                      radius: 16,
                      bottomDepth: 3,
                    ),
                    child: const Icon(Icons.add_rounded, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 16, 32, 120),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const KawaiiEmptyDoodle(
                    kind: DoodleKind.emptyBasket,
                    size: 124,
                  ),
                  const SizedBox(height: 14),
                  Text('Your basket is cozy & empty!',
                      style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 6),
                  Text(
                    'Open any recipe and tap "Add to List" for unchecked ingredients, or toss an item in manually.',
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  BouncyTap(
                    onTap: () => _showAddItemDialog(context),
                    child: FilledButton.icon(
                      onPressed: () => _showAddItemDialog(context),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add Grocery Item'),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 128),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                for (final aisle in aisles) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 8, left: 4),
                    child: Text(
                      '${_aisleEmoji(aisle)}  ${aisle.toUpperCase()}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        letterSpacing: 0.9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  for (final item in grouped[aisle]!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Dismissible(
                        key: ValueKey(item.id),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) => app.removeGroceryItem(item.id),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          decoration: BoxDecoration(
                            color: AppTheme.coral.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppTheme.coral,
                          ),
                        ),
                        child: BouncyTap(
                          pressedScale: 0.98,
                          onTap: () => app.toggleGroceryItem(item.id),
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 220),
                            opacity: item.isChecked ? 0.54 : 1.0,
                            child: Container(
                              decoration: AppTheme.bentoDecoration(
                                context,
                                radius: 22,
                                bottomDepth: 3,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutBack,
                                    width: 26,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      color: item.isChecked
                                          ? AppTheme.matcha
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(
                                        color: item.isChecked
                                            ? AppTheme.matchaDeep
                                            : theme.colorScheme.outlineVariant,
                                        width: 1.8,
                                      ),
                                    ),
                                    child: item.isChecked
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 16,
                                            color: Colors.white,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            decoration: item.isChecked
                                                ? TextDecoration.lineThrough
                                                : TextDecoration.none,
                                          ),
                                        ),
                                        if (item.recipeTitle != null)
                                          Text(
                                            item.recipeTitle!,
                                            style: theme.textTheme.bodySmall,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      item.amountDisplay,
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ]),
            ),
          ),
      ],
    );
  }
}
