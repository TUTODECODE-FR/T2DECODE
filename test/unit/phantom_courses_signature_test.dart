// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/phantom_courses_service.dart';

void main() {
  antiRollbackTests();
  final v = json.decode(
          File('test/fixtures/ml_dsa87_vectors.json').readAsStringSync())
      as Map<String, dynamic>;
  final ed = v['ed_pub'] as String;
  final pq = v['pq_pub'] as String;
  final sha = v['sha256'] as String;
  final size = utf8.encode(v['data'] as String).length;
  final issued = v['issued'] as int;
  Map<String, dynamic> sig({bool withPq = true}) => {
        'sig': v['sig'],
        if (withPq) 'sig_pq': v['sig_pq'],
      };

  Future<void> check(Map<String, dynamic> s,
          {String pqKey = '', bool require = false, int? at}) =>
      PhantomCoursesService.verifySignature(s, sha, size, at ?? issued,
          edPublicKeyHex: ed, pqPublicKeyHex: pqKey, requirePQ: require);

  test('hybrid signature accepted with the PQ key', () async {
    await check(sig(), pqKey: pq, require: true);
  });

  test('stage 1: no PQ key, sig_pq ignored (even garbage)', () async {
    await check({...sig(), 'sig_pq': 'zz'});
  });

  test('PQ key set: a broken sig_pq is refused', () async {
    final s = sig();
    final h = s['sig_pq'] as String;
    s['sig_pq'] = (h.startsWith('00') ? 'ff' : '00') + h.substring(2);
    await expectLater(check(s, pqKey: pq), throwsFormatException);
    await expectLater(
        check({...sig(), 'sig_pq': 42}, pqKey: pq), throwsFormatException);
  });

  test('requirePQ refuses a stripped sig_pq', () async {
    await check(sig(withPq: false), pqKey: pq); // stage 2 tolerates
    await expectLater(check(sig(withPq: false), pqKey: pq, require: true),
        throwsFormatException);
    await expectLater(check(sig(), require: true), throwsFormatException);
  });

  test('Ed25519 still mandatory and bound to the version', () async {
    await expectLater(
        check({...sig(), 'sig': 'abcd'}, pqKey: pq), throwsFormatException);
    await expectLater(
        check(sig(), pqKey: pq, at: issued + 1), throwsFormatException);
  });

  test('production key constants are well-formed', () {
    expect(PhantomCoursesService.rootPublicKeyHex.length, 64);
    final pqRoot = PhantomCoursesService.rootPQPublicKeyHex;
    expect(pqRoot.isEmpty || pqRoot.length == 2 * 2592, isTrue);
  });
}

void antiRollbackTests() {
  test('F43 : la référence ne descend jamais sous la date embarquée', () {
    expect(PhantomCoursesService.effectiveVersion(0),
        PhantomCoursesService.minIssued);
    expect(PhantomCoursesService.effectiveVersion(1),
        PhantomCoursesService.minIssued);
    expect(
        PhantomCoursesService.effectiveVersion(
            PhantomCoursesService.minIssued + 5),
        PhantomCoursesService.minIssued + 5);
  });
}
