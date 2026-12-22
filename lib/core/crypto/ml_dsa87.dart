// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// ML-DSA-87 (FIPS 204) signature VERIFICATION only, pure Dart.
//
// Used to check the post-quantum half ("sig_pq") of hybrid Ed25519 +
// ML-DSA-87 signatures produced by t2c-serv / tdc-sdk (Go filippo.io/mldsa,
// Python cryptography/OpenSSL). No secret material is handled here, so
// constant-time execution is not required.
//
// Native platforms only: relies on 64-bit integer arithmetic (Keccak lanes).
import 'dart:convert';
import 'dart:typed_data';

const int _q = 8380417;
const int _n = 256;
const int _d = 13;
const int _k = 8;
const int _l = 7;
const int _tau = 60;
const int _gamma1 = 1 << 19;
const int _gamma2 = (_q - 1) ~/ 32;
const int _beta = 120; // tau * eta
const int _omega = 75;
const int _cTildeBytes = 64; // lambda / 4

const int mlDsa87PublicKeySize = 32 + _k * 320; // 2592
const int mlDsa87SignatureSize = _cTildeBytes + _l * 640 + _omega + _k; // 4627

/// Verifies an ML-DSA-87 signature (pure variant, FIPS 204 Algorithm 3).
/// [context] must be at most 255 bytes. Returns false on any malformed input.
bool mlDsa87Verify(
  List<int> publicKey,
  List<int> message,
  List<int> signature, {
  List<int> context = const [],
}) {
  if (_isWeb) {
    throw UnsupportedError('ML-DSA-87 needs 64-bit integers (native only)');
  }
  if (publicKey.length != mlDsa87PublicKeySize ||
      signature.length != mlDsa87SignatureSize ||
      context.length > 255) {
    return false;
  }
  final mPrime = <int>[0, context.length, ...context, ...message];
  return _verifyInternal(
      Uint8List.fromList(publicKey), mPrime, Uint8List.fromList(signature));
}

/// Convenience overload for a UTF-8 context string.
bool mlDsa87VerifyWithContext(List<int> publicKey, List<int> message,
        List<int> signature, String context) =>
    mlDsa87Verify(publicKey, message, signature, context: utf8.encode(context));

// dart2js represents ints as doubles: 1.0 and 1 are identical there.
final bool _isWeb = identical(1.0, 1);

bool _verifyInternal(Uint8List pk, List<int> mPrime, Uint8List sig) {
  // pkDecode
  final rho = pk.sublist(0, 32);
  final t1 =
      List<Int64List>.generate(_k, (i) => _unpackBits(pk, 32 + i * 320, 10));

  // sigDecode
  final cTilde = sig.sublist(0, _cTildeBytes);
  final z = List<Int64List>.generate(_l, (i) {
    final raw = _unpackBits(sig, _cTildeBytes + i * 640, 20);
    for (var j = 0; j < _n; j++) {
      raw[j] = _gamma1 - raw[j];
    }
    return raw;
  });
  final h = _hintUnpack(sig, _cTildeBytes + _l * 640);
  if (h == null) return false;

  // ||z||_inf < gamma1 - beta
  for (final p in z) {
    for (final c in p) {
      if (c.abs() >= _gamma1 - _beta) return false;
    }
  }

  final tr = _shake256(pk, 64);
  final mu = _shake256([...tr, ...mPrime], 64);
  final cHat = _sampleInBall(cTilde);
  _ntt(cHat);

  final zHat = <Int64List>[];
  for (final p in z) {
    final c = Int64List(_n);
    for (var j = 0; j < _n; j++) {
      c[j] = p[j] % _q;
    }
    _ntt(c);
    zHat.add(c);
  }

  final w1Encoded = BytesBuilder(copy: false);
  for (var r = 0; r < _k; r++) {
    final acc = Int64List(_n);
    for (var s = 0; s < _l; s++) {
      final a = _rejNttPoly(rho, s, r);
      final zs = zHat[s];
      for (var j = 0; j < _n; j++) {
        acc[j] = (acc[j] + a[j] * zs[j]) % _q;
      }
    }
    final t = Int64List(_n);
    for (var j = 0; j < _n; j++) {
      t[j] = (t1[r][j] << _d) % _q;
    }
    _ntt(t);
    for (var j = 0; j < _n; j++) {
      acc[j] = (acc[j] - cHat[j] * t[j]) % _q;
    }
    _invNtt(acc);

    // UseHint, then w1Encode (4 bits per coefficient).
    final packed = Uint8List(_n ~/ 2);
    for (var j = 0; j < _n; j += 2) {
      final a0 = _useHint(h[r][j], acc[j]);
      final a1 = _useHint(h[r][j + 1], acc[j + 1]);
      packed[j >> 1] = a0 | (a1 << 4);
    }
    w1Encoded.add(packed);
  }

  final cTilde2 = _shake256([...mu, ...w1Encoded.takeBytes()], _cTildeBytes);
  var diff = 0;
  for (var i = 0; i < _cTildeBytes; i++) {
    diff |= cTilde[i] ^ cTilde2[i];
  }
  return diff == 0;
}

/// Little-endian bit unpacking of 256 coefficients of [bits] bits each.
Int64List _unpackBits(Uint8List src, int offset, int bits) {
  final out = Int64List(_n);
  var acc = 0, accBits = 0, pos = offset;
  final mask = (1 << bits) - 1;
  for (var i = 0; i < _n; i++) {
    while (accBits < bits) {
      acc |= src[pos++] << accBits;
      accBits += 8;
    }
    out[i] = acc & mask;
    acc >>= bits;
    accBits -= bits;
  }
  return out;
}

/// HintBitUnpack (FIPS 204 Algorithm 21). Null when malformed.
List<Uint8List>? _hintUnpack(Uint8List sig, int offset) {
  final h = List<Uint8List>.generate(_k, (_) => Uint8List(_n));
  var index = 0;
  for (var i = 0; i < _k; i++) {
    final end = sig[offset + _omega + i];
    if (end < index || end > _omega) return null;
    final first = index;
    while (index < end) {
      if (index > first && sig[offset + index - 1] >= sig[offset + index]) {
        return null;
      }
      h[i][sig[offset + index]] = 1;
      index++;
    }
  }
  for (var i = index; i < _omega; i++) {
    if (sig[offset + i] != 0) return null;
  }
  return h;
}

int _useHint(int hint, int r) {
  // Decompose (FIPS 204 Algorithm 36), r in [0, q).
  var r0 = r % (2 * _gamma2);
  if (r0 > _gamma2) r0 -= 2 * _gamma2;
  int r1;
  if (r - r0 == _q - 1) {
    r1 = 0;
    r0 -= 1;
  } else {
    r1 = (r - r0) ~/ (2 * _gamma2);
  }
  if (hint == 0) return r1;
  const m = (_q - 1) ~/ (2 * _gamma2); // 16
  return r0 > 0 ? (r1 + 1) % m : (r1 - 1) % m;
}

Int64List _sampleInBall(Uint8List seed) {
  final c = Int64List(_n);
  final xof = _Shake(136)..absorb(seed);
  final s = xof.squeeze(8);
  var signs = 0;
  for (var i = 7; i >= 0; i--) {
    signs = (signs << 8) | s[i];
  }
  var bit = 0;
  for (var i = _n - _tau; i < _n; i++) {
    var j = xof.squeeze(1)[0];
    while (j > i) {
      j = xof.squeeze(1)[0];
    }
    c[i] = c[j];
    c[j] = ((signs >>> bit) & 1) == 1 ? _q - 1 : 1;
    bit++;
  }
  return c;
}

Int64List _rejNttPoly(Uint8List rho, int s, int r) {
  final xof = _Shake(168)..absorb([...rho, s, r]);
  final a = Int64List(_n);
  var j = 0;
  while (j < _n) {
    final b = xof.squeeze(3);
    final v = b[0] | (b[1] << 8) | ((b[2] & 0x7F) << 16);
    if (v < _q) a[j++] = v;
  }
  return a;
}

// ─── NTT (FIPS 204 Algorithms 41/42) ─────────────────────────
final Int64List _zetas = () {
  final z = Int64List(_n);
  for (var i = 0; i < _n; i++) {
    var br = 0;
    for (var b = 0; b < 8; b++) {
      br |= ((i >> b) & 1) << (7 - b);
    }
    var acc = 1, base = 1753, e = br;
    while (e > 0) {
      if (e & 1 == 1) acc = acc * base % _q;
      base = base * base % _q;
      e >>= 1;
    }
    z[i] = acc;
  }
  return z;
}();

void _ntt(Int64List w) {
  var m = 0;
  for (var len = 128; len >= 1; len >>= 1) {
    for (var start = 0; start < _n; start += 2 * len) {
      final z = _zetas[++m];
      for (var j = start; j < start + len; j++) {
        final t = z * w[j + len] % _q;
        w[j + len] = (w[j] - t) % _q;
        w[j] = (w[j] + t) % _q;
      }
    }
  }
}

void _invNtt(Int64List w) {
  var m = _n;
  for (var len = 1; len < _n; len <<= 1) {
    for (var start = 0; start < _n; start += 2 * len) {
      final z = _q - _zetas[--m];
      for (var j = start; j < start + len; j++) {
        final t = w[j];
        w[j] = (t + w[j + len]) % _q;
        w[j + len] = z * ((t - w[j + len]) % _q) % _q;
      }
    }
  }
  const f = 8347681; // 256^-1 mod q
  for (var j = 0; j < _n; j++) {
    w[j] = f * w[j] % _q;
  }
}

// ─── SHAKE128 / SHAKE256 (FIPS 202) ──────────────────────────
Uint8List _shake256(List<int> input, int outLen) =>
    (_Shake(136)..absorb(input)).squeeze(outLen);

/// Exposed for tests only (test/unit/math_verification_test.dart).
int debugUseHint(int hint, int r) => _useHint(hint, r);
void debugNtt(Int64List w) => _ntt(w);
void debugInvNtt(Int64List w) => _invNtt(w);
Int64List debugUnpackBits(Uint8List src, int bits) => _unpackBits(src, 0, bits);
List<Uint8List>? debugHintUnpack(Uint8List hint) => _hintUnpack(hint, 0);
Int64List debugSampleInBall(Uint8List seed) => _sampleInBall(seed);

/// Exposed for tests only.
Uint8List debugShake(int rateBytes, List<int> input, int outLen) =>
    (_Shake(rateBytes)..absorb(input)).squeeze(outLen);

class _Shake {
  _Shake(this._rate);

  final int _rate;
  final Int64List _st = Int64List(25);
  final Uint8List _buf = Uint8List(200);
  int _bufPos = 0;
  bool _squeezing = false;

  /// One-shot absorb: the whole input must be given in a single call.
  void absorb(List<int> data) {
    assert(!_squeezing);
    var off = 0;
    while (data.length - off >= _rate) {
      _xorBlock(data, off, _rate);
      _keccakF(_st);
      off += _rate;
    }
    final block = Uint8List(_rate)..setRange(0, data.length - off, data, off);
    block[data.length - off] ^= 0x1F;
    block[_rate - 1] ^= 0x80;
    _xorBlock(block, 0, _rate);
    _keccakF(_st);
    _squeezing = true;
    _fillBuffer();
  }

  Uint8List squeeze(int len) {
    final out = Uint8List(len);
    for (var i = 0; i < len; i++) {
      if (_bufPos == _rate) {
        _keccakF(_st);
        _fillBuffer();
      }
      out[i] = _buf[_bufPos++];
    }
    return out;
  }

  void _xorBlock(List<int> data, int off, int len) {
    for (var i = 0; i < len; i++) {
      _st[i >> 3] ^= (data[off + i] & 0xFF) << (8 * (i & 7));
    }
  }

  void _fillBuffer() {
    for (var i = 0; i < _rate; i++) {
      _buf[i] = (_st[i >> 3] >>> (8 * (i & 7))) & 0xFF;
    }
    _bufPos = 0;
  }
}

const List<int> _rc = [
  0x0000000000000001, 0x0000000000008082, 0x800000000000808A, //
  0x8000000080008000, 0x000000000000808B, 0x0000000080000001,
  0x8000000080008081, 0x8000000000008009, 0x000000000000008A,
  0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
  0x000000008000808B, 0x800000000000008B, 0x8000000000008089,
  0x8000000000008003, 0x8000000000008002, 0x8000000000000080,
  0x000000000000800A, 0x800000008000000A, 0x8000000080008081,
  0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
];
const List<int> _rotc = [
  1, 3, 6, 10, 15, 21, 28, 36, 45, 55, 2, 14, //
  27, 41, 56, 8, 25, 43, 62, 18, 39, 61, 20, 44,
];
const List<int> _piln = [
  10, 7, 11, 17, 18, 3, 5, 16, 8, 21, 24, 4, //
  15, 23, 19, 13, 12, 2, 20, 14, 22, 9, 6, 1,
];

int _rotl(int x, int n) => (x << n) | (x >>> (64 - n));

void _keccakF(Int64List st) {
  final bc = Int64List(5);
  for (var round = 0; round < 24; round++) {
    for (var i = 0; i < 5; i++) {
      bc[i] = st[i] ^ st[i + 5] ^ st[i + 10] ^ st[i + 15] ^ st[i + 20];
    }
    for (var i = 0; i < 5; i++) {
      final t = bc[(i + 4) % 5] ^ _rotl(bc[(i + 1) % 5], 1);
      for (var j = 0; j < 25; j += 5) {
        st[j + i] ^= t;
      }
    }
    var t = st[1];
    for (var i = 0; i < 24; i++) {
      final j = _piln[i];
      final tmp = st[j];
      st[j] = _rotl(t, _rotc[i]);
      t = tmp;
    }
    for (var j = 0; j < 25; j += 5) {
      for (var i = 0; i < 5; i++) {
        bc[i] = st[j + i];
      }
      for (var i = 0; i < 5; i++) {
        st[j + i] ^= (~bc[(i + 1) % 5]) & bc[(i + 2) % 5];
      }
    }
    st[0] ^= _rc[round];
  }
}
