import 'dart:convert';

import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_protocol.dart';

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

  group('GhostLinkCodec', () {
    test('valid message is accepted with authenticated sender', () async {
      final sender = GhostLinkCodec(keys: keys, identity: alice);
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'salut'});

      final res = await receiver.open(_decode(sealed.wire));
      expect(res.isOk, isTrue);
      expect(res.message!.body['text'], 'salut');
      expect(res.message!.messageId, sealed.messageId);
      expect(res.message!.senderId, alice.deviceId);
    });

    test('replayed message is rejected', () async {
      final sender = GhostLinkCodec(keys: keys, identity: alice);
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'une fois'});

      expect((await receiver.open(_decode(sealed.wire))).isOk, isTrue);
      final replay = await receiver.open(_decode(sealed.wire));
      expect(replay.isOk, isFalse);
      expect(replay.rejection, GhostRejection.replay);
    });

    test('old timestamp is rejected', () async {
      final past = DateTime.now().subtract(const Duration(minutes: 6));
      final sender = GhostLinkCodec(
        keys: keys,
        identity: alice,
        now: () => past,
      );
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'vieux'});

      final res = await receiver.open(_decode(sealed.wire));
      expect(res.rejection, GhostRejection.stale);
    });

    test('timestamp too far in the future is rejected', () async {
      final future = DateTime.now().add(const Duration(minutes: 10));
      final sender = GhostLinkCodec(
        keys: keys,
        identity: alice,
        now: () => future,
      );
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'futur'});

      final res = await receiver.open(_decode(sealed.wire));
      expect(res.rejection, GhostRejection.future);
    });

    test('small clock skew is tolerated', () async {
      final ahead = DateTime.now().add(const Duration(seconds: 60));
      final sender = GhostLinkCodec(
        keys: keys,
        identity: alice,
        now: () => ahead,
      );
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'ok'});

      expect((await receiver.open(_decode(sealed.wire))).isOk, isTrue);
    });

    test('tampered ciphertext / mac is rejected', () async {
      final sender = GhostLinkCodec(keys: keys, identity: alice);
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'intègre'});

      final p = _decode(sealed.wire);
      final ct = base64Decode(p['ct'] as String);
      ct[0] ^= 0x01;
      final tampered = {...p, 'ct': base64Encode(ct)};
      expect(
        (await receiver.open(tampered)).rejection,
        GhostRejection.tampered,
      );

      final mac = base64Decode(p['mac'] as String);
      mac[0] ^= 0x01;
      final badMac = {...p, 'mac': base64Encode(mac)};
      expect((await receiver.open(badMac)).rejection, GhostRejection.tampered);
    });

    test('message from another room key is rejected', () async {
      final otherKeys = await GhostRoomKeys.fromMasterKey(
        SecretKey(List<int>.generate(32, (i) => 255 - i)),
      );
      final sender = GhostLinkCodec(keys: otherKeys, identity: alice);
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final sealed = await sender.seal({'type': 'chat', 'text': 'intrus'});

      expect(
        (await receiver.open(_decode(sealed.wire))).rejection,
        GhostRejection.tampered,
      );
    });

    test('legacy (v2) envelope is rejected as legacy', () async {
      final receiver = GhostLinkCodec(keys: keys, identity: bob);
      final res = await receiver.open({
        'type': 'secure_msg',
        'data': jsonEncode({'iv': '', 'mac': '', 'ct': ''}),
      });
      expect(res.rejection, GhostRejection.legacy);
    });
  });

  group('GhostReplayGuard', () {
    test('eviction never re-opens a replay hole', () {
      final now = DateTime.now();
      final guard = GhostReplayGuard(maxEntries: 2, now: () => now);
      final t = now.millisecondsSinceEpoch;
      expect(guard.check('a', t - 3000), isNull);
      expect(guard.check('b', t - 2000), isNull);
      expect(guard.check('c', t - 1000), isNull); // evicts 'a'
      expect(guard.length, 2);
      expect(guard.check('a', t - 3000), GhostRejection.stale);
      expect(guard.check('c', t - 1000), GhostRejection.replay);
    });
  });

  group('Room id derivation', () {
    test(
      'roomHash is stable, HKDF-derived and not a raw password/key hash',
      () async {
        const password = 'salle-secrete';
        final k1 = await GhostRoomKeys.derive(password);
        final k2 = await GhostRoomKeys.derive(password);
        expect(k1.roomId, k2.roomId);
        expect(k1.roomId, matches(RegExp(r'^[0-9a-f]{8}$')));

        // Previous (weak) scheme: SHA-256 of the password, directly.
        final legacy = pkg_crypto.sha256
            .convert(utf8.encode('GHOSTLINK_ROOM:$password'))
            .toString()
            .substring(0, 8);
        final rawPwHash =
            pkg_crypto.sha256.convert(utf8.encode(password)).toString();
        final rawKeyHash = pkg_crypto.sha256
            .convert(await k1.messageKey.extractBytes())
            .toString();
        expect(k1.roomId, isNot(legacy));
        expect(k1.roomId, isNot(rawPwHash.substring(0, 8)));
        expect(k1.roomId, isNot(rawKeyHash.substring(0, 8)));

        final other = await GhostRoomKeys.derive('autre-salle');
        expect(other.roomId, isNot(k1.roomId));
      },
    );
  });

  group('Device identity', () {
    test('device id is a stable fingerprint of the public key', () async {
      final again = await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 1));
      expect(again.deviceId, alice.deviceId);
      expect(alice.deviceId, isNot(bob.deviceId));
      expect(alice.deviceId, matches(RegExp(r'^ghost_[0-9a-f]{32}$')));
      expect(GhostDeviceIdentity.newSeed(), hasLength(32));
    });
  });

  group('GhostAnnounceCodec', () {
    test(
      'valid announce accepted, replay/forgery/other room rejected',
      () async {
        final sender = GhostAnnounceCodec(keys: keys);
        final receiver = GhostAnnounceCodec(keys: keys);
        final wire = await sender.build(
          identity: alice,
          name: 'Alice',
          ip: '10.0.0.2',
        );

        final ok = await receiver.verify(_decode(wire));
        expect(ok, isNotNull);
        expect(ok!.id, alice.deviceId);
        expect(utf8.encode(wire).length, lessThanOrEqualTo(512));

        expect(await receiver.verify(_decode(wire)), isNull); // replay

        final wire2 = await sender.build(
          identity: alice,
          name: 'Alice',
          ip: '10.0.0.2',
        );
        final forged = {..._decode(wire2), 'ip': '10.0.0.66'};
        expect(await receiver.verify(forged), isNull);

        final otherKeys = await GhostRoomKeys.fromMasterKey(
          SecretKey(List<int>.generate(32, (i) => 255 - i)),
        );
        final outsider = GhostAnnounceCodec(keys: otherKeys);
        final wire3 = await outsider.build(
          identity: bob,
          name: 'Bob',
          ip: '10.0.0.3',
        );
        expect(await receiver.verify(_decode(wire3)), isNull);
      },
    );
  });
}
