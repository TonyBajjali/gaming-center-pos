import 'package:flutter/material.dart';

import 'brand.dart';
import 'models/user.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';

const _cardBorder = Color(0xFF3A3F46);
const _textPrimary = Color(0xFFEDEFF2);
const _textMuted = Color(0xFFB8BEC7);
const _fieldBg = Color(0xFF1F2226);
const _fieldBorder = Color(0xFF3D434B);
const _fieldBorderFocus = Color(0xFF8B93A1);

/// Same rule as the server, checked early to save a round trip.
const int minPasswordLength = 10;

/// The sign-in popup shown over the lock screen.
class LoginCard extends StatefulWidget {
  final void Function(User user) onLoginSuccess;
  final VoidCallback onCancel;

  const LoginCard({
    super.key,
    required this.onLoginSuccess,
    required this.onCancel,
  });

  @override
  State<LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<LoginCard> {
  final _username = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AuthCard(
      title: 'Welcome back',
      subtitle: 'Sign in to continue',
      action: 'Login',
      hint: 'Tip: click outside the popup to go back.',
      onClose: widget.onCancel,
      onSubmit: () => AuthService.login(_username.text.trim(), _password.text),
      onSuccess: widget.onLoginSuccess,
      fields: [
        _AuthField(
          controller: _username,
          label: 'Username',
          icon: Icons.person,
          autofocus: true,
          validator: (v) => v.trim().isEmpty ? 'Enter username' : null,
        ),
        _AuthField(
          controller: _password,
          label: 'Password',
          icon: Icons.lock,
          secret: true,
          validator: (v) => v.isEmpty ? 'Enter password' : null,
        ),
      ],
    );
  }
}

/// First run only: creates the administrator. The server accepts this once, and
/// only with its one-time setup code.
class SetupCard extends StatefulWidget {
  final void Function(User user) onDone;

  /// Set when this app started the server and therefore chose the code.
  final String? knownSetupCode;

  const SetupCard({super.key, required this.onDone, this.knownSetupCode});

  @override
  State<SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<SetupCard> {
  late final _code = TextEditingController(text: widget.knownSetupCode);
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();

  @override
  void dispose() {
    for (final c in [_code, _name, _username, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AuthCard(
      title: 'Create the administrator',
      subtitle: 'This is the first start. There is no default account.',
      action: 'Create and sign in',
      onSubmit: () => AuthService.setup(
        setupCode: _code.text.trim(),
        name: _name.text.trim(),
        username: _username.text.trim(),
        password: _password.text,
      ),
      onSuccess: widget.onDone,
      fields: [
        if (widget.knownSetupCode == null)
          _AuthField(
            controller: _code,
            label: 'Setup code (printed by the server)',
            icon: Icons.key,
            validator: (v) => v.trim().isEmpty ? 'Enter the setup code' : null,
          ),
        _AuthField(
          controller: _name,
          label: 'Full name',
          icon: Icons.badge,
          validator: (v) => v.trim().isEmpty ? 'Enter a name' : null,
        ),
        _AuthField(
          controller: _username,
          label: 'Username',
          icon: Icons.person,
          validator: (v) =>
              v.trim().length < 3 ? 'Use at least 3 characters' : null,
        ),
        _AuthField(
          controller: _password,
          label: 'Password',
          icon: Icons.lock,
          secret: true,
          validator: (v) => v.length < minPasswordLength
              ? 'Use at least $minPasswordLength characters'
              : null,
        ),
        _AuthField(
          controller: _repeat,
          label: 'Repeat password',
          icon: Icons.lock_outline,
          secret: true,
          validator: (v) =>
              v != _password.text ? 'The passwords do not match' : null,
        ),
      ],
    );
  }
}

class _AuthField {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool secret;
  final bool autofocus;
  final String? Function(String value) validator;

  const _AuthField({
    required this.controller,
    required this.label,
    required this.icon,
    required this.validator,
    this.secret = false,
    this.autofocus = false,
  });
}

class _AuthCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final String action;
  final String? hint;
  final List<_AuthField> fields;
  final Future<User> Function() onSubmit;
  final void Function(User user) onSuccess;
  final VoidCallback? onClose;

  const _AuthCard({
    required this.title,
    required this.subtitle,
    required this.action,
    required this.fields,
    required this.onSubmit,
    required this.onSuccess,
    this.hint,
    this.onClose,
  });

  @override
  State<_AuthCard> createState() => _AuthCardState();
}

class _AuthCardState extends State<_AuthCard> {
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _obscured = true;
  String? _error;

  Future<void> _submit() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await widget.onSubmit();
      if (mounted) widget.onSuccess(user);
    } catch (e) {
      if (mounted) {
        setState(() => _error = apiErrorMessage(e, 'Could not sign in.'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  InputDecoration _decoration(_AuthField field) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      labelText: field.label,
      labelStyle: const TextStyle(color: _textMuted),
      prefixIcon: Icon(field.icon, color: _textMuted, size: 20),
      suffixIcon: !field.secret
          ? null
          : IconButton(
              tooltip: _obscured ? 'Show password' : 'Hide password',
              onPressed: () => setState(() => _obscured = !_obscured),
              icon: Icon(
                _obscured ? Icons.visibility_off : Icons.visibility,
                color: _textMuted,
              ),
            ),
      filled: true,
      fillColor: _fieldBg,
      contentPadding: const EdgeInsets.all(14),
      border: border(_fieldBorder),
      enabledBorder: border(_fieldBorder),
      focusedBorder: border(_fieldBorderFocus),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _cardBorder),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 30,
              offset: Offset(0, 18),
            ),
          ],
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF30343A), Color(0xFF2A2D31)],
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                const SizedBox(height: 16),
                for (final field in widget.fields) ...[
                  TextFormField(
                    controller: field.controller,
                    autofocus: field.autofocus,
                    obscureText: field.secret && _obscured,
                    enableSuggestions: !field.secret,
                    autocorrect: false,
                    textInputAction: field == widget.fields.last
                        ? TextInputAction.done
                        : TextInputAction.next,
                    onFieldSubmitted: field == widget.fields.last
                        ? (_) => _submit()
                        : null,
                    style: const TextStyle(color: _textPrimary),
                    decoration: _decoration(field),
                    validator: (v) => field.validator(v ?? ''),
                  ),
                  const SizedBox(height: 14),
                ],
                if (_error case final error?) _errorBox(error),
                _submitButton(),
                if (widget.hint case final hint?) ...[
                  const SizedBox(height: 10),
                  Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _textMuted, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: _textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.subtitle,
                style: const TextStyle(fontSize: 13.5, color: _textMuted),
              ),
            ],
          ),
        ),
        if (widget.onClose case final onClose?)
          IconButton(
            tooltip: 'Back',
            onPressed: onClose,
            icon: const Icon(Icons.close, color: _textMuted),
          ),
      ],
    );
  }

  Widget _errorBox(String error) {
    const color = Color(0xFFFCA5A5);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF3A1F24),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF7F1D1D)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: const TextStyle(color: color, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _submitButton() {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: Brand.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFF2F3340),
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: _loading ? null : _submit,
      child: _loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(
              widget.action,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}
