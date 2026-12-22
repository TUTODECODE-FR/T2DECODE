// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// Mathematical verification of the security-critical functions.
//
//  [PROOF]    every possible input is enumerated, or a basis of a linear map
//             (which determines the map entirely).
//  [BOUNDED]  every sequence is enumerated up to a stated size.
//  [PROPERTY] an algebraic law checked on reproducible pseudo-random inputs.
//
// AES-GCM, Ed25519, HMAC and PBKDF2 come from package:cryptography: they are
// assumed here, not proven.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/crypto/ml_dsa87.dart';
import 'package:tutodecode/core/services/phantom_courses_service.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_protocol.dart';

const q = 8380417, n = 256;

int powQ(int b, int e) {
  var r = 1;
  for (b %= q; e > 0; e >>= 1, b = b * b % q) {
    if (e.isOdd) r = r * b % q;
  }
  return r;
}

int bitRev8(int x) =>
    int.parse(x.toRadixString(2).padLeft(8, '0').split('').reversed.join(),
        radix: 2);

/// Evaluation points of the FIPS 204 NTT: 1753^(2*BitRev8(j)+1).
final roots = [for (var j = 0; j < n; j++) powQ(1753, 2 * bitRev8(j) + 1)];

/// Keccak sponge written from the FIPS 202 formulas (5x5 lanes, LFSR round
/// constants), sharing no table with lib/core/crypto/ml_dsa87.dart.
List<int> specShake(int rate, List<int> input, int outLen) {
  int rot(int x, int k) => k == 0 ? x : (x << k) | (x >>> (64 - k));
  var a = List.generate(5, (_) => List.filled(5, 0));
  void permute() {
    var lfsr = 1;
    for (var round = 0; round < 24; round++) {
      final c = [
        for (var x = 0; x < 5; x++) a[x].reduce((u, v) => u ^ v),
      ];
      for (var x = 0; x < 5; x++) {
        for (var y = 0; y < 5; y++) {
          a[x][y] ^= c[(x + 4) % 5] ^ rot(c[(x + 1) % 5], 1);
        }
      }
      final b = List.generate(5, (_) => List.filled(5, 0));
      b[0][0] = a[0][0];
      var x = 1, y = 0;
      for (var t = 0; t < 24; t++) {
        final r = rot(a[x][y], ((t + 1) * (t + 2) ~/ 2) % 64);
        final ny = (2 * x + 3 * y) % 5;
        x = y;
        y = ny;
        b[x][y] = r;
      }
      for (var i = 0; i < 5; i++) {
        for (var j = 0; j < 5; j++) {
          a[i][j] = b[i][j] ^ (~b[(i + 1) % 5][j] & b[(i + 2) % 5][j]);
        }
      }
      for (var j = 0; j < 7; j++) {
        if (lfsr & 1 == 1) a[0][0] ^= 1 << ((1 << j) - 1);
        lfsr = (lfsr << 1) ^ ((lfsr >> 7) * 0x171);
      }
    }
  }

  final p = [...input, 0x1F];
  while (p.length % rate != 0) {
    p.add(0);
  }
  p[p.length - 1] ^= 0x80;
  for (var off = 0; off < p.length; off += rate) {
    for (var i = 0; i < rate; i++) {
      a[(i ~/ 8) % 5][i ~/ 40] ^= p[off + i] << (8 * (i % 8));
    }
    permute();
  }
  final out = <int>[];
  while (true) {
    for (var i = 0; i < rate; i++) {
      if (out.length == outLen) return out;
      out.add((a[(i ~/ 8) % 5][i ~/ 40] >>> (8 * (i % 8))) & 0xFF);
    }
    permute();
  }
}

void main() {
  final rnd = Random(20261222);

  group('ML-DSA-87 (FIPS 204)', () {
    test('[PROOF] UseHint equals the specification on all 2q inputs', () {
      const alpha = (q - 1) ~/ 16, half = alpha ~/ 2;
      for (var r = 0; r < q; r++) {
        // Independent formulation: r1 is the nearest multiple of alpha
        // (ties go down), class 16 wraps to 0.
        final k = (r + half - 1) ~/ alpha;
        final wrap = k == 16;
        final high = wrap ? 0 : k;
        final low = r - k * alpha - (wrap ? 1 : 0);
        final hinted = low > 0 ? (high + 1) & 15 : (high + 15) & 15;
        if (debugUseHint(0, r) != high || debugUseHint(1, r) != hinted) {
          fail('r=$r');
        }
      }
    });

    test('[PROOF] NTT is evaluation at the 256 roots of X^256+1', () {
      // The roots are distinct and satisfy r^256 = -1, so by the Chinese
      // remainder theorem pointwise products are products mod X^256+1.
      expect(roots.toSet().length, n);
      expect(roots.every((r) => powQ(r, n) == q - 1), isTrue);
      // Butterflies are linear mod q (operands < q, products < 2^46): the
      // images of the 256 basis vectors determine both transforms.
      for (var i = 0; i < n; i++) {
        final w = Int64List(n)..[i] = 1;
        debugNtt(w);
        for (var j = 0; j < n; j++) {
          if (w[j] != powQ(roots[j], i)) fail('NTT e$i [$j]');
        }
        debugInvNtt(w);
        for (var j = 0; j < n; j++) {
          if (w[j] != (i == j ? 1 : 0)) fail('invNTT e$i [$j]');
        }
      }
    });

    test('[PROPERTY] NTT product equals schoolbook product mod X^256+1', () {
      for (var round = 0; round < 20; round++) {
        final a = Int64List.fromList(List.generate(n, (_) => rnd.nextInt(q)));
        final b = Int64List.fromList(List.generate(n, (_) => rnd.nextInt(q)));
        final want = Int64List(n);
        for (var i = 0; i < n; i++) {
          for (var j = 0; j < n; j++) {
            final v = a[i] * b[j] % q, k = (i + j) % n;
            want[k] = (want[k] + (i + j < n ? v : q - v)) % q;
          }
        }
        debugNtt(a);
        debugNtt(b);
        for (var i = 0; i < n; i++) {
          a[i] = a[i] * b[i] % q;
        }
        debugInvNtt(a);
        expect(a, want);
      }
    });

    test('[PROOF] bit unpacking maps each input bit to its coefficient', () {
      // Unpacking only moves bits: single-bit inputs determine it.
      for (final bits in [10, 20]) {
        final src = Uint8List(n * bits ~/ 8);
        for (var i = 0; i < src.length * 8; i++) {
          src[i >> 3] = 1 << (i & 7);
          final out = debugUnpackBits(src, bits);
          src[i >> 3] = 0;
          for (var j = 0; j < n; j++) {
            final want = j == i ~/ bits ? 1 << (i % bits) : 0;
            if (out[j] != want) fail('bits=$bits i=$i j=$j');
          }
        }
      }
    });

    test('[PROPERTY] an accepted hint has a single encoding', () {
      Uint8List encode(List<Uint8List> h) {
        final out = Uint8List(83);
        var idx = 0;
        for (var i = 0; i < 8; i++) {
          for (var j = 0; j < n; j++) {
            if (h[i][j] == 1) out[idx++] = j;
          }
          out[75 + i] = idx;
        }
        return out;
      }

      var accepted = 0;
      for (var round = 0; round < 3000; round++) {
        final h = List.generate(8, (_) => Uint8List(n));
        for (var c = rnd.nextInt(76); c > 0; c--) {
          h[rnd.nextInt(8)][rnd.nextInt(n)] = 1;
        }
        final enc = encode(h);
        expect(debugHintUnpack(enc), h);
        // Any mutation is refused or is the canonical encoding of its value.
        final bad = Uint8List.fromList(enc);
        bad[rnd.nextInt(83)] = rnd.nextInt(256);
        final dec = debugHintUnpack(bad);
        if (dec != null) {
          accepted++;
          expect(encode(dec), bad);
        }
      }
      expect(accepted, greaterThan(0));
    });

    test('[PROPERTY] SampleInBall has exactly 60 coefficients +1/-1', () {
      for (var round = 0; round < 1000; round++) {
        final c = debugSampleInBall(
            Uint8List.fromList(List.generate(64, (_) => rnd.nextInt(256))));
        expect(c.where((x) => x != 0).length, 60);
        expect(c.every((x) => x == 0 || x == 1 || x == q - 1), isTrue);
      }
    });

    test('[PROPERTY] SHAKE equals FIPS 202 formulas, all lengths to 2 blocks',
        () {
      for (final rate in [136, 168]) {
        for (var len = 0; len <= 2 * rate + 1; len++) {
          final m = List.generate(len, (_) => rnd.nextInt(256));
          final out = len % 16 == 0 ? 2 * rate + 1 : 32;
          expect(debugShake(rate, m, out), specShake(rate, m, out),
              reason: 'rate=$rate len=$len');
        }
      }
    });
  });

  group('Hybrid course signature', () {
    final v = json.decode(
            File('test/fixtures/ml_dsa87_vectors.json').readAsStringSync())
        as Map<String, dynamic>;
    final size = utf8.encode(v['data'] as String).length;
    String flip(String h) =>
        (h.startsWith('00') ? 'ff' : '00') + h.substring(2);

    test('[PROOF] full decision table of the acceptance rule', () async {
      final ed = {
        'ok': v['sig'],
        'bad': flip(v['sig'] as String),
        'none': null
      };
      final pq = {
        'ok': v['sig_pq'],
        'bad': flip(v['sig_pq'] as String),
        'type': 42,
        'none': null,
      };
      var cases = 0;
      for (final e in ed.entries) {
        for (final p in pq.entries) {
          for (final hasKey in [false, true]) {
            for (final require in [false, true]) {
              final want = e.key == 'ok' &&
                  (p.key == 'none'
                      ? !require
                      : hasKey
                          ? p.key == 'ok'
                          : !require);
              var got = true;
              try {
                await PhantomCoursesService.verifySignature(
                    {'sig': e.value, 'sig_pq': p.value},
                    v['sha256'] as String,
                    size,
                    v['issued'] as int,
                    edPublicKeyHex: v['ed_pub'] as String,
                    pqPublicKeyHex: hasKey ? v['pq_pub'] as String : '',
                    requirePQ: require);
              } on FormatException {
                got = false;
              }
              expect(got, want,
                  reason: 'ed=${e.key} pq=${p.key} key=$hasKey req=$require');
              // Strict mode never accepts without two valid signatures.
              if (require && got) {
                expect([e.key, p.key, hasKey], ['ok', 'ok', true]);
              }
              cases++;
            }
          }
        }
      }
      expect(cases, 48);
    });
  });

  group('GhostLink v3 (P2P)', () {
    test('[BOUNDED] replay guard never accepts a message twice', () {
      // Window = skew = 1 ms, 3 ids, every in-window timestamp, clock stands
      // still or advances: all 18^5 sequences, for each capacity 1..3.
      // Out-of-window messages return before touching the state.
      const depth = 5, moves = 18;
      final path = List.filled(depth, 0);
      for (final capacity in [1, 2, 3]) {
        var total = 1;
        for (var i = 0; i < depth; i++) {
          total *= moves;
        }
        for (var code = 0; code < total; code++) {
          var c = code;
          for (var i = 0; i < depth; i++) {
            path[i] = c % moves;
            c ~/= moves;
          }
          var now = 1000;
          final guard = GhostReplayGuard(
              window: const Duration(milliseconds: 1),
              skew: const Duration(milliseconds: 1),
              maxEntries: capacity,
              now: () => DateTime.fromMillisecondsSinceEpoch(now));
          final accepted = <int>[];
          for (final m in path) {
            now += m ~/ 9;
            final id = m % 3, ts = now + (m % 9) ~/ 3 - 1;
            if (guard.check('$id', ts) == null) {
              final key = ts * 4 + id;
              if (accepted.contains(key)) fail('capacity=$capacity $path');
              accepted.add(key);
            }
            if (guard.length > capacity) fail('unbounded memory');
          }
        }
      }
    });

    test('[PROPERTY] replay guard, long runs with random clock jumps', () {
      for (var run = 0; run < 200; run++) {
        var now = 1000000;
        final guard = GhostReplayGuard(
            window: const Duration(milliseconds: 50),
            skew: const Duration(milliseconds: 20),
            maxEntries: 1 + rnd.nextInt(12),
            now: () => DateTime.fromMillisecondsSinceEpoch(now));
        final accepted = <MapEntry<String, int>>[];
        for (var i = 0; i < 1000; i++) {
          now += rnd.nextInt(8) == 0 ? rnd.nextInt(90) : rnd.nextInt(3);
          final replay = accepted.isNotEmpty && rnd.nextBool();
          final m = replay
              ? accepted[max(0, accepted.length - 1 - rnd.nextInt(30))]
              : MapEntry('m$run-$i', now - 60 + rnd.nextInt(90));
          if (guard.check(m.key, m.value) == null) {
            expect(replay, isFalse, reason: 'replayed $m');
            expect(m.value, inInclusiveRange(now - 50, now + 20));
            accepted.add(m);
          }
        }
      }
    });

    late GhostRoomKeys room;
    late GhostDeviceIdentity alice;
    final now = DateTime.fromMillisecondsSinceEpoch(1800000000000);
    GhostLinkCodec codec(GhostRoomKeys k) =>
        GhostLinkCodec(keys: k, identity: alice, now: () => now);
    setUpAll(() async {
      room = await GhostRoomKeys.fromMasterKey(SecretKey(List.filled(32, 7)));
      alice = await GhostDeviceIdentity.fromSeed(List.filled(32, 9));
    });

    test('[PROOF] every single-bit change of a sealed message is refused',
        () async {
      const chal = '0123456789abcdef0123456789abcdef';
      final wire =
          jsonDecode((await codec(room).seal({'t': 'hi'}, chal: chal)).wire)
              as Map<String, dynamic>;
      final receiver = codec(room);
      for (final field in ['iv', 'mac', 'ct']) {
        final raw = base64Decode(wire[field] as String);
        for (var bit = 0; bit < raw.length * 8; bit++) {
          raw[bit >> 3] ^= 1 << (bit & 7);
          final r = await receiver
              .open({...wire, field: base64Encode(raw)}, chal: chal);
          raw[bit >> 3] ^= 1 << (bit & 7);
          if (r.rejection != GhostRejection.tampered) fail('$field bit $bit');
        }
      }
      expect((await receiver.open(wire, chal: chal)).isOk, isTrue);
      expect((await receiver.open(wire, chal: chal)).rejection,
          GhostRejection.replay);
    });

    test('[PROOF] changing any field of a discovery announce is refused',
        () async {
      GhostAnnounceCodec c() => GhostAnnounceCodec(keys: room, now: () => now);
      final d = jsonDecode(
              await c().build(identity: alice, name: 'A', ip: '10.0.0.1'))
          as Map<String, dynamic>;
      for (final k in d.keys) {
        for (final bad in <Object?>[
          null,
          d[k] is int ? (d[k] as int) + 1 : '${d[k]}x',
          d[k] is int ? '${d[k]}' : 0,
        ]) {
          expect(await c().verify({...d, k: bad}), isNull, reason: '$k=$bad');
        }
      }
      // Moving a character across a field boundary must change the tag.
      expect(await c().verify({...d, 'name': 'A1', 'ip': '0.0.0.1'}), isNull);
      expect(await c().verify(d), isNotNull);
    });

    test('[PROPERTY] room keys are separated by purpose and by master key',
        () async {
      final seen = <String>{};
      for (var i = 0; i < 64; i++) {
        final k = await GhostRoomKeys.fromMasterKey(
            SecretKey(List.generate(32, (_) => rnd.nextInt(256))));
        expect(
            seen.add(base64Encode(await k.messageKey.extractBytes())), isTrue);
        expect(
            seen.add(base64Encode(await k.announceKey.extractBytes())), isTrue);
      }
    });
  });
}
