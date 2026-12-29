import 'package:flutter/material.dart';
import 'settings_manager.dart';
import 'password_dialog.dart';
import 'services/api_client.dart';
import 'widgets.dart';

class CurrentUserInfo {
  final int id;
  final String username;
  final String name;
  final String phone;
  final String role; // 'admin' | 'worker'
  final bool active;
  final DateTime createdAt;

  CurrentUserInfo({
    required this.id,
    required this.username,
    required this.name,
    required this.phone,
    required this.role,
    required this.active,
    required this.createdAt,
  });

  factory CurrentUserInfo.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created_at']?.toString();
    final created = createdRaw == null ? null : DateTime.tryParse(createdRaw);
    return CurrentUserInfo(
      id: (json['id'] as num).toInt(),
      username: (json['username'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      role: (json['role'] ?? '').toString(),
      active: json['active'] == true,
      createdAt: (created ?? DateTime.now()).toLocal(),
    );
  }

  String get roleLabel {
    if (role.isEmpty) return '-';
    return role[0].toUpperCase() + role.substring(1);
  }
}

class SettingsScreen extends StatefulWidget {
  final VoidCallback onClose;
  const SettingsScreen({super.key, required this.onClose});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int afk = SettingsManager.afkMinutes;
  bool afkEnabled = SettingsManager.afkEnabled;
  bool fullscreen = SettingsManager.isFullscreen;
  bool _loadingCurrentUser = false;

  bool _fsBusy = false;

  @override
  void initState() {
    super.initState();
    _fsBusy = SettingsManager.isTogglingFullscreen;
  }

  Future<void> _showCurrentUserDialog() async {
    if (_loadingCurrentUser) return;
    _loadingCurrentUser = true;

    try {
      CurrentUserInfo user;
      try {
        final json = await ApiClient.getJson('/auth/me');
        user = CurrentUserInfo.fromJson(json as Map<String, dynamic>);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              apiErrorMessage(e, 'The current user could not be loaded.'),
            ),
          ),
        );
        return;
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => Dialog(
          backgroundColor: const Color(0xFF1C1F24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.person, color: Colors.white70),
                      const SizedBox(width: 10),
                      const Text(
                        "Current User",
                        style: TextStyle(color: Colors.white, fontSize: 18),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const Divider(color: Colors.white24),
                  _readOnlyRow("Username", user.username),
                  const SizedBox(height: 10),
                  _readOnlyRow("Name", user.name),
                  const SizedBox(height: 10),
                  _readOnlyRow("Phone", user.phone.isEmpty ? "-" : user.phone),
                  const SizedBox(height: 10),
                  _readOnlyRow("Role", user.roleLabel),
                  const SizedBox(height: 10),
                  _readOnlyRow(
                    "Created",
                    "${user.createdAt.year.toString().padLeft(4, '0')}-"
                        "${user.createdAt.month.toString().padLeft(2, '0')}-"
                        "${user.createdAt.day.toString().padLeft(2, '0')} "
                        "${user.createdAt.hour.toString().padLeft(2, '0')}:"
                        "${user.createdAt.minute.toString().padLeft(2, '0')}",
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text("Close"),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      _loadingCurrentUser = false;
    }
  }

  Widget _readOnlyRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF2A2F36),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white12),
          ),
          child: Text(value, style: const TextStyle(color: Colors.white)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              "Settings",
              style: TextStyle(color: Colors.white, fontSize: 20),
            ),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: widget.onClose,
            ),
          ],
        ),
        const Divider(color: Colors.white30),

        // Current user button
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.badge_outlined, color: Colors.white70),
            label: const Text(
              "Show current user",
              style: TextStyle(color: Colors.white),
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Colors.white24),
            ),
            onPressed: _showCurrentUserDialog,
          ),
        ),

        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.lock_reset, color: Colors.white70),
          label: const Text(
            "Change password",
            style: TextStyle(color: Colors.white),
          ),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Colors.white24),
          ),
          onPressed: () async {
            final changed = await showPasswordDialog(context);
            if (changed && context.mounted) {
              showSnack(context, 'Your password was changed.');
            }
          },
        ),

        const SizedBox(height: 10),

        // AFK Enable
        SwitchListTile(
          activeThumbColor: Colors.lightBlueAccent,
          title: const Text(
            "Enable AFK Timer",
            style: TextStyle(color: Colors.white),
          ),
          value: afkEnabled,
          onChanged: (v) {
            setState(() => afkEnabled = v);
            SettingsManager.toggleAfk(v);
          },
        ),

        // AFK Duration
        const SizedBox(height: 8),
        const Text(
          "AFK Timeout (minutes)",
          style: TextStyle(color: Colors.white),
        ),
        Slider(
          value: afk.toDouble(),
          min: 1,
          max: 60,
          divisions: 59,
          label: "$afk min",
          onChanged: afkEnabled
              ? (v) {
                  setState(() => afk = v.toInt());
                  SettingsManager.updateAfkMinutes(afk);
                }
              : null,
        ),

        const SizedBox(height: 10),

        // Fullscreen
        SwitchListTile(
          activeThumbColor: Colors.lightBlueAccent,
          title: const Text(
            "Fullscreen Mode",
            style: TextStyle(color: Colors.white),
          ),
          subtitle: _fsBusy
              ? const Text("Applying…", style: TextStyle(color: Colors.white70))
              : null,
          value: fullscreen,
          onChanged: _fsBusy
              ? null
              : (v) async {
                  setState(() {
                    fullscreen = v;
                    _fsBusy = true;
                  });

                  widget.onClose();
                  await Future<void>.delayed(const Duration(milliseconds: 16));
                  await SettingsManager.toggleFullscreen(v);

                  if (!mounted) return;
                  setState(() => _fsBusy = false);
                },
        ),
      ],
    );
  }
}
