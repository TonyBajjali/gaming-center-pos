import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_state.dart';
import 'services/api_client.dart';
import 'widgets.dart';

class CustomersPage extends StatefulWidget {
  final AppState appState;
  const CustomersPage({super.key, required this.appState});

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    try {
      await widget.appState.ensureCustomersLoaded();
    } catch (e) {
      debugPrint('Failed to load customers page data: $e');
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // ---------- helpers ----------
  String _fmt(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return "${local.year}-${two(local.month)}-${two(local.day)}  ${two(local.hour)}:${two(local.minute)}";
  }

  String _fmtLeft(Duration d) {
    final total = d.inSeconds;
    final safe = total < 0 ? 0 : total;
    final m = (safe ~/ 60).toString();
    final s = (safe % 60).toString().padLeft(2, '0');
    return "$m:$s";
  }

  String _sanitizePhone(String raw) {
    final txt = raw.trim();
    if (txt.startsWith('+')) {
      final digits = txt.substring(1).replaceAll(RegExp(r'[^0-9]'), '');
      return '+$digits';
    }
    return txt.replaceAll(RegExp(r'[^0-9]'), '');
  }

  bool _isValidPhone(String value) {
    final p = _sanitizePhone(value);
    final digits = p.startsWith('+') ? p.substring(1) : p;
    if (digits.isEmpty) return false;
    if (digits.length < 7 || digits.length > 15) return false;
    return RegExp(r'^[0-9]+$').hasMatch(digits);
  }

  String _digitsOnly(String s) => s.replaceAll(RegExp(r'\D'), '');

  // ---------- theme-ish helpers ----------
  static const _bg = Color(0xFF1E1E1E);
  static const _panel = Color(0xFF171718);
  static const _card = Color(0xFF1C1C1E);

  static const _accentBlue = Color(0xFF4FC3F7);
  static const _accentGreen = Color(0xFF6EE7B7);
  static const _accentOrange = Color(0xFFFFC857);
  static const _accentRed = Color(0xFFFF5C5C);

  InputDecoration _searchDeco() => InputDecoration(
    hintText: "Search name / phone / notes...",
    hintStyle: const TextStyle(color: Colors.white54),
    prefixIcon: const Icon(Icons.search, color: Colors.white70),
    filled: true,
    fillColor: Colors.white10,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
  );

  InputDecoration _dialogSearchDeco() => InputDecoration(
    hintText: "Search deleted name / phone / notes...",
    hintStyle: const TextStyle(color: Colors.white54),
    prefixIcon: const Icon(Icons.search, color: Colors.white70),
    filled: true,
    fillColor: Colors.white10,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
  );

  Widget _chip({
    required IconData icon,
    required String text,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.92),
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag({
    required String text,
    required Color bg,
    required Color fg,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: fg, size: 14),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  // ---------- dialogs ----------

  Future<void> _confirmDeleteForever(Customer c) async {
    final hasOngoing = await widget.appState.customerHasOngoingOrder(c.id);
    if (!mounted) return;
    if (hasOngoing) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Can't delete '${c.name}' because they have an ongoing order. Checkout/cancel the order first.",
          ),
          duration: const Duration(milliseconds: 1800),
        ),
      );
      return;
    }

    final isAdmin = widget.appState.isCurrentUserAdmin;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isAdmin ? "Delete forever?" : "Hide from workers?",
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        content: Text(
          isAdmin
              ? "This will permanently delete '${c.name}'.\n\nThis cannot be undone."
              : "This will remove '${c.name}' from worker views on this device.\n\nAdmins will still see this customer in the recycle bin and can delete it forever.",
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              "Cancel",
              style: TextStyle(color: Colors.white70),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _accentRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              isAdmin ? "Delete" : "Hide",
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;

    if (isAdmin) {
      final err = await widget.appState.deleteCustomerForever(c.id);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err ?? "Customer deleted."),
          duration: const Duration(milliseconds: 1500),
        ),
      );
    } else {
      widget.appState.hideCustomerForWorkers(c.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Customer removed from worker views. Admins can still see it.",
          ),
          duration: Duration(milliseconds: 1500),
        ),
      );
    }
  }

  Future<void> _confirmDeleteAllRecycleBin() async {
    final isAdmin = widget.appState.isCurrentUserAdmin;

    final visibleRemoved = widget.appState.removedCustomers
        .where((c) => isAdmin || !c.hiddenFromWorkers)
        .toList();

    if (visibleRemoved.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isAdmin
              ? "Delete ALL recycled customers forever?"
              : "Hide all recycled customers from workers?",
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        content: Text(
          isAdmin
              ? "This will permanently delete ALL customers in the recycle bin.\n\nThis cannot be undone."
              : "This will remove ALL recycled customers from worker views.\n\nAdmins will still be able to see them and delete them forever.",
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              "Cancel",
              style: TextStyle(color: Colors.white70),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _accentRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              isAdmin ? "Delete All" : "Hide All",
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;

    if (isAdmin) {
      final err = await widget.appState.deleteAllRemovedCustomersForever();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err ?? "Recycle bin emptied."),
          duration: const Duration(milliseconds: 1500),
        ),
      );
    } else {
      widget.appState.hideAllRemovedCustomersForWorkers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Recycle bin cleared for workers. Admins can still see items.",
          ),
          duration: Duration(milliseconds: 1400),
        ),
      );
    }
  }

  void _addCustomerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String? error;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) => Dialog(
          backgroundColor: _panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Create Customer",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "Add a customer. You can remove by mistake for 20 minutes.",
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: "Customer Name",
                      labelStyle: const TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: Colors.white),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\+?[0-9]*$')),
                    ],
                    decoration: InputDecoration(
                      labelText: "Phone Number",
                      labelStyle: const TextStyle(color: Colors.white70),
                      hintText: "Digits only (example: 5550100)",
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (_) =>
                        error != null ? setLocal(() => error = null) : null,
                  ),
                  const SizedBox(height: 10),

                  TextField(
                    controller: notesCtrl,
                    style: const TextStyle(color: Colors.white),
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: "Notes (optional)",
                      labelStyle: const TextStyle(color: Colors.white70),
                      hintText: "Any extra details...",
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),

                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: _accentRed,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(
                          "Cancel",
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                      const Spacer(),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final n = nameCtrl.text.trim();
                          final p = _sanitizePhone(phoneCtrl.text);
                          final notes = notesCtrl.text.trim();

                          if (n.isEmpty || p.isEmpty) {
                            setLocal(
                              () => error = "Please enter name + phone.",
                            );
                            return;
                          }
                          if (!_isValidPhone(p)) {
                            setLocal(
                              () => error =
                                  "Phone must be digits only (7–15 digits).",
                            );
                            return;
                          }

                          if (n.length > 25) {
                            setLocal(
                              () => error =
                                  "Name is too long (max 25 characters).",
                            );
                            return;
                          }

                          setLocal(() => error = null);
                          final err = await widget.appState.addCustomer(
                            name: n,
                            phone: p,
                            notes: notes,
                          );

                          if (!context.mounted) return;

                          if (err != null) {
                            setLocal(() => error = err);
                            return;
                          }

                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text("Customer created."),
                              duration: Duration(milliseconds: 1100),
                            ),
                          );
                        },
                        icon: const Icon(Icons.person_add),
                        label: const Text(
                          "Create",
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color.fromARGB(
                            255,
                            255,
                            55,
                            55,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _editCustomerDialog(Customer c) {
    final bool isWorker = !widget.appState.isCurrentUserAdmin;

    final nameCtrl = TextEditingController(text: c.name);
    final phoneCtrl = TextEditingController(text: c.phone);
    final notesCtrl = TextEditingController(text: c.notes);
    String? error;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) => Dialog(
          backgroundColor: _panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Edit Customer",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: nameCtrl,
                    readOnly: isWorker,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: "Customer Name",
                      labelStyle: const TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  TextField(
                    controller: phoneCtrl,
                    readOnly: isWorker,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: Colors.white),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\+?[0-9]*$')),
                    ],
                    decoration: InputDecoration(
                      labelText: "Phone Number",
                      labelStyle: const TextStyle(color: Colors.white70),
                      hintText: "Digits only (7–15 digits)",
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (_) =>
                        error != null ? setLocal(() => error = null) : null,
                  ),

                  const SizedBox(height: 10),

                  TextField(
                    controller: notesCtrl,
                    style: const TextStyle(color: Colors.white),
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: "Notes (optional)",
                      labelStyle: const TextStyle(color: Colors.white70),
                      hintText: "Any extra details...",
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (_) =>
                        error != null ? setLocal(() => error = null) : null,
                  ),

                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: _accentRed,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(
                          "Cancel",
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                      const Spacer(),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final notes = notesCtrl.text.trim();

                          final String n = isWorker
                              ? c.name
                              : nameCtrl.text.trim();
                          final String p = isWorker
                              ? c.phone
                              : _sanitizePhone(phoneCtrl.text);

                          if (!isWorker) {
                            if (n.isEmpty || p.isEmpty) {
                              setLocal(
                                () => error = "Please enter name + phone.",
                              );
                              return;
                            }
                            if (!_isValidPhone(p)) {
                              setLocal(
                                () => error =
                                    "Phone must be digits only (7–15 digits).",
                              );
                              return;
                            }
                          }

                          setLocal(() => error = null);

                          final err = await widget.appState.updateCustomer(
                            customerId: c.id,
                            name: n,
                            phone: p,
                            notes: notes,
                          );

                          if (!context.mounted) return;

                          if (err != null) {
                            setLocal(() => error = err);
                            return;
                          }

                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                "Saved. You can undo this edit for 20 minutes.",
                              ),
                              duration: Duration(milliseconds: 1600),
                            ),
                          );
                        },
                        icon: const Icon(Icons.save),
                        label: const Text(
                          "Save",
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _viewCustomerDialog(Customer c) {
    // Read-only info popup (same style as edit dialog)
    final nameCtrl = TextEditingController(text: c.name);
    final phoneCtrl = TextEditingController(text: c.phone);
    final notesCtrl = TextEditingController(text: c.notes);
    final createdCtrl = TextEditingController(text: _fmt(c.createdAt));
    // final idCtrl = TextEditingController(text: c.id);

    Widget roField({
      required String label,
      required TextEditingController controller,
      int maxLines = 1,
    }) {
      return TextField(
        controller: controller,
        readOnly: true,
        style: const TextStyle(color: Colors.white),
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white70),
          filled: true,
          fillColor: Colors.white10,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      );
    }

    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Customer Details",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 14),
                roField(label: "Customer Name", controller: nameCtrl),
                const SizedBox(height: 10),
                roField(label: "Phone Number", controller: phoneCtrl),
                const SizedBox(height: 10),
                roField(
                  label: "Notes (optional)",
                  controller: notesCtrl,
                  maxLines: 3,
                ),
                const SizedBox(height: 10),
                roField(label: "Created", controller: createdCtrl),
                const SizedBox(height: 10),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        "Close",
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _removeCustomerMistake(Customer c) {
    final isAdmin = widget.appState.isCurrentUserAdmin;
    final left = widget.appState.removeTimeLeft(c);

    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          "Remove customer?",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
        ),
        content: Text(
          !isAdmin && left == null
              ? "Removal window expired."
              : isAdmin
              ? "This will move '${c.name}' to the recycle bin.\n\nAs an admin you can remove customers at any time.\nUndo restore is available for 20 minutes."
              : "This will move '${c.name}' to the recycle bin.\n\nTime left: ${_fmtLeft(left!)}\n\nAfter moving, you can UNDO the move from the recycle bin for 20 minutes.",
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              "Cancel",
              style: TextStyle(color: Colors.white70),
            ),
          ),
          ElevatedButton(
            onPressed: (!isAdmin && left == null)
                ? null
                : () async {
                    final hasOngoing = await widget.appState
                        .customerHasOngoingOrder(c.id);
                    if (!mounted) return;

                    if (hasOngoing) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            "Can't remove '${c.name}' because they have an ongoing order. Checkout/cancel the order first.",
                          ),
                          duration: const Duration(milliseconds: 1800),
                        ),
                      );
                      return;
                    }

                    widget.appState.markCustomerRemovedByMistake(c.id);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          "Moved to recycle bin. Undo available for 20 minutes.",
                        ),
                        duration: Duration(milliseconds: 1600),
                      ),
                    );
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: _accentRed,
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.white10,
              disabledForegroundColor: Colors.white38,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              "Remove",
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  /// Dialog to show customers that were deleted forever in the app
  /// but are still stored in the database (read-only).
  Future<void> _showDeletedFromDbDialog() async {
    final List<Customer> deleted;
    try {
      deleted = await widget.appState.fetchDeletedCustomers();
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          apiErrorMessage(e, 'The deleted customers could not be loaded.'),
        );
      }
      return;
    }
    if (!mounted) return;
    final TextEditingController searchCtrl = TextEditingController();

    bool matches(Customer c, String qRaw) {
      final q = qRaw.trim().toLowerCase();
      if (q.isEmpty) return true;

      final qDigits = _digitsOnly(qRaw);

      final name = c.name.toLowerCase();
      final phone = c.phone.toLowerCase();
      final notes = c.notes.toLowerCase();
      final phoneDigits = _digitsOnly(c.phone);

      if (name.contains(q)) return true;
      if (phone.contains(q)) return true;
      if (notes.contains(q)) return true;
      if (qDigits.isNotEmpty && phoneDigits.contains(qDigits)) return true;
      return false;
    }

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) {
          final q = searchCtrl.text;
          final shown = deleted.where((c) => matches(c, q)).toList();

          return Dialog(
            backgroundColor: _panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: SizedBox(
                width: 540,
                height: 520,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Deleted Customers (from database)",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "Read-only list of customers that were deleted forever in the app\n"
                      "but are still stored for history in the database.",
                      style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: searchCtrl,
                      onChanged: (_) => setLocal(() {}),
                      style: const TextStyle(color: Colors.white),
                      decoration: _dialogSearchDeco(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _chip(
                          icon: Icons.storage,
                          text: "Total: ${deleted.length}",
                          color: _accentBlue,
                        ),
                        const SizedBox(width: 8),
                        _chip(
                          icon: Icons.filter_list,
                          text: "Shown: ${shown.length}",
                          color: _accentOrange,
                        ),
                        const Spacer(),
                        if (searchCtrl.text.trim().isNotEmpty)
                          TextButton(
                            onPressed: () {
                              searchCtrl.clear();
                              setLocal(() {});
                            },
                            child: const Text(
                              "Clear",
                              style: TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: shown.isEmpty
                          ? Center(
                              child: Text(
                                deleted.isEmpty
                                    ? "No deleted customers found in database."
                                    : "No matches.",
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 16,
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (context, i) {
                                final c = shown[i];
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _viewCustomerDialog(c),
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: _card,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: Colors.white12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          c.name,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          "Phone: ${c.phone}",
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.75,
                                            ),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (c.notes.trim().isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            "Notes: ${c.notes}",
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white.withValues(
                                                alpha: 0.62,
                                              ),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 4),
                                        Text(
                                          "Created: ${_fmt(c.createdAt)}",
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.55,
                                            ),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {
                          searchCtrl.dispose();
                          Navigator.pop(context);
                        },
                        child: const Text(
                          "Close",
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        final qRaw = _search.text.trim();
        final q = qRaw.toLowerCase();
        final isAdmin = widget.appState.isCurrentUserAdmin;
        final qDigits = _digitsOnly(qRaw);

        bool matches(Customer c) {
          if (q.isEmpty) return true;

          final name = c.name.toLowerCase();
          final phone = c.phone.toLowerCase();
          final notes = c.notes.toLowerCase();
          final phoneDigits = _digitsOnly(c.phone);

          if (name.contains(q)) return true;
          if (phone.contains(q)) return true;
          if (notes.contains(q)) return true;
          if (qDigits.isNotEmpty && phoneDigits.contains(qDigits)) return true;
          return false;
        }

        // ----- filter lists depending on role -----
        final allActive = widget.appState.customers;
        final active = allActive.where((c) {
          if (!isAdmin && c.hiddenFromWorkers) return false;
          return matches(c);
        }).toList();

        final allRemoved = widget.appState.removedCustomers;
        final removed = allRemoved.where((c) {
          if (!isAdmin && c.hiddenFromWorkers) return false;
          return matches(c);
        }).toList();

        final headerSubtitle = isAdmin
            ? "Edits and removals can be undone for 20 minutes"
            : "You can edit the notes and undo it for 20 minutes";

        return Container(
          color: _bg,
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              // HEADER
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Text(
                    "Customers",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _addCustomerDialog,
                    icon: const Icon(Icons.person_add),
                    label: const Text("Create"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E1E1E),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(color: Colors.white),
                      decoration: _searchDeco(),
                    ),
                  ),
                  const SizedBox(width: 24),
                  _chip(
                    icon: Icons.people,
                    text: "Active: ${active.length}",
                    color: _accentBlue,
                  ),
                  if (isAdmin) ...[
                    const SizedBox(width: 8),
                    _chip(
                      icon: Icons.delete_outline,
                      text: "Recycle: ${removed.length}",
                      color: _accentRed,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              Expanded(
                child: Row(
                  children: [
                    // ACTIVE
                    Expanded(
                      flex: 7,
                      child: Container(
                        decoration: BoxDecoration(
                          color: _panel,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white12),
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: const [
                                Icon(Icons.check_circle, color: _accentGreen),
                                SizedBox(width: 8),
                                Text(
                                  "Active Customers",
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              headerSubtitle,
                              style: TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              child: active.isEmpty
                                  ? Center(
                                      child: Text(
                                        "No customers.",
                                        style: TextStyle(
                                          color: Colors.white.withValues(
                                            alpha: 0.65,
                                          ),
                                          fontSize: 18,
                                        ),
                                      ),
                                    )
                                  : ListView.builder(
                                      itemCount: active.length,
                                      itemBuilder: (context, i) {
                                        final c = active[i];

                                        final canRemove = widget.appState
                                            .canRemoveCustomer(c);
                                        final removeLeft = widget.appState
                                            .removeTimeLeft(c);

                                        final canUndoEdit = widget.appState
                                            .canUndoCustomerEdit(c);
                                        final editLeft = widget.appState
                                            .customerEditUndoTimeLeft(c);

                                        final removeTagText = () {
                                          if (!canRemove) {
                                            return "Remove expired";
                                          }
                                          if (isAdmin) return "Remove (admin)";
                                          if (removeLeft != null) {
                                            return "Remove: ${_fmtLeft(removeLeft)}";
                                          }
                                          return "Remove";
                                        }();

                                        return GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _viewCustomerDialog(c),
                                          child: Container(
                                            margin: const EdgeInsets.only(
                                              bottom: 12,
                                            ),
                                            decoration: BoxDecoration(
                                              color: _card,
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              border: Border.all(
                                                color: Colors.white12,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.35),
                                                  blurRadius: 14,
                                                  offset: const Offset(0, 10),
                                                ),
                                              ],
                                            ),
                                            child: Row(
                                              children: [
                                                // accent strip
                                                Container(
                                                  width: 5,
                                                  height: 150,
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        const BorderRadius.only(
                                                          topLeft:
                                                              Radius.circular(
                                                                16,
                                                              ),
                                                          bottomLeft:
                                                              Radius.circular(
                                                                16,
                                                              ),
                                                        ),
                                                    gradient: LinearGradient(
                                                      begin:
                                                          Alignment.topCenter,
                                                      end: Alignment
                                                          .bottomCenter,
                                                      colors: [
                                                        _accentBlue.withValues(
                                                          alpha: 0.9,
                                                        ),
                                                        _accentGreen.withValues(
                                                          alpha: 0.9,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 12),

                                                // content
                                                Expanded(
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          vertical: 12,
                                                          horizontal: 6,
                                                        ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            Container(
                                                              width: 44,
                                                              height: 44,
                                                              decoration: BoxDecoration(
                                                                color: Colors
                                                                    .white10,
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      14,
                                                                    ),
                                                                border: Border.all(
                                                                  color: Colors
                                                                      .white12,
                                                                ),
                                                              ),
                                                              alignment:
                                                                  Alignment
                                                                      .center,
                                                              child: const Icon(
                                                                Icons.person,
                                                                color: Colors
                                                                    .white70,
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              width: 10,
                                                            ),
                                                            Expanded(
                                                              child: Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .start,
                                                                children: [
                                                                  Text(
                                                                    c.name,
                                                                    style: const TextStyle(
                                                                      color: Colors
                                                                          .white,
                                                                      fontSize:
                                                                          18,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w900,
                                                                    ),
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                  ),
                                                                  const SizedBox(
                                                                    height: 4,
                                                                  ),
                                                                  Text(
                                                                    "Phone: ${c.phone}",
                                                                    style: TextStyle(
                                                                      color: Colors
                                                                          .white
                                                                          .withValues(
                                                                            alpha:
                                                                                0.75,
                                                                          ),
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w700,
                                                                    ),
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ],
                                                        ),

                                                        if (c.notes
                                                            .trim()
                                                            .isNotEmpty) ...[
                                                          const SizedBox(
                                                            height: 8,
                                                          ),
                                                          Text(
                                                            "Notes: ${c.notes}",
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color: Colors
                                                                  .white
                                                                  .withValues(
                                                                    alpha: 0.62,
                                                                  ),
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                            ),
                                                          ),
                                                        ],

                                                        const SizedBox(
                                                          height: 8,
                                                        ),
                                                        Text(
                                                          "Created: ${_fmt(c.createdAt)}",
                                                          style: TextStyle(
                                                            color: Colors.white
                                                                .withValues(
                                                                  alpha: 0.55,
                                                                ),
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 10,
                                                        ),

                                                        Wrap(
                                                          spacing: 8,
                                                          runSpacing: 8,
                                                          children: [
                                                            _tag(
                                                              text:
                                                                  canUndoEdit &&
                                                                      editLeft !=
                                                                          null
                                                                  ? "Undo edit: ${_fmtLeft(editLeft)}"
                                                                  : "Undo edit: -",
                                                              bg:
                                                                  (canUndoEdit
                                                                          ? _accentGreen
                                                                          : Colors.white24)
                                                                      .withValues(
                                                                        alpha:
                                                                            0.16,
                                                                      ),
                                                              fg: canUndoEdit
                                                                  ? _accentGreen
                                                                  : Colors
                                                                        .white38,
                                                              icon: Icons.undo,
                                                            ),
                                                            if (isAdmin)
                                                              _tag(
                                                                text:
                                                                    removeTagText,
                                                                bg:
                                                                    (canRemove
                                                                            ? _accentOrange
                                                                            : Colors.white24)
                                                                        .withValues(
                                                                          alpha:
                                                                              0.16,
                                                                        ),
                                                                fg: canRemove
                                                                    ? _accentOrange
                                                                    : Colors
                                                                          .white38,
                                                                icon:
                                                                    Icons.timer,
                                                              ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),

                                                // actions
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 10,
                                                      ),
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      if (canUndoEdit)
                                                        IconButton(
                                                          tooltip:
                                                              editLeft == null
                                                              ? "Undo edit"
                                                              : "Undo edit (${_fmtLeft(editLeft)} left)",
                                                          onPressed: () async {
                                                            final err = await widget
                                                                .appState
                                                                .undoCustomerEdit(
                                                                  c.id,
                                                                );

                                                            if (!context
                                                                .mounted) {
                                                              return;
                                                            }
                                                            ScaffoldMessenger.of(
                                                              context,
                                                            ).showSnackBar(
                                                              SnackBar(
                                                                content: Text(
                                                                  err ??
                                                                      "Customer edit undone.",
                                                                ),
                                                                backgroundColor:
                                                                    err == null
                                                                    ? Colors
                                                                          .green
                                                                    : Colors
                                                                          .red,
                                                                duration:
                                                                    const Duration(
                                                                      milliseconds:
                                                                          1600,
                                                                    ),
                                                              ),
                                                            );
                                                          },
                                                          icon: const Icon(
                                                            Icons.undo,
                                                            color: _accentGreen,
                                                          ),
                                                        ),
                                                      IconButton(
                                                        tooltip: "Edit",
                                                        onPressed: () =>
                                                            _editCustomerDialog(
                                                              c,
                                                            ),
                                                        icon: const Icon(
                                                          Icons.edit,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                      if (isAdmin)
                                                        IconButton(
                                                          tooltip: canRemove
                                                              ? "Added by mistake"
                                                              : "Remove (expired)",
                                                          onPressed: canRemove
                                                              ? () =>
                                                                    _removeCustomerMistake(
                                                                      c,
                                                                    )
                                                              : null,
                                                          icon: Icon(
                                                            Icons
                                                                .delete_outline,
                                                            color: canRemove
                                                                ? _accentRed
                                                                : Colors
                                                                      .white24,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    if (isAdmin) ...[
                      const SizedBox(width: 14),

                      // RECYCLE BIN
                      Expanded(
                        flex: 4,
                        child: Container(
                          decoration: BoxDecoration(
                            color: _panel,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: Colors.white12),
                          ),
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Icon(Icons.delete, color: _accentRed),
                                  const Text(
                                    "Recycle Bin",
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _showDeletedFromDbDialog,
                                    icon: const Icon(Icons.history),
                                    label: const Text("Deleted in DB"),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(
                                        color: Colors.white24,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                    ),
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: removed.isEmpty
                                        ? null
                                        : _confirmDeleteAllRecycleBin,
                                    icon: const Icon(Icons.delete_forever),
                                    label: const Text("Delete All"),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _accentRed,
                                      foregroundColor: Colors.white,
                                      disabledBackgroundColor: Colors.white10,
                                      disabledForegroundColor: Colors.white38,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                "Undo restore is available for 20 minutes after removal",
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.70),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Expanded(
                                child: removed.isEmpty
                                    ? Center(
                                        child: Text(
                                          "Empty.",
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.65,
                                            ),
                                            fontSize: 16,
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        itemCount: removed.length,
                                        itemBuilder: (context, i) {
                                          final c = removed[i];

                                          final canUndo = widget.appState
                                              .canUndoCustomerRemoval(c);
                                          final left = widget.appState
                                              .customerRemovalUndoTimeLeft(c);

                                          return GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => _viewCustomerDialog(c),
                                            child: Container(
                                              margin: const EdgeInsets.only(
                                                bottom: 12,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _card,
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: Colors.white12,
                                                ),
                                              ),
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  12,
                                                ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Container(
                                                      width: 44,
                                                      height: 44,
                                                      decoration: BoxDecoration(
                                                        color: _accentRed
                                                            .withValues(
                                                              alpha: 0.12,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              14,
                                                            ),
                                                        border: Border.all(
                                                          color: Colors.white12,
                                                        ),
                                                      ),
                                                      alignment:
                                                          Alignment.center,
                                                      child: const Icon(
                                                        Icons.person_off,
                                                        color: _accentRed,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            c.name,
                                                            style:
                                                                const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w900,
                                                                ),
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                          const SizedBox(
                                                            height: 4,
                                                          ),
                                                          Text(
                                                            "Phone: ${c.phone}",
                                                            style: TextStyle(
                                                              color: Colors
                                                                  .white
                                                                  .withValues(
                                                                    alpha: 0.75,
                                                                  ),
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                          if (c.notes
                                                              .trim()
                                                              .isNotEmpty) ...[
                                                            const SizedBox(
                                                              height: 6,
                                                            ),
                                                            Text(
                                                              "Notes: ${c.notes}",
                                                              maxLines: 2,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.62,
                                                                    ),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                          ],
                                                          const SizedBox(
                                                            height: 8,
                                                          ),
                                                          if (c.removedAt !=
                                                              null)
                                                            Text(
                                                              "Removed: ${_fmt(c.removedAt!)}",
                                                              style: TextStyle(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.55,
                                                                    ),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                          if (c.removedReason !=
                                                              null)
                                                            Text(
                                                              "Reason: ${c.removedReason}",
                                                              style: TextStyle(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.55,
                                                                    ),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                          const SizedBox(
                                                            height: 10,
                                                          ),
                                                          _tag(
                                                            text:
                                                                canUndo &&
                                                                    left != null
                                                                ? "Undo: ${_fmtLeft(left)} left"
                                                                : "Undo expired",
                                                            bg:
                                                                (canUndo
                                                                        ? _accentGreen
                                                                        : Colors
                                                                              .white24)
                                                                    .withValues(
                                                                      alpha:
                                                                          0.16,
                                                                    ),
                                                            fg: canUndo
                                                                ? _accentGreen
                                                                : Colors
                                                                      .white38,
                                                            icon: Icons.undo,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        ElevatedButton.icon(
                                                          onPressed: canUndo
                                                              ? () {
                                                                  widget
                                                                      .appState
                                                                      .undoCustomerRemoval(
                                                                        c.id,
                                                                      );
                                                                  ScaffoldMessenger.of(
                                                                    context,
                                                                  ).showSnackBar(
                                                                    const SnackBar(
                                                                      content: Text(
                                                                        "Customer restored.",
                                                                      ),
                                                                      duration: Duration(
                                                                        milliseconds:
                                                                            1300,
                                                                      ),
                                                                    ),
                                                                  );
                                                                }
                                                              : null,
                                                          icon: const Icon(
                                                            Icons.undo,
                                                          ),
                                                          label: Text(
                                                            left == null
                                                                ? "Undo"
                                                                : _fmtLeft(
                                                                    left,
                                                                  ),
                                                          ),
                                                          style: ElevatedButton.styleFrom(
                                                            backgroundColor:
                                                                _accentGreen,
                                                            foregroundColor:
                                                                Colors.black,
                                                            disabledBackgroundColor:
                                                                Colors.white10,
                                                            disabledForegroundColor:
                                                                Colors.white38,
                                                            shape: RoundedRectangleBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                            ),
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      10,
                                                                  vertical: 10,
                                                                ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 8,
                                                        ),
                                                        ElevatedButton.icon(
                                                          onPressed: () =>
                                                              _confirmDeleteForever(
                                                                c,
                                                              ),
                                                          icon: const Icon(
                                                            Icons
                                                                .delete_forever,
                                                          ),
                                                          label: const Text(
                                                            "Forever",
                                                          ),
                                                          style: ElevatedButton.styleFrom(
                                                            backgroundColor:
                                                                _accentRed,
                                                            foregroundColor:
                                                                Colors.white,
                                                            shape: RoundedRectangleBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                            ),
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      10,
                                                                  vertical: 10,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
