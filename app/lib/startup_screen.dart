import 'package:flutter/material.dart';

import 'brand.dart';
import 'cash_screen.dart';
import 'fullscreen_frame.dart';
import 'login_screen.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'services/backend_process.dart';
import 'services/window_control.dart';

/// Connects to the local server, then opens the lock screen or, on the very
/// first run, the form that creates the administrator.
class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  String? _error;
  bool _needsSetup = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    setState(() => _error = null);
    try {
      await BackendProcess.instance.ensureReady();
      final needsSetup = await AuthService.needsSetup();
      if (!mounted) return;
      if (needsSetup) {
        setState(() => _needsSetup = true);
      } else {
        _open(const FullscreenFrame());
      }
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = apiErrorMessage(
          e,
          'The local server could not be started.',
        ),
      );
    }
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).pushReplacement(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          const Positioned.fill(child: BrandBackdrop()),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: _needsSetup
                  ? SetupCard(
                      knownSetupCode: BackendProcess.instance.setupCode,
                      onDone: (user) => _open(CashScreen(user: user)),
                    )
                  : _status(),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: IconButton(
              tooltip: 'Close',
              onPressed: WindowControl.requestClose,
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _status() {
    final error = _error;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandLogo(size: 140),
          const SizedBox(height: 28),
          if (error == null) ...[
            const CircularProgressIndicator(color: Brand.glow),
            const SizedBox(height: 16),
            const Text('Starting…', style: TextStyle(color: Colors.white70)),
          ] else ...[
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: _connect,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}
