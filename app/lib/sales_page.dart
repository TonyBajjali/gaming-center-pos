import 'package:flutter/material.dart';

import 'app_state.dart';
import 'widgets.dart';

/// Shared layout of the station and product pages: pick a customer on the
/// left, then something to sell from the grid on the right.
class SalesPage extends StatefulWidget {
  final AppState appState;
  final String title;
  final List<Widget> actions;
  final String searchHint;

  /// Builds the right side for the search text and number of columns.
  final Widget Function(BuildContext context, String query, int columns)
  gridBuilder;

  const SalesPage({
    super.key,
    required this.appState,
    required this.title,
    this.actions = const [],
    required this.searchHint,
    required this.gridBuilder,
  });

  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends State<SalesPage> {
  final _customerSearch = TextEditingController();
  final _itemSearch = TextEditingController();

  AppState get _state => widget.appState;

  @override
  void dispose() {
    _customerSearch.dispose();
    _itemSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _state,
    builder: (context, _) => Container(
      color: Colors.black.withValues(alpha: .85),
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 12),
              ...widget.actions,
              const Spacer(),
              _selectedCustomer(),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SearchField(
                  controller: _customerSearch,
                  hint: 'Search customer (name / phone)...',
                  onChanged: () => setState(() {}),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: SearchField(
                  controller: _itemSearch,
                  hint: widget.searchHint,
                  onChanged: () => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final query = _itemSearch.text.trim().toLowerCase();
                Widget grid(int columns) => Expanded(
                  child: widget.gridBuilder(context, query, columns),
                );
                if (c.maxWidth < 980) {
                  return Column(
                    children: [
                      SizedBox(height: 200, child: _customers()),
                      const SizedBox(height: 14),
                      grid(c.maxWidth >= 700 ? 3 : 2),
                    ],
                  );
                }
                return Row(
                  children: [
                    SizedBox(width: 330, child: _customers()),
                    const SizedBox(width: 14),
                    grid(c.maxWidth >= 1400 ? 5 : 4),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget _selectedCustomer() {
    final selected = _state.selectedCustomer;
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.person, color: Colors.white70, size: 18),
          const SizedBox(width: 8),
          Text(
            selected?.name ?? 'No customer selected',
            style: const TextStyle(color: Colors.white),
          ),
          if (selected != null) ...[
            const SizedBox(width: 10),
            InkWell(
              onTap: () => _state.selectCustomer(null),
              child: const Icon(Icons.close, color: Colors.white70, size: 18),
            ),
          ],
        ],
      ),
    );
  }

  Widget _customers() {
    final q = _customerSearch.text.trim().toLowerCase();
    final customers = _state.customers
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              c.phone.toLowerCase().contains(q),
        )
        .toList();
    return Panel(
      radius: 16,
      padding: const EdgeInsets.all(10),
      child: customers.isEmpty
          ? const Center(
              child: Text(
                'No customers',
                style: TextStyle(color: Colors.white70),
              ),
            )
          : ListView.builder(
              itemCount: customers.length,
              itemBuilder: (context, i) => _customerTile(customers[i]),
            ),
    );
  }

  Widget _customerTile(Customer c) {
    final selected = _state.selectedCustomer?.id == c.id;
    Color highlight(double alpha) => selected
        ? Colors.lightBlueAccent.withValues(alpha: alpha)
        : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // Its own Material, so that hover and tap effects show.
      child: Material(
        color: highlight(.18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: highlight(.6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.person, color: Colors.white70),
          title: Text(c.name, style: const TextStyle(color: Colors.white)),
          subtitle: Text(
            c.phone,
            style: const TextStyle(color: Colors.white70),
          ),
          onTap: () => _state.selectCustomer(c),
        ),
      ),
    );
  }
}

/// The grid of cards on the right side.
class SalesGrid extends StatelessWidget {
  final int columns;
  final int itemCount;
  final String emptyText;
  final IndexedWidgetBuilder itemBuilder;

  const SalesGrid({
    super.key,
    required this.columns,
    required this.itemCount,
    required this.emptyText,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) => itemCount == 0
      ? Center(
          child: Text(
            emptyText,
            style: const TextStyle(color: Colors.white70, fontSize: 20),
          ),
        )
      : GridView.builder(
          itemCount: itemCount,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            childAspectRatio: 1.12,
          ),
          itemBuilder: itemBuilder,
        );
}

/// A card with a large icon, a name and some lines below it.
class SalesCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String name;
  final List<Widget> details;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  const SalesCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.name,
    required this.details,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Panel(
              radius: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Panel(
                      radius: 14,
                      padding: EdgeInsets.zero,
                      child: Center(
                        child: FittedBox(
                          child: Icon(icon, size: 64, color: iconColor),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  ...details,
                ],
              ),
            ),
          ),
        ),
      ),
      if (onEdit != null)
        Positioned(
          top: 16,
          right: 16,
          child: IconButton.filledTonal(
            tooltip: 'Edit $name',
            onPressed: onEdit,
            icon: const Icon(Icons.edit, size: 18),
          ),
        ),
    ],
  );
}

/// One line of a [SalesCard].
class CardLine extends StatelessWidget {
  final String text;
  final Color color;

  const CardLine(this.text, {super.key, this.color = Colors.white70});

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(color: color, fontWeight: FontWeight.w600),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}
