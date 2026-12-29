// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Ghost Link memory accounting, name sanitising and UDP limiter (no sockets).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';

GhostMessage _msg({String text = '', String fromName = '', String? fileName}) =>
    GhostMessage(
      id: 'm',
      fromId: 'ghost_x',
      fromName: fromName,
      peerIp: '192.168.1.2',
      text: text,
      timestamp: DateTime(2026),
      isOwn: false,
      fileName: fileName,
      fileData: fileName == null ? null : Uint8List(10),
    );

void main() {
  group('heldBytes', () {
    test('counts the sender name and the file name, not only the text', () {
      expect(GhostLinkService.heldBytes([_msg(text: 'abc')]), 6);
      expect(
        GhostLinkService.heldBytes([_msg(text: 'abc', fromName: 'x' * 64)]),
        6 + 128,
      );
      expect(
        GhostLinkService.heldBytes([_msg(fileName: 'f' * 128)]),
        256 + 10,
      );
    });
  });

  group('ghostCleanName', () {
    test('truncates to the given length', () {
      expect(ghostCleanName('n' * 500, 64, '?'), hasLength(64));
      expect(ghostCleanName('f' * 500, 128, '?'), hasLength(128));
    });

    test('removes control and bidi formatting characters', () {
      // U+202E (RLO) would display "exe.txt" as "txt.exe".
      expect(ghostCleanName('photo\u202Etxt.exe', 128, '?'), 'phototxt.exe');
      expect(ghostCleanName('a\u0000b\u200Fc\u2066d\n', 64, '?'), 'abcd');
    });

    test('falls back when nothing usable is left', () {
      expect(ghostCleanName('\u202E\u0007', 64, 'Inconnu'), 'Inconnu');
      expect(ghostCleanName(42, 64, 'Inconnu'), 'Inconnu');
      expect(ghostCleanName(null, 128, 'fichier'), 'fichier');
    });
  });

  group('GhostUdpLimiter', () {
    test('only verification failures count, and only for their source', () {
      var now = DateTime(2026);
      final limiter = GhostUdpLimiter(now: () => now);
      // Valid announces are never recorded: no call to fail().
      for (var i = 0; i < 1000; i++) {
        expect(limiter.blocked('192.168.1.10'), isFalse);
      }
      for (var i = 0; i < 14; i++) {
        limiter.fail('192.168.1.66');
      }
      expect(limiter.blocked('192.168.1.66'), isFalse);
      limiter.fail('192.168.1.66');
      expect(limiter.blocked('192.168.1.66'), isTrue);
      expect(limiter.blocked('192.168.1.10'), isFalse);

      // The window slides: the source is unblocked later.
      now = now.add(const Duration(seconds: 11));
      expect(limiter.blocked('192.168.1.66'), isFalse);
    });

    test('the number of tracked sources is bounded', () {
      final now = DateTime(2026);
      final limiter = GhostUdpLimiter(now: () => now);
      for (var i = 0; i < 1024; i++) {
        limiter.fail('10.0.${i ~/ 256}.${i % 256}');
      }
      for (var i = 0; i < 20; i++) {
        limiter.fail('10.9.9.9');
      }
      // Table full of live entries: the new source is not tracked.
      expect(limiter.blocked('10.9.9.9'), isFalse);
    });
  });
}
