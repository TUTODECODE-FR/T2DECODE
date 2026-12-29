// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Ghost Link TCP: packet framing and dispatch, exercised through real loopback
// sockets against GhostLinkService (singleton, fixed TCP port 54322). Keep all
// TCP tests in this single file so `flutter test` never binds the port twice.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_protocol.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';

const _password = 'framing-test-password';
const _timeout = Duration(seconds: 10);

// Same derivation as the service (protocol v4). Derived once: PBKDF2 is
// slow and every test needs the keys.
final Future<GhostRoomKeys> _keys = GhostRoomKeys.derive(_password);

// The test peer's own Ed25519 identity (its id is the key fingerprint).
final Future<GhostDeviceIdentity> _identity =
    GhostDeviceIdentity.fromSeed(List<int>.generate(32, (i) => i + 1));

final Future<GhostLinkCodec> _codec = (() async =>
    GhostLinkCodec(keys: await _keys, identity: await _identity))();

/// A raw TCP client that reads newline-terminated JSON packets.
class _Client {
  _Client(this.socket) {
    // Consume the socket eagerly: closing with unread data would reset the
    // connection and make the service's pending writes fail with EPIPE.
    final lines = StreamController<String>();
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      lines.add,
      onDone: () {
        _closed.complete();
        lines.close();
      },
      onError: (_) {},
      cancelOnError: false,
    );
    _lines = StreamIterator(lines.stream);
  }

  final Socket socket;
  final _closed = Completer<void>();

  /// This client's hello nonce: the service signs its packets for it.
  final String nonce = ghostLinkRandomHex(16);

  /// The service's hello nonce for this connection, once read.
  late String serverNonce;

  /// Completes when the service (or the network) closes the connection.
  Future<void> get closed => _closed.future;
  late final StreamIterator<String> _lines;

  /// A raw connection: nothing is exchanged yet.
  static Future<_Client> raw() async =>
      _Client(await Socket.connect('127.0.0.1', 54322));

  /// Reads the service's hello and answers with ours (v4 step 1).
  Future<void> hello() async {
    final h = await next('hello');
    expect(h['v'], ghostLinkProtocolVersion);
    expect(ghostLinkIsNonce(h['n']), isTrue);
    serverNonce = h['n'] as String;
    send({'type': 'hello', 'v': ghostLinkProtocolVersion, 'n': nonce});
  }

  /// An authenticated connection: hellos, our handshake, then the service's.
  static Future<_Client> connect() async {
    final c = await raw();
    await c.hello();
    await c.sendSecure({'type': 'handshake', 'name': 'Peer'});
    expect((await c.nextSecure('handshake'))['name'], 'Receiver');
    return c;
  }

  /// Seals [inner] with an arbitrary codec (another room, another clock...)
  /// for this connection: the service's nonce and its device id.
  Future<String> sealWith(GhostLinkCodec codec, Map<String, dynamic> inner,
          {String? chal, String? to}) async =>
      (await codec.seal(inner,
              chal: chal ?? serverNonce, to: to ?? GhostLinkService().localId))
          .wire;

  /// Next packet of [type]; throws TimeoutException if none arrives, which is
  /// what happens when the peer never sends a real newline.
  Future<Map<String, dynamic>> next(String type,
      {Duration timeout = _timeout}) async {
    while (await _lines.moveNext().timeout(timeout)) {
      final p = jsonDecode(_lines.current) as Map<String, dynamic>;
      if (p['type'] == type) return p;
    }
    throw StateError('connection closed before a "$type" packet');
  }

  void send(Map<String, dynamic> packet) =>
      socket.write('${jsonEncode(packet)}\n');

  Future<void> sendSecure(Map<String, dynamic> inner) async =>
      socket.write('${await sealWith(await _codec, inner)}\n');

  /// Body of the next sealed packet whose inner type is [innerType] (null
  /// for a text message). Opening also checks the service's signature.
  Future<Map<String, dynamic>> nextSecure(String? innerType,
      {Duration timeout = _timeout}) async {
    final codec = await _codec;
    while (true) {
      final packet = await next('secure_msg', timeout: timeout);
      final opened = (await codec.open(packet, chal: nonce)).message;
      expect(opened, isNotNull, reason: 'service packet must open');
      if (opened!.body['type'] == innerType) return opened.body;
    }
  }

  Future<void> close() async {
    await socket.close();
    socket.destroy();
  }
}

Future<void> _until(bool Function() cond, {Duration? timeout}) async {
  final end = DateTime.now().add(timeout ?? _timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('condition not met in time');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  // The service binds 0.0.0.0:54322 (and UDP 54321); neither is configurable.
  // Discovery announces stay off (stealth mode is the default), so nothing is
  // broadcast, but the tests fail if the app itself is running on this host.
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = GhostLinkService();
  late _Client client;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    expect(
      await service.start(name: 'Receiver'),
      isTrue,
      reason: service.lastStartError,
    );
    await service.setRoomPassword(_password);
  });

  tearDownAll(() async => service.stop());

  setUp(() async => client = await _Client.connect());
  tearDown(() async {
    // Let the service finish writing before the peer disappears, otherwise a
    // late write fails with EPIPE inside the service and leaks into the next test.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await client.close();
  });

  const peerIp = '127.0.0.1';
  final fromMe = {'fromId': 'ghost_peer', 'fromName': 'Peer'};

  test('une conversation dont les messages ont expiré rend sa place', () async {
    // Premier test : aucune conversation n'existe encore.
    expect(service.conversationCount, 0);
    final codec = await _codec;
    client.socket.write('${await client.sealWith(codec, {
          ...fromMe,
          'id': 'bref',
          'text': 'x',
          'expiry': DateTime.now()
              .add(const Duration(seconds: 1))
              .millisecondsSinceEpoch,
        })}\n');
    await _until(() => service.conversationCount == 1);
    await _until(() => service.conversationCount == 0,
        timeout: const Duration(seconds: 12));
  });

  test('v4: the service answers only a valid client handshake', () async {
    await client.close();
    client = await _Client.raw();
    await client.hello();
    await Future<void>.delayed(const Duration(seconds: 1));
    final sentAt = DateTime.now().millisecondsSinceEpoch;
    await client.sendSecure({'type': 'handshake', 'name': 'Peer'});
    // The first sealed packet of the service answers our handshake: nothing
    // sealed was sent before it.
    final first = await client.next('secure_msg');
    final opened =
        (await (await _codec).open(first, chal: client.nonce)).message!;
    expect(opened.body['type'], 'handshake');
    expect(opened.timestampMs, greaterThanOrEqualTo(sentAt));
    final hs = opened.body;
    expect(hs['name'], 'Receiver');
  });

  test('v4: an unauthenticated connection is closed within 5 s', () async {
    await client.close();
    client = await _Client.raw();
    await client.hello();
    await client.closed.timeout(const Duration(seconds: 7));
  });

  test('v4: nothing but the handshake is accepted before it', () async {
    await client.close();
    client = await _Client.raw();
    await client.hello();
    await client.sendSecure({...fromMe, 'id': 'm-early', 'text': 'x'});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
        service.getConversation(peerIp).any((m) => m.id == 'm-early'), isFalse);
  });

  test('v4: a packet signed for another connection is rejected', () async {
    final oldNonce = client.serverNonce;
    await client.close();
    client = await _Client.connect();
    client.socket.write('${await client.sealWith(await _codec, {
          ...fromMe,
          'id': 'm-other-socket',
          'text': 'x',
        }, chal: oldNonce)}\n');
    await expectLater(
      client.nextSecure('ack', timeout: const Duration(seconds: 1)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('v4: a packet signed for another device is rejected', () async {
    final carol = await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 9));
    client.socket.write('${await client.sealWith(await _codec, {
          ...fromMe,
          'id': 'm-other-device',
          'text': 'x',
        }, to: carol.deviceId)}\n');
    await expectLater(
      client.nextSecure('ack', timeout: const Duration(seconds: 1)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('v3 peers are refused and reported', () async {
    client.send({'type': 'secure_msg', 'v': 3, 'iv': '', 'ct': '', 'mac': ''});
    await _until(() => service.legacyPeerIp == peerIp);
  });

  test('receiver registers a peer from a sealed handshake', () async {
    final id = (await _identity).deviceId;
    await client.sendSecure({'type': 'handshake', 'name': 'Alice'});
    await _until(() => service.peers.any((p) => p.id == id));
    expect(service.peers.firstWhere((p) => p.id == id).protocolVersion,
        ghostLinkProtocolVersion);
  });

  test('the sender id comes from the key, not from the body', () async {
    await client.sendSecure({
      'fromId': 'ghost_spoofed',
      'fromName': 'Peer',
      'id': 'm-spoof',
      'text': 'hi',
    });
    await _until(
      () => service.getConversation(peerIp).any((m) => m.id == 'm-spoof'),
    );
    final m =
        service.getConversation(peerIp).firstWhere((m) => m.id == 'm-spoof');
    expect(m.fromId, (await _identity).deviceId);
  });

  test(
    'encrypted text message is stored and ACKed with a real newline',
    () async {
      await client.sendSecure({
        ...fromMe,
        'id': 'm-text-1',
        'text': 'hello',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      await _until(
        () => service.getConversation(peerIp).any((m) => m.id == 'm-text-1'),
      );
      final ack = await client.nextSecure('ack');
      expect(ack['id'], 'm-text-1');
    },
  );

  test('sendMessage writes a newline-terminated secure_msg', () async {
    // The connection is authenticated: the peer is the test identity.
    final ok = await service.sendMessage(
      GhostPeer(
        id: (await _identity).deviceId,
        name: 'Peer',
        ip: peerIp,
        lastSeen: DateTime.now(),
      ),
      'from the service',
    );
    expect(ok, isTrue);
    final inner = await client.nextSecure(null);
    expect(inner['text'], 'from the service');
  });

  test('encrypted file_meta + file_chunk reach the file handlers', () async {
    const id = 'f-1';
    final bytes = utf8.encode('0123456789abcdef!');
    await client.sendSecure({
      ...fromMe,
      'type': 'file_meta',
      'id': id,
      'name': 'a.txt',
      'size': 17,
    });
    await _until(() => service.getConversation(peerIp).any((m) => m.id == id));
    await client.sendSecure({
      'type': 'file_chunk',
      'id': id,
      'data': base64Encode(bytes),
      'done': true,
    });
    await _until(
      () => service
          .getConversation(peerIp)
          .any((m) => m.id == id && m.fileData != null),
    );
    final msg = service.getConversation(peerIp).firstWhere((m) => m.id == id);
    expect(msg.fileName, 'a.txt');
    expect(msg.fileData, bytes);
  });

  test('file packets outside secure_msg are ignored', () async {
    client.send({
      ...fromMe,
      'type': 'file_meta',
      'id': 'f-clear',
      'name': 'clear.txt',
      'size': 4,
    });
    client.send({
      'type': 'file_chunk',
      'id': 'f-clear',
      'data': base64Encode([1, 2, 3, 4]),
      'done': true,
    });
    // An ACK for a later packet proves the earlier ones were processed.
    await client.sendSecure({
      ...fromMe,
      'id': 'm-after-clear',
      'text': 'after',
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
    expect((await client.nextSecure('ack'))['id'], 'm-after-clear');
    expect(
        service.getConversation(peerIp).any((m) => m.id == 'f-clear'), isFalse);
  });

  test(
    'multi-byte UTF-8 character split across TCP reads is not corrupted',
    () async {
      // Unknown fields are ignored: "pad" carries the multi-byte character.
      final packet = jsonDecode(await client.sealWith(await _codec, {
        ...fromMe,
        'id': 'm-utf8',
        'text': 'Jérôme',
      })) as Map<String, dynamic>;
      final line = utf8.encode('${jsonEncode({...packet, 'pad': 'é'})}\n');
      final cut = line.indexOf(0xC3) + 1; // between the two bytes of "é"
      client.socket.add(line.sublist(0, cut));
      await client.socket.flush();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      client.socket.add(line.sublist(cut));
      await client.socket.flush();
      await _until(
        () => service
            .getConversation(peerIp)
            .any((m) => m.id == 'm-utf8' && m.text == 'Jérôme'),
      );
    },
  );

  test('back-to-back packets are handled once, in order', () async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    await client
        .sendSecure({...fromMe, 'id': 'm-seq-1', 'text': 'one', 'ts': ts});
    await client
        .sendSecure({...fromMe, 'id': 'm-seq-2', 'text': 'two', 'ts': ts});
    expect((await client.nextSecure('ack'))['id'], 'm-seq-1');
    expect((await client.nextSecure('ack'))['id'], 'm-seq-2');
    // No duplicate ACK (a packet handled twice) and nothing lost.
    await expectLater(
      client.nextSecure('ack', timeout: const Duration(seconds: 1)),
      throwsA(isA<TimeoutException>()),
    );
    final ids = service.getConversation(peerIp).map((m) => m.id);
    expect(ids.where((i) => i == 'm-seq-1'), hasLength(1));
    expect(ids.where((i) => i == 'm-seq-2'), hasLength(1));
  });

  test('connection is closed when a line exceeds the length cap', () async {
    final chunk = List<int>.filled(64 * 1024, 0x61);
    try {
      for (var i = 0; i < 20; i++) {
        // 20 x 64 KiB = 1.25 MiB without a newline.
        client.socket.add(chunk);
        await client.socket.flush();
      }
    } on SocketException {
      // The service already dropped us: expected.
    }
    await client.closed.timeout(_timeout);
  });

  test('invalid UTF-8 closes the connection', () async {
    client.socket.add([0xFF, 0xFE, 0x0A]);
    await client.socket.flush();
    await client.closed.timeout(_timeout);
  });

  // ── GHSA-gr75-ggjr-v7rj ────────────────────────────────────────────────
  group('GHSA-gr75: unauthenticated input', () {
    Future<void> barrierAck(String id) async {
      await client.sendSecure({...fromMe, 'id': id, 'text': 'x'});
      expect((await client.nextSecure('ack'))['id'], id);
    }

    test('cleartext handshakes are ignored', () async {
      client.send({'type': 'handshake', 'id': 'ghost_clear', 'name': 'Evil'});
      await barrierAck('m-after-clear-hs');
      expect(service.peers.any((p) => p.id == 'ghost_clear'), isFalse);
    });

    test('a known peer is never renamed by a later handshake', () async {
      final id = (await _identity).deviceId;
      await client.sendSecure({'type': 'handshake', 'name': 'First'});
      await _until(() => service.peers.any((p) => p.id == id));
      final before = service.peers.firstWhere((p) => p.id == id).name;
      await client.sendSecure({'type': 'handshake', 'name': 'Evil'});
      await barrierAck('m-after-rename');
      expect(service.peers.firstWhere((p) => p.id == id).name, before);
    });

    test('a packet sealed for another room is rejected', () async {
      final other = GhostLinkCodec(
        keys: await GhostRoomKeys.derive('another-room', iterations: 1000),
        identity: await _identity,
      );
      client.socket.write('${await client.sealWith(other, {
            ...fromMe,
            'id': 'm-other',
            'text': 'x'
          })}\n');
      await expectLater(
        client.nextSecure('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('a stale packet (outside the replay window) is rejected', () async {
      final old = GhostLinkCodec(
        keys: await _keys,
        identity: await _identity,
        now: () => DateTime.now().subtract(const Duration(minutes: 10)),
      );
      client.socket.write('${await client.sealWith(old, {
            ...fromMe,
            'id': 'm-old',
            'text': 'x'
          })}\n');
      await expectLater(
        client.nextSecure('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('a replayed encrypted packet is rejected', () async {
      final line = await client.sealWith(await _codec, {
        ...fromMe,
        'id': 'm-replay',
        'text': 'once',
      });
      client.socket.write('$line\n');
      expect((await client.nextSecure('ack'))['id'], 'm-replay');
      client.socket.write('$line\n');
      await expectLater(
        client.nextSecure('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('remote diagnostics are gone, even sealed', () async {
      await client.sendSecure({'type': 'req_info'});
      await expectLater(
        client.nextSecure('info_res', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('GHSA-gr75: file limits', () {
    Future<void> meta(String id, int size) => client.sendSecure({
          ...fromMe,
          'type': 'file_meta',
          'id': id,
          'name': '$id.bin',
          'size': size,
        });

    Future<void> barrier(String id) async {
      await client.sendSecure({
        ...fromMe,
        'id': id,
        'text': 'x',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      expect((await client.nextSecure('ack'))['id'], id);
    }

    test('names are cleaned and truncated before being stored', () async {
      await client.sendSecure({
        'fromId': 'ghost_peer',
        'fromName': 'N\u202E${'n' * 300}',
        'type': 'file_meta',
        'id': 'f-name',
        'name': 'photo\u202E${'f' * 300}',
        'size': 4,
      });
      await _until(
          () => service.getConversation(peerIp).any((m) => m.id == 'f-name'));
      final m =
          service.getConversation(peerIp).firstWhere((m) => m.id == 'f-name');
      expect(m.fileName, hasLength(128));
      expect(m.fileName, isNot(contains('\u202E')));
      expect(m.fromName, hasLength(64));
      await client.sendSecure({
        'type': 'file_chunk',
        'id': 'f-name',
        'data': base64Encode([1, 2, 3, 4]),
        'done': true,
      });
      await _until(() => service.incomingTransferCount == 0);
    });

    test('a file larger than the cap is refused', () async {
      await meta('f-huge', maxGhostFileBytes + 1);
      await barrier('m-after-huge');
      expect(service.getConversation(peerIp).any((m) => m.id == 'f-huge'),
          isFalse);
      expect(service.incomingTransferCount, 0);
    });

    test('more data than announced drops the transfer', () async {
      await meta('f-over', 4);
      await _until(() => service.incomingTransferCount == 1);
      await client.sendSecure({
        'type': 'file_chunk',
        'id': 'f-over',
        'data': base64Encode(List<int>.filled(16, 1)),
        'done': false,
      });
      await barrier('m-after-over');
      expect(service.incomingTransferCount, 0);
      expect(service.getConversation(peerIp).any((m) => m.id == 'f-over'),
          isFalse);
    });

    test('a replayed or duplicate file_meta does not reset a transfer',
        () async {
      await meta('f-dup', 8);
      await client.sendSecure({
        'type': 'file_chunk',
        'id': 'f-dup',
        'data': base64Encode([1, 2, 3, 4]),
        'done': false,
      });
      await meta('f-dup', 8); // same id, new message id
      await client.sendSecure({
        'type': 'file_chunk',
        'id': 'f-dup',
        'data': base64Encode([5, 6, 7, 8]),
        'done': true,
      });
      await _until(() => service
          .getConversation(peerIp)
          .any((m) => m.id == 'f-dup' && m.fileData != null));
      final msg =
          service.getConversation(peerIp).firstWhere((m) => m.id == 'f-dup');
      expect(msg.fileData, [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(service.getConversation(peerIp).where((m) => m.id == 'f-dup'),
          hasLength(1));
    });

    test('concurrent transfers are capped', () async {
      for (var i = 0; i < 6; i++) {
        await meta('f-c$i', 10);
      }
      await barrier('m-after-cap');
      // At most 2 transfers per sender (the global cap is 4).
      expect(service.incomingTransferCount, 2);
    });
  });

  test('sans trousseau, aucun secret n\'est écrit en clair', () async {
    // flutter_secure_storage n'existe pas dans les tests : cas « indisponible ».
    expect(service.secretsInMemoryOnly, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.contains('fallback')), isEmpty);
    final id = service.localId;
    await service.stop();
    // The TCP port is fixed: the screenshot test, run in parallel, may hold
    // it for a few seconds once released. Retry as that test does.
    var started = false;
    for (var i = 0; i < 40 && !started; i++) {
      started = await service.start(name: 'Receiver');
      if (!started) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    expect(started, isTrue, reason: service.lastStartError);
    expect(service.roomPassword, _password);
    expect(service.localId, id);
  });

  test('les messages reçus sont bornés par conversation', () async {
    // Dernier test : il remplit la conversation. Messages scellés d'avance.
    const n = GhostLinkService.maxConversationMessages + 20;
    final codec = await _codec;
    for (var i = 0; i < n; i++) {
      client.socket.write('${await client.sealWith(codec, {
            ...fromMe,
            'id': 'flood-$i',
            'text': 'x',
          })}\n');
    }
    await _until(() =>
        service.getConversation(peerIp).any((m) => m.id == 'flood-${n - 1}'));
    expect(service.getConversation(peerIp).length,
        GhostLinkService.maxConversationMessages);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
