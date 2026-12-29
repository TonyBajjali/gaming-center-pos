import 'package:flutter/material.dart';

import 'login_screen.dart' show minPasswordLength;
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'widgets.dart';

/// Changes the own password or, when [userId] is given, resets that of another
/// user. A reset needs the administrator's own password and signs that user out.
/// Returns true when the password was changed.
Future<bool> showPasswordDialog(
  BuildContext context, {
  int? userId,
  String? username,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _PasswordDialog(userId: userId, username: username),
    ) ??
    false;

class _PasswordDialog extends StatefulWidget {
  final int? userId;
  final String? username;

  const _PasswordDialog({this.userId, this.username});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_current.text.isEmpty) {
      return setState(() => _error = 'Enter your current password.');
    }
    if (_next.text.length < minPasswordLength) {
      return setState(
        () => _error =
            'The new password needs at least $minPasswordLength characters.',
      );
    }
    if (_next.text != _repeat.text) {
      return setState(() => _error = 'The new passwords do not match.');
    }
    setState(() => _busy = true);
    try {
      final userId = widget.userId;
      if (userId == null) {
        await AuthService.changePassword(_current.text, _next.text);
      } else {
        await ApiClient.putJson('/users/$userId', {
          'password': _next.text,
          'current_admin_password': _current.text,
        });
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = apiErrorMessage(e, 'The password could not be changed.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.userId == null
            ? 'Change your password'
            : 'Reset the password of ${widget.username}',
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PasswordField(
              controller: _current,
              label: 'Your current password',
              autofocus: true,
            ),
            const SizedBox(height: 12),
            PasswordField(
              controller: _next,
              label: 'New password (at least $minPasswordLength characters)',
            ),
            const SizedBox(height: 12),
            PasswordField(controller: _repeat, label: 'Repeat new password'),
            ErrorLine(_error),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: const Text('Change password'),
        ),
      ],
    );
  }
}
