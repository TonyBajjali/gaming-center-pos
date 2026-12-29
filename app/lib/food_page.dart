import 'package:flutter/material.dart';

import 'app_state.dart';
import 'format.dart';
import 'sales_page.dart';
import 'widgets.dart';

/// The categories the server accepts.
const Map<String, String> productCategories = {
  'drink': 'Drink',
  'snack': 'Snack',
  'other': 'Other',
};

/// Products for sale. A tap puts one unit on the selected customer's order.
class FoodPage extends StatefulWidget {
  final AppState appState;

  const FoodPage({super.key, required this.appState});

  @override
  State<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends State<FoodPage> {
  AppState get _state => widget.appState;

  @override
  void initState() {
    super.initState();
    _state.ensureOrdersLoaded();
    _state.ensureFoodsLoaded();
  }

  Future<void> _add(FoodItem food) async {
    final error = await _state.addFoodToSelectedCustomer(food);
    if (mounted) {
      showSnack(
        context,
        error ?? 'Added ${food.name} (${fmtMoney(food.price)})',
      );
    }
  }

  Future<void> _edit([FoodItem? food]) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _FoodDialog(appState: _state, food: food),
    );
    if (message != null && mounted) showSnack(context, message);
  }

  @override
  Widget build(BuildContext context) => SalesPage(
    appState: _state,
    title: 'Food & Drinks',
    searchHint: 'Search product or category...',
    actions: [
      if (_state.isCurrentUserAdmin)
        ElevatedButton.icon(
          onPressed: _edit,
          icon: const Icon(Icons.add),
          label: const Text('Add product'),
        ),
    ],
    gridBuilder: (context, query, columns) {
      if (!_state.foodsLoaded) {
        return const Center(child: CircularProgressIndicator());
      }
      final foods = _state.foods
          .where(
            (f) =>
                f.name.toLowerCase().contains(query) ||
                (f.category ?? '').contains(query),
          )
          .toList();
      return SalesGrid(
        columns: columns,
        itemCount: foods.length,
        emptyText: 'No products found.',
        itemBuilder: (context, i) {
          final f = foods[i];
          final low = f.quantity <= 5;
          return SalesCard(
            icon: f.category == 'drink' ? Icons.local_drink : Icons.fastfood,
            iconColor: f.quantity == 0 ? Colors.white24 : Colors.white70,
            name: f.name,
            onTap: () => _add(f),
            onEdit: _state.isCurrentUserAdmin ? () => _edit(f) : null,
            details: [
              CardLine(fmtMoney(f.price)),
              CardLine(
                f.quantity == 0 ? 'OUT OF STOCK' : '${f.quantity} in stock',
                color: low ? Colors.orangeAccent : Colors.white54,
              ),
            ],
          );
        },
      );
    },
  );
}

/// Adds or edits a product. Closes with the message to show, or null.
class _FoodDialog extends StatefulWidget {
  final AppState appState;
  final FoodItem? food;

  const _FoodDialog({required this.appState, required this.food});

  @override
  State<_FoodDialog> createState() => _FoodDialogState();
}

class _FoodDialogState extends State<_FoodDialog> {
  late final _name = TextEditingController(text: widget.food?.name);
  late final _price = TextEditingController(
    text: widget.food?.price.toStringAsFixed(2),
  );
  late final _stock = TextEditingController(
    text: '${widget.food?.quantity ?? 0}',
  );
  late String _category = productCategories.containsKey(widget.food?.category)
      ? widget.food!.category!
      : productCategories.keys.first;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _stock.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action, String done) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    if (error == null) return Navigator.pop(context, done);
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = parseMoney(_price.text);
    final stock = int.tryParse(_stock.text.trim());
    if (name.isEmpty) return setState(() => _error = 'A name is required.');
    if (price == null || price <= 0) {
      return setState(() => _error = 'Enter a valid price.');
    }
    if (stock == null || stock < 0) {
      return setState(() => _error = 'Enter the number of units in stock.');
    }
    final food = widget.food;
    await _run(
      () => food == null
          ? widget.appState.addFood(
              name: name,
              price: price,
              category: _category,
              quantity: stock,
            )
          : widget.appState.updateFood(
              foodId: food.id,
              name: name,
              price: price,
              category: _category,
              // Untouched stock is not sent: it may have changed meanwhile.
              quantity: stock == food.quantity ? null : stock,
            ),
      'Saved "$name" (${fmtMoney(price)})',
    );
  }

  Future<void> _delete(FoodItem food) async {
    final ok = await confirm(
      context,
      title: 'Delete ${food.name}?',
      message: 'It can no longer be sold. Past orders keep it.',
      action: 'Delete',
    );
    if (ok && mounted) {
      await _run(
        () => widget.appState.deleteFood(food.id),
        'Deleted "${food.name}"',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final food = widget.food;
    return AlertDialog(
      title: Text(food == null ? 'Add product' : 'Edit product'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Price',
                hintText: 'e.g. 12.5 or 12,5',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _stock,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Units in stock'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final MapEntry(:key, :value) in productCategories.entries)
                  DropdownMenuItem(value: key, child: Text(value)),
              ],
              onChanged: (value) => _category = value!,
            ),
            ErrorLine(_error),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (food != null)
          TextButton.icon(
            onPressed: _busy ? null : () => _delete(food),
            icon: const Icon(Icons.delete, color: Colors.redAccent),
            label: const Text(
              'Delete',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: Text(food == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
