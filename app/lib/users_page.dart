import 'package:flutter/material.dart';

import 'format.dart';
import 'login_screen.dart' show minPasswordLength;
import 'models/models.dart';
import 'password_dialog.dart';
import 'sales_page.dart' show CardLine;
import 'services/api_client.dart';
import 'widgets.dart';

/// An account as administrators see it. The server never sends passwords.
class Account {
  final int id;
  final String name;
  final String username;
  final String phone;
  final UserRole role;
  final bool active;
  final DateTime createdAt;

  Account.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      name = json['name'].toString(),
      username = json['username'].toString(),
      phone = (json['phone'] ?? '').toString(),
      role = UserRole.parse(json['role']),
      active = json['active'] == true,
      createdAt = parseDate(json['created_at']) ?? DateTime.now();

  bool get isSelf => id == ApiClient.currentUserId;
}

/// Accounts of administrators and workers. Administrators only.
class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  final _search = TextEditingController();
  List<Account>? _accounts;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    List<Account>? accounts;
    String? error;
    try {
      accounts = [
        for (final json in await ApiClient.getJson('/users') as List)
          Account.fromJson(json as Map<String, dynamic>),
      ];
    } catch (e) {
      error = apiErrorMessage(e, 'The users could not be loaded.');
    }
    if (!mounted) return;
    setState(() {
      _accounts = accounts ?? _accounts ?? const [];
      _error = error;
    });
  }

  Future<void> _edit([Account? account]) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _AccountDialog(account: account),
    );
    if (message == null || !mounted) return;
    showSnack(context, message);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final accounts = (_accounts ?? const <Account>[])
        .where(
          (u) => [
            u.name,
            u.username,
            u.phone,
          ].any((text) => text.toLowerCase().contains(q)),
        )
        .toList();
    return Container(
      color: Colors.black.withValues(alpha: .85),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Users',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _edit,
                icon: const Icon(Icons.add),
                label: const Text('Add user'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SearchField(
            controller: _search,
            hint: 'Search user (name / username / phone)...',
            onChanged: () => setState(() {}),
          ),
          ErrorLine(_error),
          const SizedBox(height: 14),
          Expanded(
            child: _accounts == null
                ? const Center(child: CircularProgressIndicator())
                : accounts.isEmpty
                ? const Center(
                    child: Text(
                      'No users found.',
                      style: TextStyle(color: Colors.white70, fontSize: 20),
                    ),
                  )
                : GridView.builder(
                    itemCount: accounts.length,
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 420,
                          mainAxisExtent: 210,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 14,
                        ),
                    itemBuilder: (context, i) => _card(accounts[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _card(Account u) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _edit(u),
      child: Panel(
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  u.active ? Icons.person : Icons.person_off,
                  color: u.active ? Colors.greenAccent : Colors.white54,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      CardLine('@${u.username}${u.isSelf ? ' (you)' : ''}'),
                    ],
                  ),
                ),
                u.role == UserRole.admin
                    ? const _Pill('ADMIN', Colors.orangeAccent)
                    : const _Pill('WORKER', Colors.lightBlueAccent),
              ],
            ),
            const SizedBox(height: 16),
            LabeledRow('Phone', u.phone.isEmpty ? '-' : u.phone),
            const SizedBox(height: 8),
            LabeledRow('Created', fmtDateTime(u.createdAt)),
            const Spacer(),
            Row(
              children: [
                u.active
                    ? const _Pill('ACTIVE', Colors.greenAccent)
                    : const _Pill('DISABLED', Colors.redAccent),
                const Spacer(),
                const Icon(Icons.edit, color: Colors.white70, size: 18),
                const SizedBox(width: 6),
                const CardLine('Edit'),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;

  const _Pill(this.text, this.color);

  @override
  Widget build(BuildContext context) => Panel(
    radius: 999,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    color: color.withValues(alpha: .18),
    child: Text(
      text,
      style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 12),
    ),
  );
}

/// Adds or edits an account. Closes with the message to show, or null.
class _AccountDialog extends StatefulWidget {
  final Account? account;

  const _AccountDialog({this.account});

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final _name = TextEditingController(text: widget.account?.name);
  late final _username = TextEditingController(text: widget.account?.username);
  late final _phone = TextEditingController(text: widget.account?.phone);
  final _password = TextEditingController();
  late UserRole _role = widget.account?.role ?? UserRole.worker;
  late bool _active = widget.account?.active ?? true;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final account = widget.account;
    final name = _name.text.trim();
    final username = _username.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty) return setState(() => _error = 'A name is required.');
    if (username.length < 3) {
      return setState(
        () => _error = 'The username needs at least 3 characters.',
      );
    }
    if (account == null && _password.text.length < minPasswordLength) {
      return setState(
        () => _error =
            'The password needs at least $minPasswordLength characters.',
      );
    }
    // Only what changed is sent: a new role signs the user out.
    final body = <String, dynamic>{
      if (name != account?.name) 'name': name,
      if (username != account?.username) 'username': username,
      if (phone != (account?.phone ?? '')) 'phone': phone,
      if (_role != account?.role) 'role': _role.name,
      if (_active != account?.active) 'active': _active,
      if (account == null) 'password': _password.text,
    };
    if (body.isEmpty) return Navigator.pop(context);

    setState(() => _busy = true);
    try {
      if (account == null) {
        await ApiClient.postJson('/users', body);
      } else {
        await ApiClient.putJson('/users/${account.id}', body);
      }
      if (mounted) Navigator.pop(context, 'Saved $username.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = apiErrorMessage(e, 'The user could not be saved.');
      });
    }
  }

  Future<void> _changePassword(Account account) async {
    final changed = await showPasswordDialog(
      context,
      userId: account.isSelf ? null : account.id,
      username: account.username,
    );
    if (changed && mounted) {
      Navigator.pop(context, 'Password of ${account.username} changed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    return AlertDialog(
      title: Text(account == null ? 'Add user' : 'User • ${account.name}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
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
                controller: _username,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(
                  labelText: 'Phone (optional)',
                ),
              ),
              const SizedBox(height: 12),
              if (account == null) ...[
                PasswordField(
                  controller: _password,
                  label: 'Password (at least $minPasswordLength characters)',
                ),
                const SizedBox(height: 12),
              ],
              DropdownButtonFormField<UserRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: const [
                  DropdownMenuItem(value: UserRole.admin, child: Text('Admin')),
                  DropdownMenuItem(
                    value: UserRole.worker,
                    child: Text('Worker'),
                  ),
                ],
                onChanged: (value) => _role = value!,
              ),
              // Nobody can lock themselves out by accident.
              if (account == null || !account.isSelf)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                ),
              ErrorLine(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (account != null)
          TextButton.icon(
            onPressed: _busy ? null : () => _changePassword(account),
            icon: const Icon(Icons.lock_reset),
            label: const Text('Change password'),
          ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: Text(account == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
