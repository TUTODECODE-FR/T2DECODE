import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

class PhantomProvider extends ChangeNotifier {
  bool _isRunning = false;
  bool _hasChecked = false;
  Timer? _pollingTimer;

  bool get isRunning => _isRunning;
  bool get hasChecked => _hasChecked;

  /// Dossier de données de T2C Phantom : os.UserCacheDir()/t2c-phantom
  /// (pkg/utils/paths.go). Sa présence indique que Phantom est installé.
  static String get dataPath {
    final env = Platform.environment;
    if (Platform.isWindows) {
      return p.join(env['LOCALAPPDATA'] ?? '', 't2c-phantom');
    } else if (Platform.isMacOS) {
      return p.join(env['HOME'] ?? '', 'Library', 'Caches', 't2c-phantom');
    }
    final xdg = env['XDG_CACHE_HOME'] ?? '';
    return p.join(
      xdg.isNotEmpty ? xdg : p.join(env['HOME'] ?? '', '.cache'),
      't2c-phantom',
    );
  }

  PhantomProvider() {
    _checkPhantomStatus();
    // Vérification périodique toutes les 5 secondes
    _pollingTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkPhantomStatus(),
    );
  }

  Future<void> _checkPhantomStatus() async {
    try {
      final exists = await Directory(dataPath).exists();

      if (_isRunning != exists || !_hasChecked) {
        _isRunning = exists;
        _hasChecked = true;
        notifyListeners();
      }
    } catch (e) {
      // Ignorer les erreurs silencieusement pour ne pas spammer la console
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }
}
