import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/grocery_item.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/tactile_press.dart';

class GroceryListScreen extends StatelessWidget {
  const GroceryListScreen({super.key});

  Future<void> _showAddItemDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final amtCtrl = TextEditingController(text: '1');
    String aisle = 'Produce';

    const aisles = [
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Add Grocery Item'),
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
                    DropdownMenuItem(value: a, child: Text(a)),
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
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Groceries', style: theme.textTheme.displaySmall),
                      if (items.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '${app.uncheckedGroceryCount} remaining',
                          style: AppTheme.tabular(theme.textTheme.bodySmall),
                        ),
                      ],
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
                TactilePress(
                  onTap: () => _showAddItemDialog(context),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.add_rounded, color: Colors.white, size: 21),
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
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 120),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: AppTheme.editorialCard(context, radius: 18),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      size: 26,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Your Grocery List Is Empty',
                      style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 6),
                  Text(
                    'Add unchecked ingredients from any recipe or add items manually.',
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TactilePress(
                    onTap: () => _showAddItemDialog(context),
                    child: FilledButton(
                      onPressed: () => _showAddItemDialog(context),
                      child: const Text('Add Grocery Item'),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 128),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                for (final aisle in aisles) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 8, left: 2),
                    child: Text(
                      aisle.toUpperCase(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        letterSpacing: 1.0,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  for (final item in grouped[aisle]!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Dismissible(
                        key: ValueKey(item.id),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) => app.removeGroceryItem(item.id),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.error.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: theme.colorScheme.error,
                          ),
                        ),
                        child: TactilePress(
                          onTap: () => app.toggleGroceryItem(item.id),
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 200),
                            opacity: item.isChecked ? 0.52 : 1.0,
                            child: Container(
                              decoration: AppTheme.editorialCard(
                                context,
                                radius: 14,
                                elevated: false,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    curve: Curves.easeOutCubic,
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: item.isChecked
                                          ? theme.colorScheme.secondary
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: item.isChecked
                                            ? theme.colorScheme.secondary
                                            : theme.colorScheme.outlineVariant,
                                        width: 1.4,
                                      ),
                                    ),
                                    child: item.isChecked
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 15,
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
                                            fontWeight: FontWeight.w500,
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
                                  Text(
                                    item.amountDisplay,
                                    style: AppTheme.tabular(
                                      theme.textTheme.labelMedium?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w600,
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
