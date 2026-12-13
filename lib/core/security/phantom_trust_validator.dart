import 'dart:convert';
import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show debugPrint;

class PhantomTrustValidator {
  /// Root public key of TUTODECODE (same key as the signed `cours.tdc`).
  static const String rootPublicKeyHex =
      '985c6d08ed885e08d69611f861595b7d4d6ae7a11a0cfc4c6a7f8267fa2d984f';

  /// True once a manifest signed by [rootPublicKeyHex] has been loaded.
  bool get hasValidManifest => _isManifestValid && _merkleTreeCache != null;

  Map<String, String>? _merkleTreeCache;
  bool _isManifestValid = false;

  /// Valide le Manifeste de T2C-Phantom.
  Future<bool> loadAndValidateManifest(
      String manifestJson, String signatureHex) async {
    try {
      final ed25519 = Ed25519();
      final pubKey = SimplePublicKey(
        _hexToBytes(rootPublicKeyHex),
        type: KeyPairType.ed25519,
      );

      final isValid = await ed25519.verify(
        utf8.encode(manifestJson),
        signature: Signature(_hexToBytes(signatureHex), publicKey: pubKey),
      );

      if (isValid) {
        final decoded = json.decode(manifestJson) as Map<String, dynamic>;
        _merkleTreeCache =
            Map<String, String>.from(decoded['merkle_tree'] ?? {});
        _isManifestValid = true;
        return true;
      }
    } catch (e) {
      debugPrint("Erreur validation manifeste T2C-Phantom: $e");
    }
    _isManifestValid = false;
    return false;
  }

  /// Vérifie l'intégrité d'un fichier déchiffré via le Merkle tree.
  Future<bool> verifyIntegrity(String relativePath, List<int> data) async {
    // Fail closed (GHSA-6pmq-c995-qp68): without a verified manifest,
    // nothing is trusted.
    if (!hasValidManifest) return false;

    final expectedHash = _merkleTreeCache![relativePath];
    if (expectedHash == null) {
      debugPrint("Fichier non référencé dans le manifeste: $relativePath");
      return false; // Zero-trust: fichier inconnu bloqué.
    }

    final actualHash = _bytesToHex(pkg_crypto.sha256.convert(data).bytes);
    return actualHash == expectedHash;
  }

  List<int> _hexToBytes(String hexStr) {
    List<int> bytes = [];
    for (int i = 0; i < hexStr.length; i += 2) {
      bytes.add(int.parse(hexStr.substring(i, i + 2), radix: 16));
    }
    return bytes;
  }

  String _bytesToHex(List<int> bytes) {
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join('');
  }
}
