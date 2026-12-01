// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Chiffrement des échanges du mode classe.
///
/// L'enseignant affiche un code de session de 12 caractères (alphabet base32
/// de Crockford, 60 bits d'aléa). La clé AES-256-GCM est dérivée de ce code
/// par HKDF-SHA256 (sel = identifiant de session). Toute requête et toute
/// réponse est scellée ; l'en-tête logique (méthode, chemin, session) est
/// lié en données associées, et chaque réponse est liée au nonce de la
/// requête qu'elle reçoit. Sans le code, impossible de lire ou de forger.
class SessionCrypto {
  static const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const codeLength = 12;
  static const _info = 't2decode-classe-v1';

  final String sessionId;
  final SecretKey _key;
  static final _aead = AesGcm.with256bits();

  SessionCrypto._(this.sessionId, this._key);

  static Future<SessionCrypto> derive(String code, String sessionId) async {
    final norm = normalizeCode(code);
    if (norm == null) throw const FormatException('Code de session invalide');
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(utf8.encode(norm)),
      nonce: utf8.encode(sessionId),
      info: utf8.encode(_info),
    );
    return SessionCrypto._(sessionId, key);
  }

  /// Nouveau code de session aléatoire (Random.secure).
  static String newCode([Random? rng]) {
    final r = rng ?? Random.secure();
    return List.generate(codeLength, (_) => alphabet[r.nextInt(32)]).join();
  }

  /// Identifiant de session public (sel de dérivation), 16 octets aléatoires.
  static String newSessionId([Random? rng]) {
    final r = rng ?? Random.secure();
    return base64Url
        .encode(List.generate(16, (_) => r.nextInt(256)))
        .replaceAll('=', '');
  }

  /// Affichage lisible : XXXX-XXXX-XXXX.
  static String formatCode(String code) {
    final n = normalizeCode(code) ?? code;
    final parts = <String>[];
    for (var i = 0; i < n.length; i += 4) {
      parts.add(n.substring(i, min(i + 4, n.length)));
    }
    return parts.join('-');
  }

  /// Normalise une saisie élève (minuscules, tirets, espaces, O→0, I/L→1).
  /// Renvoie null si le code n'a pas la bonne forme.
  static String? normalizeCode(String input) {
    final s = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-_.]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    if (s.length != codeLength) return null;
    for (final c in s.split('')) {
      if (!alphabet.contains(c)) return null;
    }
    return s;
  }

  static List<int> _aad(String label, String sid, [List<int>? bind]) =>
      [...utf8.encode('$label|$sid|'), ...?bind];

  /// Scelle un objet JSON. `label` identifie le contexte (ex. "POST /api/v1/join"),
  /// `bind` lie le message à un autre (nonce de la requête pour une réponse).
  Future<Map<String, String>> seal(
    Map<String, dynamic> payload,
    String label, {
    List<int>? bind,
  }) async {
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: _key,
      nonce: _aead.newNonce(),
      aad: _aad(label, sessionId, bind),
    );
    return {
      'sid': sessionId,
      'n': base64.encode(box.nonce),
      'c': base64.encode([...box.cipherText, ...box.mac.bytes]),
    };
  }

  /// Ouvre un message scellé. Lève [SessionCryptoException] si la session,
  /// la clé ou l'intégrité ne correspondent pas.
  Future<Map<String, dynamic>> open(
    Object? envelope,
    String label, {
    List<int>? bind,
  }) async {
    if (envelope is! Map || envelope['sid'] != sessionId) {
      throw const SessionCryptoException('session');
    }
    final Uint8List nonce;
    final Uint8List data;
    try {
      nonce = base64.decode(envelope['n'] as String);
      data = base64.decode(envelope['c'] as String);
    } catch (_) {
      throw const SessionCryptoException('format');
    }
    if (nonce.length != 12 || data.length < 16) {
      throw const SessionCryptoException('format');
    }
    try {
      final clear = await _aead.decrypt(
        SecretBox(
          data.sublist(0, data.length - 16),
          nonce: nonce,
          mac: Mac(data.sublist(data.length - 16)),
        ),
        secretKey: _key,
        aad: _aad(label, sessionId, bind),
      );
      final v = jsonDecode(utf8.decode(clear));
      if (v is! Map) throw const FormatException();
      return v.cast<String, dynamic>();
    } on SecretBoxAuthenticationError {
      throw const SessionCryptoException('clé');
    } on FormatException {
      throw const SessionCryptoException('format');
    }
  }

  static List<int> nonceOf(Map envelope) => base64.decode(envelope['n']);
}

class SessionCryptoException implements Exception {
  final String reason;
  const SessionCryptoException(this.reason);
  @override
  String toString() => 'SessionCryptoException($reason)';
}
