import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'brand.dart';
import 'cash_screen.dart';
import 'format.dart';
import 'login_screen.dart';
import 'services/window_control.dart';
import 'settings_manager.dart';

/// The lock screen: logo, clock, and the sign-in popup on any click.
class FullscreenFrame extends StatefulWidget {
  /// Shown under the clock, for example why the user was signed out.
  final String? notice;

  const FullscreenFrame({super.key, this.notice});

  @override
  State<FullscreenFrame> createState() => _FullscreenFrameState();
}

class _FullscreenFrameState extends State<FullscreenFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float;
  late final Animation<double> _offset;
  late final Timer _clockTimer;
  String _time = _currentTime();
  bool _loginShowing = false;

  @override
  void initState() {
    super.initState();
    _float = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _offset = Tween<double>(
      begin: -15,
      end: 15,
    ).animate(CurvedAnimation(parent: _float, curve: Curves.easeInOut));
    _clockTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _time = _currentTime()),
    );
  }

  static String _currentTime() => fmtClock(DateTime.now());

  @override
  void dispose() {
    _float.dispose();
    _clockTimer.cancel();
    super.dispose();
  }

  Future<void> _openLogin() async {
    if (_loginShowing) return;
    _loginShowing = true;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, _) => Stack(
        children: [
          // Ignores clicks so that they reach the barrier and close the popup.
          Positioned.fill(
            child: IgnorePointer(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: const ColoredBox(color: Colors.black45),
              ),
            ),
          ),
          Center(
            child: LoginCard(
              onCancel: () => Navigator.of(dialogContext).pop(),
              onLoginSuccess: (user) {
                Navigator.of(dialogContext).pop();
                if (!mounted) return;
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => CashScreen(user: user)),
                );
              },
            ),
          ),
        ],
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
    _loginShowing = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openLogin,
              child: Stack(
                children: [
                  const Positioned.fill(child: BrandBackdrop()),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _centerContent(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: Row(
              children: [
                if (!SettingsManager.isFullscreen)
                  _titleButton(
                    Icons.remove,
                    'Minimize',
                    Colors.white12,
                    WindowControl.minimize,
                  ),
                const SizedBox(width: 10),
                _titleButton(
                  Icons.close,
                  'Close',
                  Colors.red,
                  WindowControl.requestClose,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _titleButton(
    IconData icon,
    String tooltip,
    Color hover,
    VoidCallback onPressed,
  ) {
    return IconButton(
      tooltip: tooltip,
      hoverColor: hover,
      onPressed: onPressed,
      icon: Icon(icon, color: Colors.white),
    );
  }

  Widget _centerContent() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _offset,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, _offset.value),
            child: child,
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white70, width: 6),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: const BrandLogo(size: 288),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          _time,
          style: const TextStyle(
            fontSize: 120,
            fontWeight: FontWeight.bold,
            color: Color(0xFFE6E9F5),
            fontFeatures: [FontFeature.tabularFigures()],
            shadows: [Shadow(blurRadius: 20, color: Brand.glow)],
          ),
        ),
        Text(
          widget.notice ?? 'Click anywhere to sign in',
          style: const TextStyle(color: Colors.white70, fontSize: 18),
        ),
      ],
    );
  }
}
