// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// GHSA-6pmq-c995-qp68: the T2C-Phantom cache fails closed.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/security/phantom_trust_validator.dart';
import 'package:tutodecode/core/services/phantom_cache_service.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';

Future<List<int>> _seal(String password, List<int> clear) async {
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 100000,
    bits: 256,
  ).deriveKeyFromPassword(
    password: password,
    nonce: utf8.encode('t2c-phantom-salt'),
  );
  final box = await AesGcm.with256bits().encrypt(clear, secretKey: key);
  return [...box.nonce, ...box.cipherText, ...box.mac.bytes];
}

void main() {
  late Directory dir;
  late PhantomCacheService cache;
  final index = utf8.encode(jsonEncode([
    {'id': 'forged', 'title': 'Forged', 'category': 'x', 'content': 'c'},
  ]));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phantom_cache_test');
    cache = PhantomCacheService(PhantomTrustValidator())
      ..customCachePath = dir.path;
  });

  tearDown(() => dir.delete(recursive: true));

  test('integrity check fails closed without a verified manifest', () async {
    final v = PhantomTrustValidator();
    expect(v.hasValidManifest, isFalse);
    expect(await v.verifyIntegrity('courses_index.json', [1, 2, 3]), isFalse);
  });

  test('a manifest with a forged signature is refused', () async {
    final v = PhantomTrustValidator();
    final ok = await v.loadAndValidateManifest(
      jsonEncode({'merkle_tree': <String, String>{}}),
      '00' * 64,
    );
    expect(ok, isFalse);
    expect(v.hasValidManifest, isFalse);
  });

  test('no passphrase and no machine.key: refused, no constant key', () async {
    await File('${dir.path}/courses_index.json').writeAsBytes(
        await _seal('fallback-hardcoded-salt-t2c-phantom', index));
    expect(
      () => cache.readDecryptedFile('courses_index.json', ''),
      throwsA(isA<PhantomCacheException>()),
    );
  });

  test('a decryptable file without a manifest is reported as unverified',
      () async {
    await File('${dir.path}/courses_index.json')
        .writeAsBytes(await _seal('pw', index));
    await expectLater(
      cache.readDecryptedFile('courses_index.json', 'pw'),
      throwsA(isA<PhantomCacheException>()
          .having((e) => e.message, 'message', contains('non vérifié'))),
    );
  });

  test('a wrong passphrase returns null (not an integrity error)', () async {
    await File('${dir.path}/courses_index.json')
        .writeAsBytes(await _seal('pw', index));
    expect(
        await cache.readDecryptedFile('courses_index.json', 'other'), isNull);
  });

  test('cache courses never carry the association as author or signer', () {
    final c = Course.fromMap(phantomCourseMap({
      'id': 'x',
      'title': 'X',
      'author': 'Association TUTODECODE',
      'signedBy': 'Association TUTODECODE (RNA W134011896)',
    }));
    expect(c.author, 'Auteur tiers');
    expect(c.signedBy, isNull);
    expect(c.keywords, contains('EXTERNAL'));

    final d = Course.fromMap(phantomCourseMap({'id': 'y', 'title': 'Y'}));
    expect(d.author, 'Auteur tiers');
    expect(d.signedBy, isNull);
  });
}
