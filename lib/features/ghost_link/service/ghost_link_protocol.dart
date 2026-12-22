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
//               sender public key and an Ed25519 signature.
// Binding     : each side of a TCP connection first sends a clear `hello`
//               with a random 128-bit nonce. Every signed packet carries
//               `chal` (the nonce the receiver sent on this socket) and `to`
//               (the receiver's device id, empty only in a handshake sent
//               before the receiver is known), so a packet cannot be
//               replayed on another connection or to another device.
// Replay      : timestamp window + bounded LRU of seen message ids, with
//               per-sender floors that never exceed the local clock.
// ============================================================
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:cryptography/cryptography.dart';

const int ghostLinkProtocolVersion = 4;

/// Messages older than this are rejected.
const Duration ghostLinkReplayWindow = Duration(minutes: 5);

/// Tolerated clock skew for messages dated in the future.
const Duration ghostLinkClockSkew = Duration(minutes: 2);

const String _kDomain = 'T2DECODE/GhostLink/v4';

/// PBKDF2 iterations for the room key (OWASP 2023, PBKDF2-HMAC-SHA256).
const int ghostLinkPbkdf2Iterations = 600000;

// Fixed public salt for PBKDF2 (UTF-8 of 'TUTODECODE_GHOSTLINK_V2_SALT' + 4 zero bytes).
final List<int> _kRoomKeySalt = [
  ...utf8.encode('TUTODECODE_GHOSTLINK_V2_SALT'),
  0,
  0,
  0,
  0,
];

/// Why a password typed by hand is too weak for a room, or null if it is
/// accepted: at least 12 characters, 6 different ones, and not letters only
/// (a single dictionary word).
String? ghostLinkPasswordProblem(String password) {
  if (password.length < 12) return 'Au moins 12 caractères.';
  if (password.runes.toSet().length < 6 ||
      RegExp(r'^[A-Za-zÀ-ÿ]+$').hasMatch(password)) {
    return 'Mot de passe trop simple : mélangez des mots, chiffres ou '
        'symboles.';
  }
  return null;
}

/// True for a hello nonce: 128 bits as 32 lowercase hex characters.
bool ghostLinkIsNonce(Object? value) =>
    value is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(value);

/// Short fingerprint of a device id to compare aloud ('1a2b 3c4d 5e6f 7a8b'),
/// or '' for an id that is not a key fingerprint (manual peer).
String ghostShortFingerprint(String deviceId) {
  if (!RegExp(r'^ghost_[0-9a-f]{32}$').hasMatch(deviceId)) return '';
  final hex = deviceId.substring(6, 22);
  return [for (var i = 0; i < 16; i += 4) hex.substring(i, i + 4)].join(' ');
}

/// PBKDF2-HMAC-SHA256 master key bytes for [password]. Top-level so that it
/// can run in another isolate (it takes about a second).
Future<List<int>> ghostLinkMasterKeyBytes(String password,
        {int iterations = ghostLinkPbkdf2Iterations}) async =>
    (await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    ).deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: _kRoomKeySalt,
    ))
        .extractBytes();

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
  }) async =>
      fromMasterKey(SecretKey(
          await ghostLinkMasterKeyBytes(password, iterations: iterations)));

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
/// the window has to be evicted, its timestamp becomes a floor for its
/// sender: any later message of that sender dated at or before it is
/// rejected, so eviction never re-opens a replay hole (at worst a very late
/// legitimate message is dropped). One sender's floor never blocks another
/// sender, so a sender dating its messages in the future only delays its own.
/// The floor is not capped at the local clock: an evicted future-dated id
/// could then be replayed. Only when [maxEntries] senders hold a floor does
/// an eviction raise the floor shared by every sender.
class GhostReplayGuard {
  final Duration window;
  final Duration skew;
  final int maxEntries;
  final DateTime Function() _now;

  // Key: sender + '\n' + id; value: timestamp.
  final LinkedHashMap<String, int> _seen = LinkedHashMap<String, int>();
  final Map<String, int> _floors = {};
  // Floor for every sender, used only when [_floors] is full.
  int _floorMs = 0;

  GhostReplayGuard({
    this.window = ghostLinkReplayWindow,
    this.skew = ghostLinkClockSkew,
    this.maxEntries = 4096,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  int get length => _seen.length;

  /// Returns null if accepted (and records [id] for [sender]), else the
  /// rejection reason.
  GhostRejection? check(String id, int tsMs, {String sender = ''}) {
    final nowMs = _now().millisecondsSinceEpoch;
    if (tsMs < nowMs - window.inMilliseconds) return GhostRejection.stale;
    if (tsMs > nowMs + skew.inMilliseconds) return GhostRejection.future;
    if (tsMs <= max(_floorMs, _floors[sender] ?? 0)) {
      return GhostRejection.stale;
    }

    // Purge expired entries (insertion order ~ arrival order).
    final cutoff = nowMs - window.inMilliseconds - skew.inMilliseconds;
    _seen.removeWhere((_, ts) => ts < cutoff);
    _floors.removeWhere((_, ts) => ts < cutoff);

    final key = '$sender\n$id';
    if (_seen.containsKey(key)) return GhostRejection.replay;

    while (_seen.length >= maxEntries) {
      final oldest = _seen.keys.first;
      final floor = _seen.remove(oldest)!;
      final owner = oldest.substring(0, oldest.indexOf('\n'));
      if (_floors.containsKey(owner) || _floors.length < maxEntries) {
        if (floor > (_floors[owner] ?? 0)) _floors[owner] = floor;
      } else if (floor > _floorMs) {
        _floorMs = floor;
      }
    }
    _seen[key] = tsMs;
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

  /// Signed for another connection (`chal`) or another device (`to`).
  misdirected,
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

  /// Device id the sender signed the packet for ('' before it knew it).
  final String recipient;
  final Map<String, dynamic> body;

  GhostOpened(
    this.messageId,
    this.timestampMs,
    this.senderId,
    this.senderPublicKey,
    this.recipient,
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
  final GhostReplayGuard replayGuard;
  final DateTime Function() _now;

  final AesGcm _cipher = AesGcm.with256bits();
  final Ed25519 _ed25519 = Ed25519();

  GhostLinkCodec({
    required this.keys,
    required this.identity,
    GhostReplayGuard? replayGuard,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        replayGuard = replayGuard ?? GhostReplayGuard(now: now);

  List<int> get _aad => utf8.encode('$_kDomain|msg|${keys.roomId}');

  /// Encrypts and signs [body] for the connection whose receiver sent the
  /// hello nonce [chal], and for the device [to] ('' only in a handshake to a
  /// receiver not yet known). The message id and timestamp live inside the
  /// AEAD-covered plaintext and are covered by the sender signature.
  Future<GhostSealed> seal(Map<String, dynamic> body,
      {required String chal, String to = ''}) async {
    final mid = ghostLinkRandomHex(16);
    final ts = _now().millisecondsSinceEpoch;
    final signed = jsonEncode({
      'mid': mid,
      'ts': ts,
      'room': keys.roomId,
      'from': identity.deviceId,
      'to': to,
      'chal': chal,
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

  /// Decrypts, authenticates and replay-checks a wire packet received on the
  /// connection where this device sent the hello nonce [chal].
  Future<GhostOpenResult> open(Map<String, dynamic> packet,
      {required String chal}) async {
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
      if (mid.length < 16) {
        return const GhostOpenResult.rejected(GhostRejection.malformed);
      }
      final to = inner['to'] as String;
      if (inner['chal'] != chal || (to.isNotEmpty && to != identity.deviceId)) {
        return const GhostOpenResult.rejected(GhostRejection.misdirected);
      }

      final rejection = replayGuard.check(mid, ts, sender: from);
      if (rejection != null) return GhostOpenResult.rejected(rejection);
      return GhostOpenResult.ok(GhostOpened(mid, ts, from, pk, to, body));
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
        replayGuard = replayGuard ?? GhostReplayGuard(now: now);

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
  /// stale or replayed).
  Future<GhostAnnounce?> verify(Map<String, dynamic> d) async {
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
      if (replayGuard.check('${d['n']}', d['ts'] as int, sender: id) != null) {
        return null;
      }
      return GhostAnnounce(id, d['name'] as String, d['ip'] as String, pk);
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
