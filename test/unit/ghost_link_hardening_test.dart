// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Ghost Link : durcissement du protocole v4 (audit F1, F5, F10, F31, F33,
// F40, F41, F42) et du texte affiché (F8, F32). Couche pure, sans socket.
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_protocol.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';

Map<String, dynamic> _decode(String wire) =>
    jsonDecode(wire) as Map<String, dynamic>;

void main() {
  late GhostRoomKeys keys;
  late GhostDeviceIdentity alice;
  late GhostDeviceIdentity bob;

  setUpAll(() async {
    keys = await GhostRoomKeys.fromMasterKey(
      SecretKey(List<int>.generate(32, (i) => i)),
    );
    alice = await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 1));
    bob = await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 2));
  });

  /// Seals a signed payload with an arbitrary `mid`, like a hostile member.
  Future<Map<String, dynamic>> sealRaw(
    GhostDeviceIdentity who,
    String mid,
  ) async {
    final signed = jsonEncode({
      'mid': mid,
      'ts': DateTime.now().millisecondsSinceEpoch,
      'room': keys.roomId,
      'from': who.deviceId,
      'body': {'type': 'x'},
    });
    final sig = await Ed25519().sign(utf8.encode(signed), keyPair: who.keyPair);
    final plain = jsonEncode({
      's': signed,
      'pk': who.publicKeyB64,
      'sig': base64Encode(sig.bytes),
    });
    final cipher = AesGcm.with256bits();
    final box = await cipher.encrypt(
      utf8.encode(plain),
      secretKey: keys.messageKey,
      nonce: cipher.newNonce(),
      aad: utf8.encode('T2DECODE/GhostLink/v4|msg|${keys.roomId}'),
    );
    return {
      'type': 'secure_msg',
      'v': ghostLinkProtocolVersion,
      'iv': base64Encode(box.nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  group('F5/F31 : identifiant de message à format fixe', () {
    test('un mid trop long ou mal formé est refusé avant la garde', () async {
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      for (final mid in [
        'a' * 17,
        'a' * 33,
        'A' * 32,
        'z' * 32,
        'a' * 100000,
      ]) {
        final res = await receiver.open(await sealRaw(alice, mid));
        expect(res.rejection, GhostRejection.malformed,
            reason: mid.substring(0, 8));
      }
      final ok = await receiver.open(await sealRaw(alice, 'ab' * 16));
      expect(ok.isOk, isTrue);
    });
  });

  group('F1/F42 : paquet lié à sa connexion', () {
    test('un paquet ne s\'ouvre que sur le canal pour lequel il est fait',
        () async {
      final sender = GhostLinkCodec(keys: keys, identity: alice);
      final nonceB = ghostLinkRandomHex(16);
      final nonceC = ghostLinkRandomHex(16);
      final sealed = await sender.seal({'type': 'x'}, channel: nonceB);

      // Un autre destinataire (autre canal) ne l'accepte pas.
      final other = GhostLinkCodec(keys: keys, identity: bob);
      expect(
          (await other.open(_decode(sealed.wire), expectedChannel: nonceC))
              .rejection,
          GhostRejection.badChannel);
      // Renvoyé à l'expéditeur lui-même sur sa propre connexion : refusé.
      expect(
          (await sender.open(_decode(sealed.wire),
                  expectedChannel: ghostLinkRandomHex(16)))
              .rejection,
          GhostRejection.badChannel);
      // Un paquet sans canal n'est pas valable là où un canal est exigé.
      final bare = await sender.seal({'type': 'x'});
      expect(
          (await other.open(_decode(bare.wire), expectedChannel: nonceB))
              .rejection,
          GhostRejection.badChannel);
      // Sur le bon canal : accepté.
      final target = GhostLinkCodec(keys: keys, identity: bob);
      expect(
          (await target.open(_decode(sealed.wire), expectedChannel: nonceB))
              .isOk,
          isTrue);
    });
  });

  group('F10 : un membre ne peut pas empoisonner la garde des autres', () {
    test('des messages datés du futur ne font pas refuser les autres pairs',
        () async {
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final future = GhostLinkCodec(
        keys: keys,
        identity: alice,
        now: () => DateTime.now().add(const Duration(seconds: 100)),
      );
      // Plus que la capacité d'une garde (512) : l'éviction a lieu.
      for (var i = 0; i < 600; i++) {
        final s = await future.seal({'type': 'x'});
        expect((await receiver.open(_decode(s.wire))).message?.senderId,
            isNot(bob.deviceId));
      }
      final carol = await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 3));
      final honest =
          await GhostLinkCodec(keys: keys, identity: carol).seal({'type': 'x'});
      expect((await receiver.open(_decode(honest.wire))).isOk, isTrue);
    });
  });

  group('F40/F41 : annonces UDP', () {
    test('une annonce rejouée depuis une autre adresse est refusée', () async {
      final sender = GhostAnnounceCodec(keys: keys);
      final wire =
          await sender.build(identity: alice, name: 'Alice', ip: '10.0.0.2');
      final receiver = GhostAnnounceCodec(keys: keys);
      expect(
          await receiver.verify(_decode(wire), sourceIp: '10.0.0.66'), isNull);
      expect(await receiver.verify(_decode(wire), sourceIp: '10.0.0.2'),
          isNotNull);
    });

    test('une annonce de plus d\'une minute est périmée', () async {
      final sender = GhostAnnounceCodec(
        keys: keys,
        now: () => DateTime.now().subtract(const Duration(minutes: 2)),
      );
      final wire =
          await sender.build(identity: alice, name: 'Alice', ip: '10.0.0.2');
      expect(
          await GhostAnnounceCodec(keys: keys).verify(_decode(wire)), isNull);
    });

    test('la garde partagée survit au remplacement du codec', () async {
      final guard = GhostReplayGuard(
        window: ghostLinkAnnounceWindow,
        skew: ghostLinkAnnounceSkew,
      );
      final wire = await GhostAnnounceCodec(keys: keys)
          .build(identity: alice, name: 'Alice', ip: '10.0.0.2');
      expect(
          await GhostAnnounceCodec(keys: keys, replayGuard: guard)
              .verify(_decode(wire)),
          isNotNull);
      // Nouveau codec (redémarrage, changement de mot de passe) : même garde.
      expect(
          await GhostAnnounceCodec(keys: keys, replayGuard: guard)
              .verify(_decode(wire)),
          isNull);
    });

    test('un nonce mal formé est refusé', () async {
      final sender = GhostAnnounceCodec(keys: keys);
      final d = _decode(
          await sender.build(identity: alice, name: 'Alice', ip: '10.0.0.2'));
      // Le HMAC couvre n : on ne peut pas le changer sans casser le tag.
      expect(
          await GhostAnnounceCodec(keys: keys).verify({...d, 'n': 'x' * 5000}),
          isNull);
    });
  });

  group('F33 : dérivation de la clé de salon', () {
    test('coût PBKDF2 d\'au moins 600 000 itérations, sel v4', () async {
      expect(ghostLinkPbkdf2Iterations, greaterThanOrEqualTo(600000));
      expect(ghostLinkProtocolVersion, 4);
      // Même mot de passe, coût différent : autre clé (pas de raccourci).
      final a = await GhostRoomKeys.derive('pw', iterations: 1000);
      final b = await GhostRoomKeys.derive('pw', iterations: 1001);
      expect(a.roomId, isNot(b.roomId));
    });
  });

  group('F8/F32 : texte venant du pair', () {
    test('contrôles et marques bidi retirés, longueur bornée', () {
      expect(ghostLinkCleanText('Prof\u202Eesseur\u200B\n', 64), 'Professeur');
      expect(ghostLinkCleanText('a' * 5000, 64), hasLength(64));
      expect(ghostLinkCleanText('\u0000\u0007 ', 64), '');
      expect(ghostLinkCleanText('Élève 🙂', 64), 'Élève 🙂');
    });

    test('empreinte formatée en groupes de 4', () {
      expect(ghostLinkFormatFingerprint('ghost_0123456789abcdef'),
          '0123 4567 89ab cdef');
    });
  });
}
