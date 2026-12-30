import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final secure = <String, String>{};

  setUp(() {
    secure.clear();
    SharedPreferences.setMockInitialValues({
      'search_history': ['ancien']
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final a = call.arguments as Map;
        switch (call.method) {
          case 'write':
            secure[a['key'] as String] = a['value'] as String;
            return null;
          case 'read':
            return secure[a['key']];
          case 'delete':
            secure.remove(a['key']);
            return null;
        }
        return null;
      },
    );
  });

  test('F45 : taille de police bornée, non finie -> 14', () {
    expect(StorageService.sanitizeTerminalFontSize(double.infinity), 14.0);
    expect(StorageService.sanitizeTerminalFontSize(double.nan), 14.0);
    expect(StorageService.sanitizeTerminalFontSize(1e9), 24.0);
    expect(StorageService.sanitizeTerminalFontSize(-5), 10.0);
    expect(StorageService.sanitizeTerminalFontSize(16), 16.0);
  });

  test(
      'F37 : historique restauré dans le stockage sécurisé, copie en clair supprimée',
      () async {
    final s = StorageService();
    await s.setSearchHistory(['a', ' ', 'b']);
    expect(await s.getSearchHistory(), ['a', 'b']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('search_history'), isFalse);
  });

  test('F37 : effacer l historique supprime aussi la copie en clair', () async {
    final s = StorageService();
    await s.clearSearchHistory();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('search_history'), isFalse);
  });
}
