// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// Vectors in test/fixtures/ml_dsa87_vectors.json were produced with Python
// cryptography 51 (OpenSSL ML-DSA-87) and hashlib (SHAKE).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/crypto/ml_dsa87.dart';

List<int> _unhex(String h) => [
      for (var i = 0; i < h.length; i += 2)
        int.parse(h.substring(i, i + 2), radix: 16)
    ];
String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final v = json.decode(
          File('test/fixtures/ml_dsa87_vectors.json').readAsStringSync())
      as Map<String, dynamic>;
  final pk = _unhex(v['pq_pub'] as String);
  final sigPq = _unhex(v['sig_pq'] as String);
  final msg = utf8.encode(
      't2c/cours/v1\n${v['sha256']}\n${utf8.encode(v['data'] as String).length}\n${v['issued']}');
  const ctx = 't2c/hybrid/ed25519+mldsa87/v1';

  test('SHAKE128 / SHAKE256 match hashlib', () {
    expect(
        _hex(debugShake(168, utf8.encode('abc'), 200)), v['shake128_abc_200']);
    final long = [for (var r = 0; r < 3; r++) ...List.generate(256, (i) => i)];
    expect(_hex(debugShake(136, long, 300)), v['shake256_long_300']);
  });

  test('valid OpenSSL signature with context verifies', () {
    expect(mlDsa87VerifyWithContext(pk, msg, sigPq, ctx), isTrue);
  });

  test('signature without context verifies only without context', () {
    final sig = _unhex(v['plain_sig_noctx'] as String);
    final m = utf8.encode(v['plain_msg'] as String);
    expect(mlDsa87Verify(pk, m, sig), isTrue);
    expect(mlDsa87VerifyWithContext(pk, m, sig, ctx), isFalse);
  });

  test('wrong context, message or key is rejected', () {
    expect(mlDsa87VerifyWithContext(pk, msg, sigPq, 'other'), isFalse);
    expect(mlDsa87VerifyWithContext(pk, [...msg, 0x20], sigPq, ctx), isFalse);
    final badPk = [...pk]..[100] ^= 1;
    expect(mlDsa87VerifyWithContext(badPk, msg, sigPq, ctx), isFalse);
  });

  test('every tampered signature region is rejected', () {
    // c~, z, hint indices, hint counters.
    for (final pos in [0, 63, 64, 2000, 4543, 4544, 4600, 4626]) {
      final bad = [...sigPq]..[pos] ^= 0x01;
      expect(mlDsa87VerifyWithContext(pk, msg, bad, ctx), isFalse,
          reason: 'byte $pos');
    }
  });

  test('malformed sizes are rejected without throwing', () {
    expect(mlDsa87Verify(pk, msg, sigPq.sublist(1)), isFalse);
    expect(mlDsa87Verify(pk.sublist(1), msg, sigPq), isFalse);
    expect(
        mlDsa87Verify(pk, msg, sigPq, context: List.filled(256, 0)), isFalse);
  });
}
