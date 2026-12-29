import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'brand.dart';
import 'fullscreen_frame.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'services/backend_process.dart';
import 'startup_screen.dart';

void main() => runApp(const GamingCenterApp());

class GamingCenterApp extends StatefulWidget {
  const GamingCenterApp({super.key});

  @override
  State<GamingCenterApp> createState() => _GamingCenterAppState();
}

class _GamingCenterAppState extends State<GamingCenterApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  bool _askingToExit = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _confirmExit);
    ApiClient.onSessionEnded = () =>
        _navigator.currentState?.pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const FullscreenFrame(
              notice: 'Your session has ended. Sign in again.',
            ),
          ),
          (route) => false,
        );
  }

  /// Every way of closing the window ends here: the close button, Alt+F4 and
  /// the taskbar.
  Future<AppExitResponse> _confirmExit() async {
    final context = _navigator.currentContext;
    if (_askingToExit || context == null) return AppExitResponse.cancel;

    _askingToExit = true;
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Exit?'),
        content: const Text('Are you sure you want to close the app?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Exit'),
          ),
        ],
      ),
    );
    _askingToExit = false;
    if (exit != true) return AppExitResponse.cancel;

    await AuthService.logout();
    await BackendProcess.instance.stop();
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    ApiClient.onSessionEnded = null;
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Brand.name,
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Brand.accent,
          brightness: Brightness.dark,
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF1A1A22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      home: const StartupScreen(),
    );
  }
}
