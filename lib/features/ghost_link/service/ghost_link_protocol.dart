// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// ============================================================
// GhostLink protocol v4 — pure crypto layer (no I/O, unit-testable).
//
// Room keys   : PBKDF2-HMAC-SHA256(password) -> master key, then
//               HKDF-SHA256 with distinct domain strings for:
//               - message key (AES-256-GCM),
//               - announce key (HMAC-SHA256 on UDP discovery),
//               - public room id (32-bit tag broadcast on the LAN).
// Identity    : random per-device Ed25519 key pair. Device id is a
//               fingerprint of the public key; only the public key is sent.
// Envelope    : AES-256-GCM, AAD bound to protocol version + room id.
//               Plaintext carries a random message id, a timestamp, the
//               sender public key and an Ed25519 signature. On TCP the
//               signed content also carries the channel nonce chosen by the
//               receiver for this very connection (challenge-response), so a
//               packet is only valid on the connection it was made for.
// Replay      : timestamp window + bounded LRU of seen message ids, one
//               guard per verified sender.
// ============================================================
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show compute;

/// v4: channel-bound envelopes, fixed-format ids, domain-separated salt and
/// 600k PBKDF2 iterations. v3 peers are refused (their keys differ anyway).
const int ghostLinkProtocolVersion = 4;

/// Messages older than this are rejected.
const Duration ghostLinkReplayWindow = Duration(minutes: 5);

/// Tolerated clock skew for messages dated in the future.
const Duration ghostLinkClockSkew = Duration(minutes: 2);

/// Announces are only valid for a short time: a captured one is of no use
/// a minute later.
const Duration ghostLinkAnnounceWindow = Duration(seconds: 60);
const Duration ghostLinkAnnounceSkew = Duration(seconds: 60);

/// PBKDF2-HMAC-SHA256 cost (OWASP 2023 minimum for this PRF).
const int ghostLinkPbkdf2Iterations = 600000;

const String _kDomain = 'T2DECODE/GhostLink/v4';

// Public salt for PBKDF2. It cannot be secret nor per-room without a
// side channel to share it, so the real protections are the iteration count
// and the fact that no packet sealed with the room key is ever sent to a
// peer that has not proved it knows that key first (no offline oracle).
final List<int> _kRoomKeySalt = utf8.encode('TUTODECODE_GHOSTLINK_V4_SALT');

Future<List<int>> _pbkdf2RoomKey(List<Object> args) async {
  final k = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: args[1] as int,
    bits: 256,
  ).deriveKey(
    secretKey: SecretKey(utf8.encode(args[0] as String)),
    nonce: _kRoomKeySalt,
  );
  return k.extractBytes();
}

final RegExp _kHexId32 = RegExp(r'^[0-9a-f]{32}$');
final RegExp _kHexId16 = RegExp(r'^[0-9a-f]{16}$');

/// Whether [s] is a well-formed channel nonce / message id (32 hex chars).
bool ghostLinkIsId32(Object? s) => s is String && _kHexId32.hasMatch(s);

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Cryptographically random hex string of [byteLength] bytes.
String ghostLinkRandomHex([int byteLength = 16]) {
  final rand = Random.secure();
  return _hex(List<int>.generate(byteLength, (_) => rand.nextInt(256)));
}

// ─── Room keys ───────────────────────────────────────────────
class GhostRoomKeys {
  final SecretKey messageKey;
  final SecretKey announceKey;

  /// Public, non-secret room identifier (8 hex chars), derived via HKDF
  /// from the PBKDF2 master key — never directly from the password.
  final String roomId;

  GhostRoomKeys._(this.messageKey, this.announceKey, this.roomId);

  static Future<GhostRoomKeys> derive(
    String password, {
    int iterations = ghostLinkPbkdf2Iterations,
  }) async {
    // 600k itérations en Dart pur : hors du fil de l'interface.
    final masterBytes = await compute(_pbkdf2RoomKey, [password, iterations]);
    return fromMasterKey(SecretKey(masterBytes));
  }

  static Future<GhostRoomKeys> fromMasterKey(SecretKey master) async {
    Future<SecretKey> expand(String label, int length) =>
        Hkdf(hmac: Hmac.sha256(), outputLength: length).deriveKey(
          secretKey: master,
          nonce: utf8.encode(_kDomain),
          info: utf8.encode('$_kDomain/$label'),
        );

    final messageKey = await expand('message-key', 32);
    final announceKey = await expand('announce-key', 32);
    final roomIdBytes = await (await expand('room-id', 4)).extractBytes();
    return GhostRoomKeys._(messageKey, announceKey, _hex(roomIdBytes));
  }
}

// ─── Device identity ─────────────────────────────────────────
class GhostDeviceIdentity {
  final SimpleKeyPair keyPair;
  final List<int> publicKey;

  GhostDeviceIdentity._(this.keyPair, this.publicKey);

  String get publicKeyB64 => base64Encode(publicKey);
  String get deviceId => ghostLinkDeviceId(publicKey);

  static Future<GhostDeviceIdentity> fromSeed(List<int> seed) async {
    if (seed.length != 32) {
      throw ArgumentError('Ed25519 seed must be 32 bytes');
    }
    final kp = await Ed25519().newKeyPairFromSeed(seed);
    final pub = await kp.extractPublicKey();
    return GhostDeviceIdentity._(kp, List<int>.unmodifiable(pub.bytes));
  }

  /// Fresh random 32-byte seed (to be persisted in secure storage).
  static List<int> newSeed() {
    final rand = Random.secure();
    return List<int>.generate(32, (_) => rand.nextInt(256));
  }
}

/// Device id = 'ghost_' + first 16 bytes of SHA-256(public key), hex.
String ghostLinkDeviceId(List<int> publicKey) {
  final digest = pkg_crypto.sha256.convert(publicKey).bytes;
  return 'ghost_${_hex(digest.sublist(0, 16))}';
}

// ─── Replay guard ────────────────────────────────────────────
/// Rejects stale/future timestamps and already-seen ids within the window.
///
/// The seen-id set is bounded (LRU by insertion). When an entry still inside
/// the window has to be evicted, its timestamp becomes a floor: any later
/// message dated at or before it is rejected, so eviction never re-opens a
/// replay hole (at worst a very late legitimate message is dropped).
class GhostReplayGuard {
  final Duration window;
  final Duration skew;
  final int maxEntries;
  final DateTime Function() _now;

  final LinkedHashMap<String, int> _seen = LinkedHashMap<String, int>();
  int _floorMs = 0;

  GhostReplayGuard({
    this.window = ghostLinkReplayWindow,
    this.skew = ghostLinkClockSkew,
    this.maxEntries = 4096,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  int get length => _seen.length;

  /// Number of ids still inside the window.
  int get activeCount {
    final nowMs = _now().millisecondsSinceEpoch;
    final cutoff = nowMs - window.inMilliseconds - skew.inMilliseconds;
    _seen.removeWhere((_, ts) => ts < cutoff);
    return _seen.length;
  }

  /// Returns null if accepted (and records [id]), else the rejection reason.
  GhostRejection? check(String id, int tsMs) {
    final nowMs = _now().millisecondsSinceEpoch;
    if (tsMs < nowMs - window.inMilliseconds) return GhostRejection.stale;
    if (tsMs > nowMs + skew.inMilliseconds) return GhostRejection.future;
    if (tsMs <= _floorMs) return GhostRejection.stale;

    // Purge expired entries (insertion order ~ arrival order).
    final cutoff = nowMs - window.inMilliseconds - skew.inMilliseconds;
    _seen.removeWhere((_, ts) => ts < cutoff);

    if (_seen.containsKey(id)) return GhostRejection.replay;

    while (_seen.length >= maxEntries) {
      final oldest = _seen.keys.first;
      final ts = _seen.remove(oldest)!;
      if (ts > _floorMs) _floorMs = ts;
    }
    _seen[id] = tsMs;
    return null;
  }
}

enum GhostRejection {
  malformed,
  legacy,
  tampered,
  badSignature,
  stale,
  future,
  replay,
  overloaded,
  badChannel,
}

// ─── Encrypted envelope ──────────────────────────────────────
class GhostSealed {
  final String messageId;
  final int timestampMs;

  /// JSON line to write on the socket (without the trailing newline).
  final String wire;

  GhostSealed(this.messageId, this.timestampMs, this.wire);
}

class GhostOpened {
  final String messageId;
  final int timestampMs;
  final String senderId;
  final List<int> senderPublicKey;
  final Map<String, dynamic> body;

  GhostOpened(
    this.messageId,
    this.timestampMs,
    this.senderId,
    this.senderPublicKey,
    this.body,
  );
}

class GhostOpenResult {
  final GhostOpened? message;
  final GhostRejection? rejection;

  const GhostOpenResult.ok(GhostOpened this.message) : rejection = null;
  const GhostOpenResult.rejected(GhostRejection this.rejection)
      : message = null;

  bool get isOk => message != null;
}

class GhostLinkCodec {
  final GhostRoomKeys keys;
  final GhostDeviceIdentity identity;
  final DateTime Function() _now;

  /// One guard per verified sender: a member cannot evict the ids of the
  /// others nor push a shared floor into the future. An explicit
  /// [sharedGuard] (tests) replaces them.
  final GhostReplayGuard? _sharedGuard;
  final Map<String, GhostReplayGuard> _guards = {};
  static const int maxSenders = 256;

  final AesGcm _cipher = AesGcm.with256bits();
  final Ed25519 _ed25519 = Ed25519();

  GhostLinkCodec({
    required this.keys,
    required this.identity,
    GhostReplayGuard? replayGuard,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        _sharedGuard = replayGuard;

  GhostReplayGuard? _guardFor(String senderId) {
    final shared = _sharedGuard;
    if (shared != null) return shared;
    final existing = _guards[senderId];
    if (existing != null) return existing;
    if (_guards.length >= maxSenders) {
      _guards.removeWhere((_, g) => g.activeCount == 0);
      if (_guards.length >= maxSenders) return null;
    }
    return _guards[senderId] = GhostReplayGuard(maxEntries: 512, now: _now);
  }

  List<int> get _aad => utf8.encode('$_kDomain|msg|${keys.roomId}');

  /// Encrypts and signs [body]. The message id and timestamp live inside the
  /// AEAD-covered plaintext and are covered by the sender signature.
  ///
  /// [channel] is the nonce the receiver announced for this connection: the
  /// packet then only opens on that connection (not on another receiver, not
  /// reflected back to its sender, not after a restart).
  Future<GhostSealed> seal(Map<String, dynamic> body, {String? channel}) async {
    final mid = ghostLinkRandomHex(16);
    final ts = _now().millisecondsSinceEpoch;
    final signed = jsonEncode({
      'mid': mid,
      'ts': ts,
      'room': keys.roomId,
      'from': identity.deviceId,
      if (channel != null) 'ch': channel,
      'body': body,
    });
    final sig = await _ed25519.sign(
      utf8.encode(signed),
      keyPair: identity.keyPair,
    );
    final plain = jsonEncode({
      's': signed,
      'pk': identity.publicKeyB64,
      'sig': base64Encode(sig.bytes),
    });
    final box = await _cipher.encrypt(
      utf8.encode(plain),
      secretKey: keys.messageKey,
      nonce: _cipher.newNonce(),
      aad: _aad,
    );
    final wire = jsonEncode({
      'type': 'secure_msg',
      'v': ghostLinkProtocolVersion,
      'iv': base64Encode(box.nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
    return GhostSealed(mid, ts, wire);
  }

  /// Decrypts, authenticates and replay-checks a wire packet. With
  /// [expectedChannel], the signed channel nonce must be exactly that one.
  Future<GhostOpenResult> open(
    Map<String, dynamic> packet, {
    String? expectedChannel,
  }) async {
    if (packet['type'] != 'secure_msg') {
      return const GhostOpenResult.rejected(GhostRejection.malformed);
    }
    final v = packet['v'];
    if (v is! int || v < ghostLinkProtocolVersion) {
      return const GhostOpenResult.rejected(GhostRejection.legacy);
    }
    final iv = packet['iv'], ct = packet['ct'], mac = packet['mac'];
    if (iv is! String || ct is! String || mac is! String) {
      return const GhostOpenResult.rejected(GhostRejection.malformed);
    }

    List<int> clear;
    try {
      clear = await _cipher.decrypt(
        SecretBox(
          base64Decode(ct),
          nonce: base64Decode(iv),
          mac: Mac(base64Decode(mac)),
        ),
        secretKey: keys.messageKey,
        aad: _aad,
      );
    } catch (_) {
      return const GhostOpenResult.rejected(GhostRejection.tampered);
    }

    try {
      final outer = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
      final signed = outer['s'] as String;
      final pk = base64Decode(outer['pk'] as String);
      final sig = base64Decode(outer['sig'] as String);
      if (pk.length != 32) {
        return const GhostOpenResult.rejected(GhostRejection.badSignature);
      }
      final ok = await _ed25519.verify(
        utf8.encode(signed),
        signature: Signature(
          sig,
          publicKey: SimplePublicKey(pk, type: KeyPairType.ed25519),
        ),
      );
      if (!ok) {
        return const GhostOpenResult.rejected(GhostRejection.badSignature);
      }

      final inner = jsonDecode(signed) as Map<String, dynamic>;
      final mid = inner['mid'] as String;
      final ts = inner['ts'] as int;
      final from = inner['from'] as String;
      final body = inner['body'] as Map<String, dynamic>;
      if (inner['room'] != keys.roomId || from != ghostLinkDeviceId(pk)) {
        return const GhostOpenResult.rejected(GhostRejection.badSignature);
      }
      // Fixed format, checked before anything is remembered.
      if (!ghostLinkIsId32(mid)) {
        return const GhostOpenResult.rejected(GhostRejection.malformed);
      }
      if (expectedChannel != null && inner['ch'] != expectedChannel) {
        return const GhostOpenResult.rejected(GhostRejection.badChannel);
      }

      final guard = _guardFor(from);
      if (guard == null) {
        return const GhostOpenResult.rejected(GhostRejection.overloaded);
      }
      final rejection = guard.check(mid, ts);
      if (rejection != null) return GhostOpenResult.rejected(rejection);
      return GhostOpenResult.ok(GhostOpened(mid, ts, from, pk, body));
    } catch (_) {
      return const GhostOpenResult.rejected(GhostRejection.malformed);
    }
  }
}

// ─── Authenticated UDP discovery ─────────────────────────────
class GhostAnnounce {
  final String id;
  final String name;
  final String ip;
  final List<int> publicKey;

  GhostAnnounce(this.id, this.name, this.ip, this.publicKey);
}

class GhostAnnounceCodec {
  final GhostRoomKeys keys;
  final GhostReplayGuard replayGuard;
  final DateTime Function() _now;
  final Hmac _hmac = Hmac.sha256();

  GhostAnnounceCodec({
    required this.keys,
    GhostReplayGuard? replayGuard,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        replayGuard = replayGuard ??
            GhostReplayGuard(
              window: ghostLinkAnnounceWindow,
              skew: ghostLinkAnnounceSkew,
              maxEntries: 1024,
              now: now,
            );

  static const int maxNameLength = 32;

  String _canonical(Map<String, dynamic> d) => jsonEncode([
        _kDomain,
        'announce',
        d['id'],
        d['name'],
        d['ip'],
        d['room'],
        d['ts'],
        d['n'],
        d['pk'],
      ]);

  Future<String> _tag(Map<String, dynamic> d) async {
    final mac = await _hmac.calculateMac(
      utf8.encode(_canonical(d)),
      secretKey: keys.announceKey,
    );
    return base64Encode(mac.bytes.sublist(0, 16));
  }

  Future<String> build({
    required GhostDeviceIdentity identity,
    required String name,
    required String ip,
  }) async {
    final safeName =
        name.length > maxNameLength ? name.substring(0, maxNameLength) : name;
    final d = <String, dynamic>{
      'type': 'announce',
      'v': ghostLinkProtocolVersion,
      'id': identity.deviceId,
      'name': safeName,
      'ip': ip,
      'room': keys.roomId,
      'ts': _now().millisecondsSinceEpoch,
      'n': ghostLinkRandomHex(8),
      'pk': identity.publicKeyB64,
    };
    d['tag'] = await _tag(d);
    return jsonEncode(d);
  }

  /// Returns the verified announce, or null (other room, legacy, forged,
  /// stale or replayed). With [sourceIp], an announce whose authenticated
  /// `ip` field is not the datagram's source address is refused: a captured
  /// announce re-sent from another host binds nothing.
  Future<GhostAnnounce?> verify(
    Map<String, dynamic> d, {
    String? sourceIp,
  }) async {
    try {
      if (d['type'] != 'announce' || d['v'] != ghostLinkProtocolVersion) {
        return null;
      }
      if (d['room'] != keys.roomId) return null;
      final tag = d['tag'] as String;
      final expected = await _tag(d);
      if (!_constantTimeEquals(utf8.encode(tag), utf8.encode(expected))) {
        return null;
      }
      final id = d['id'] as String;
      final pk = base64Decode(d['pk'] as String);
      if (pk.length != 32 || id != ghostLinkDeviceId(pk)) return null;
      final n = d['n'];
      if (n is! String || !_kHexId16.hasMatch(n)) return null;
      final name = d['name'] as String;
      final ip = d['ip'] as String;
      if (name.length > maxNameLength || ip.length > 45) return null;
      if (sourceIp != null && ip != sourceIp) return null;
      if (replayGuard.check(n, d['ts'] as int) != null) return null;
      return GhostAnnounce(id, name, ip, pk);
    } catch (_) {
      return null;
    }
  }
}

bool _constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
