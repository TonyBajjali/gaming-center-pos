import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'api_client.dart';

/// Finds or starts the local API.
///
/// A packaged build carries Node.js and the backend next to the executable and
/// starts them itself. During development the backend is started by hand and
/// this class only connects to it.
class BackendProcess {
  BackendProcess._();
  static final BackendProcess instance = BackendProcess._();

  Process? _process;

  /// The one-time code for the first-run setup, known only when this app
  /// started the backend. Otherwise the user reads it from the server console.
  String? setupCode;

  Future<void> ensureReady() async {
    if (await _isHealthy()) return;

    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final node = File('$exeDir\\node\\node.exe');
    final entry = File('$exeDir\\backend\\src\\index.js');
    if (!node.existsSync() || !entry.existsSync()) {
      throw const ApiException(
        'BACKEND_NOT_RUNNING',
        'The local server is not running. Start it with "npm start" in the backend folder, then try again.',
      );
    }

    await stop();
    final code = _randomCode();
    final process = await Process.start(
      node.path,
      [entry.path],
      workingDirectory: '$exeDir\\backend',
      environment: {
        'GCPOS_HOST': '127.0.0.1',
        'GCPOS_PORT': '${ApiClient.port}',
        'GCPOS_SETUP_CODE': code,
        // The backend stops when its input closes, so it never outlives the app.
        'GCPOS_EXIT_WITH_PARENT': '1',
      },
    );
    _process = process;
    setupCode = code;

    // Kept short and in memory: used only to explain a failed start.
    final output = StringBuffer();
    void collect(String text) {
      if (output.length < 4000) output.write(text);
    }

    process.stdout.transform(utf8.decoder).listen(collect);
    process.stderr.transform(utf8.decoder).listen(collect);
    var exited = false;
    unawaited(
      process.exitCode.then((_) {
        exited = true;
        if (identical(_process, process)) _process = null;
      }),
    );

    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!exited && DateTime.now().isBefore(deadline)) {
      if (await _isHealthy()) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await stop();
    final reason = output.toString().trim();
    throw ApiException(
      'BACKEND_START_FAILED',
      'The local server could not be started.${reason.isEmpty ? '' : '\n$reason'}',
    );
  }

  /// True only for our own API: another program may be using the port.
  Future<bool> _isHealthy() async {
    try {
      final json = await ApiClient.getJson('/health');
      if (json is Map && json['app'] == 'gaming-center-pos') return true;
    } on ApiException catch (e) {
      if (e.isNetworkError && e.code == 'UNREACHABLE') return false;
    }
    throw const ApiException(
      'PORT_IN_USE',
      'Another program is using port ${ApiClient.port}. Close it and try again.',
    );
  }

  static String _randomCode() {
    final random = Random.secure();
    return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
  }

  /// Stops only the process this app started: first politely, so that the
  /// database is closed properly.
  Future<void> stop() async {
    final process = _process;
    if (process == null) return;
    _process = null;
    try {
      await process.stdin.close();
      await process.exitCode.timeout(const Duration(seconds: 3));
    } on Object {
      process.kill();
    }
  }
}
