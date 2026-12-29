import 'dart:async';

import 'services/window_control.dart';

class SettingsManager {
  static bool afkEnabled = true;
  static int afkMinutes = 10;
  static bool isFullscreen = false;

  // Prevent re-entrant fullscreen calls (common cause of "freezes")
  static bool _fsBusy = false;
  static bool _fsTarget = false;

  static bool get isTogglingFullscreen => _fsBusy;

  static Future<void> toggleFullscreen(bool value) async {
    // Update intent immediately so UI can react (hide minimize button, etc.)
    _fsTarget = value;
    isFullscreen = value;

    // If a toggle is already in progress, just record the latest target and exit.
    if (_fsBusy) return;

    _fsBusy = true;
    try {
      // If user toggles twice quickly while we're awaiting, this loop will apply
      // the latest requested value once the current call completes.
      while (true) {
        final wanted = _fsTarget;

        // Timeout helps avoid "hang forever" scenarios from platform calls.
        await WindowControl.setFullScreen(
          wanted,
        ).timeout(const Duration(seconds: 3));

        // If no new request arrived during the await, we're done.
        if (_fsTarget == wanted) break;
      }
    } on TimeoutException {
      // Revert the public flag if it timed out
      isFullscreen = !_fsTarget;
      _fsTarget = isFullscreen;
    } catch (_) {
      // Revert on any error
      isFullscreen = !_fsTarget;
      _fsTarget = isFullscreen;
    } finally {
      _fsBusy = false;
    }
  }

  static void updateAfkMinutes(int minutes) {
    afkMinutes = minutes;
  }

  static void toggleAfk(bool value) {
    afkEnabled = value;
  }
}
