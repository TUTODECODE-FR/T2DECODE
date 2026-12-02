import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:tutodecode/core/security/phantom_trust_validator.dart';

/// A cache file that cannot be trusted or decrypted for a reason other than
/// a wrong passphrase (no key available, integrity check failed).
class PhantomCacheException implements Exception {
  const PhantomCacheException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PhantomCacheService {
  final PhantomTrustValidator _trustValidator;
  String? customCachePath;

  PhantomCacheService(this._trustValidator);

  /// Retourne le chemin par défaut du cache de T2C-Phantom.
  String get defaultCachePath {
    if (Platform.isWindows) {
      return p.join(
          Platform.environment['APPDATA'] ?? '', 'T2C-Phantom', 'cache');
    } else if (Platform.isMacOS) {
      final path1 = p.join(Platform.environment['HOME'] ?? '', 'Library',
          'Caches', 't2c-phantom');
      final path2 = p.join(Platform.environment['HOME'] ?? '', 'Library',
          'Caches', 'T2C-Phantom');
      if (Directory(path1).existsSync()) return path1;
      return path2;
    } else {
      return p.join(
          Platform.environment['HOME'] ?? '', '.cache', 't2c-phantom');
    }
  }

  /// Retourne le chemin actif (personnalisé si défini, sinon par défaut)
  String get activeCachePath => customCachePath ?? defaultCachePath;

  /// Dérive la clé de déchiffrement depuis une passphrase (PBKDF2 / SHA-256)
  Future<SecretKey> _deriveKey(String passphrase) async {
    String effectivePass = passphrase;
    if (effectivePass.isEmpty) {
      // Tenter de lire la clé d'ancrage locale machine.key
      final keyFile = File(p.join(activeCachePath, 'machine.key'));
      if (await keyFile.exists()) {
        try {
          final keyBytes = await keyFile.readAsBytes();
          effectivePass = utf8.decode(keyBytes).trim();
        } catch (_) {
          effectivePass = '';
        }
      }
      // No constant fallback key (GHSA-6pmq-c995-qp68).
      if (effectivePass.isEmpty) {
        throw const PhantomCacheException(
            'Aucune clé : saisissez la clé du coffre T2C-Phantom.');
      }
    }

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 100000,
      bits: 256,
    );
    return await pbkdf2.deriveKeyFromPassword(
      password: effectivePass,
      nonce: utf8.encode('t2c-phantom-salt'),
    );
  }

  /// Lit et déchiffre un fichier depuis le cache T2C-Phantom.
  Future<List<int>?> readDecryptedFile(
      String relativePath, String passphrase) async {
    final cacheDir = Directory(activeCachePath);
    if (!await cacheDir.exists()) return null;

    final file = File(p.join(cacheDir.path, relativePath));
    if (!await file.exists()) return null;

    final encryptedBytes = await file.readAsBytes();
    if (encryptedBytes.length < 28)
      return null; // 12 bytes nonce + 16 bytes mac + data

    final nonce = encryptedBytes.sublist(0, 12);
    final ciphertext = encryptedBytes.sublist(12, encryptedBytes.length - 16);
    final mac = encryptedBytes.sublist(encryptedBytes.length - 16);

    final key = await _deriveKey(passphrase);
    final aesGcm = AesGcm.with256bits();

    final List<int> decrypted;
    try {
      decrypted = await aesGcm.decrypt(
        SecretBox(
          ciphertext,
          nonce: nonce,
          mac: Mac(mac),
        ),
        secretKey: key,
      );
    } catch (_) {
      return null; // wrong passphrase or corrupted file
    }

    // Zero-Trust: reported apart from a wrong passphrase.
    if (!await _trustValidator.verifyIntegrity(relativePath, decrypted)) {
      throw PhantomCacheException(_trustValidator.hasValidManifest
          ? 'Intégrité compromise pour le fichier $relativePath.'
          : 'Cache non vérifié : aucun manifeste signé par TUTODECODE.');
    }
    return decrypted;
  }

  /// Décode un fichier en String UTF-8.
  Future<String?> readDecryptedString(
      String relativePath, String passphrase) async {
    final bytes = await readDecryptedFile(relativePath, passphrase);
    if (bytes == null) return null;
    return utf8.decode(bytes);
  }
}
