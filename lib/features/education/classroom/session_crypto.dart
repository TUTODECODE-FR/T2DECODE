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
///
/// Le code ne sert qu'à l'admission (clé de groupe, utilisée pour `join`).
/// Après l'admission, chaque élève a sa propre clé, issue d'un échange
/// X25519 avec la clé de session de l'enseignant : un camarade qui connaît le
/// code et capte le trafic ne peut ni lire ni forger les échanges des autres
/// (F2, F4). L'enseignant est authentifié par l'empreinte de sa clé de
/// session, affichée au tableau avec le code (F3).
class SessionCrypto {
  static const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const codeLength = 12;
  static const _info = 't2decode-classe-v1';
  static const _infoStudent = 't2decode-classe-v2-eleve';

  /// Longueur de l'empreinte de la clé de l'enseignant (8 x 5 bits = 40 bits).
  static const fingerprintLength = 8;

  final String sessionId;
  final SecretKey _key;
  static final _aead = AesGcm.with256bits();

  static final _x25519 = X25519();

  SessionCrypto._(this.sessionId, this._key);

  /// Paire de clés X25519 (éphémère côté élève, de session côté enseignant).
  static Future<SimpleKeyPair> newKeyPair() => _x25519.newKeyPair();

  static Future<List<int>> publicBytes(SimpleKeyPair kp) async =>
      (await kp.extractPublicKey()).bytes;

  /// Empreinte courte (alphabet du code) d'une clé publique d'enseignant.
  static Future<String> fingerprint(List<int> publicKey) async {
    final h = (await Sha256().hash(publicKey)).bytes;
    var bits = 0, acc = 0;
    final out = StringBuffer();
    for (var i = 0; out.length < fingerprintLength; i++) {
      acc = (acc << 8) | h[i];
      bits += 8;
      while (bits >= 5 && out.length < fingerprintLength) {
        bits -= 5;
        out.write(alphabet[(acc >> bits) & 31]);
      }
      acc &= (1 << bits) - 1;
    }
    return out.toString();
  }

  /// Clé propre à un élève : X25519(sa clé privée, clé publique de l'autre),
  /// puis HKDF lié à la session et aux deux clés publiques.
  static Future<SessionCrypto> deriveStudent({
    required String sessionId,
    required SimpleKeyPair mine,
    required List<int> peerPublic,
    required List<int> clientPublic,
    required List<int> serverPublic,
  }) async {
    if (peerPublic.length != 32) throw const SessionCryptoException('pair');
    final shared = await _x25519.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(peerPublic, type: KeyPairType.x25519),
    );
    final raw = await shared.extractBytes();
    // Point d'ordre faible : secret partagé nul, refusé.
    if (raw.every((b) => b == 0)) throw const SessionCryptoException('pair');
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(raw),
      nonce: utf8.encode(sessionId),
      info: [...utf8.encode(_infoStudent), ...clientPublic, ...serverPublic],
    );
    return SessionCrypto._(sessionId, key);
  }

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

  /// Affichage lisible : XXXX-XXXX-XXXX (code) ou XXXX-XXXX-XXXX-XXXX-XXXX
  /// (code + empreinte de l'enseignant).
  static String formatCode(String code) {
    final n = normalizeCode(code) ?? normalizeFullCode(code) ?? code;
    final parts = <String>[];
    for (var i = 0; i < n.length; i += 4) {
      parts.add(n.substring(i, min(i + 4, n.length)));
    }
    return parts.join('-');
  }

  /// Normalise une saisie élève (minuscules, tirets, espaces, O→0, I/L→1).
  /// Renvoie null si le code n'a pas la bonne forme.
  static String? normalizeCode(String input) => _normalize(input, codeLength);

  /// Idem pour le code complet affiché au tableau : code (12) + empreinte (8).
  static String? normalizeFullCode(String input) =>
      _normalize(input, codeLength + fingerprintLength);

  static String? _normalize(String input, int length) {
    final s = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-_.]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    if (s.length != length) return null;
    for (final c in s.split('')) {
      if (!alphabet.contains(c)) return null;
    }
    return s;
  }

  static List<int> _aad(String label, String sid, [List<int>? bind]) => [
        ...utf8.encode('$label|$sid|'),
        ...?bind,
      ];

  /// Scelle un objet JSON. `label` identifie le contexte (ex. "POST /api/v1/join"),
  /// `bind` lie le message à un autre (nonce de la requête pour une réponse).
  Future<Map<String, String>> seal(
    Map<String, dynamic> payload,
    String label, {
    List<int>? bind,
    String? tid,
  }) async {
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: _key,
      nonce: _aead.newNonce(),
      aad: _aad(label, sessionId, bind),
    );
    return {
      'sid': sessionId,
      if (tid != null) 'tid': tid,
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
