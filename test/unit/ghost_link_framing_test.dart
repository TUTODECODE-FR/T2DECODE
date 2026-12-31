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

// Same derivation as the service (protocol v3). Derived once: PBKDF2 is
// slow and every test needs the keys.
final Future<GhostRoomKeys> _keys = GhostRoomKeys.derive(_password);

// The test peer's own Ed25519 identity (its id is the key fingerprint).
final Future<GhostDeviceIdentity> _identity =
    GhostDeviceIdentity.fromSeed(List<int>.generate(32, (i) => i + 1));

final Future<GhostLinkCodec> _codec = (() async =>
    GhostLinkCodec(keys: await _keys, identity: await _identity))();

/// Channel nonce the service issued to the current test connection (v4: every
/// sealed packet is signed over it).
String? _channel;

/// Seals [inner] with an arbitrary codec (another room, another clock...),
/// for the current connection.
Future<String> _sealWith(GhostLinkCodec codec, Map<String, dynamic> inner,
        {String? channel}) async =>
    (await codec.seal(inner, channel: channel ?? _channel)).wire;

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
  final String ownNonce = ghostLinkRandomHex(16);
  final _closed = Completer<void>();

  /// Completes when the service (or the network) closes the connection.
  Future<void> get closed => _closed.future;
  late final StreamIterator<String> _lines;

  /// Connects, reads the service's challenge and answers with our own (the
  /// service seals nothing for a peer that has not sent one).
  static Future<_Client> connect() async {
    final c = _Client(await Socket.connect('127.0.0.1', 54322));
    _channel = (await c.next('challenge'))['nonce'] as String;
    c.send({'type': 'challenge', 'nonce': c.ownNonce});
    return c;
  }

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
      socket.write('${await _sealWith(await _codec, inner)}\n');

  /// Body of the next sealed packet whose inner type is [innerType] (null
  /// for a text message). Opening also checks the service's signature.
  Future<Map<String, dynamic>> nextSecure(String? innerType,
      {Duration timeout = _timeout}) async {
    final codec = await _codec;
    while (true) {
      final packet = await next('secure_msg', timeout: timeout);
      final opened =
          (await codec.open(packet, expectedChannel: ownNonce)).message;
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

/// Le port TCP est fixe : test/screenshots/ghost_link_room_test.dart, lancé en
/// parallèle par `flutter test`, peut l'occuper quelques secondes. On attend
/// qu'il se libère au lieu d'échouer (ou de parler au service de l'autre test).
Future<bool> _startWithRetry(GhostLinkService service) async {
  for (var i = 0; i < 120; i++) {
    if (await service.start(name: 'Receiver')) return true;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return false;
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
      await _startWithRetry(service),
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
    client.socket.write('${await _sealWith(codec, {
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

  test('F1: no sealed packet goes to a client that has not proved the key',
      () async {
    await expectLater(
      client.next('secure_msg', timeout: const Duration(seconds: 1)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('handshake is sealed, signed and newline-terminated', () async {
    await client.sendSecure({'type': 'handshake', 'name': 'Alice'});
    final hs = await client.nextSecure('handshake');
    expect(hs['name'], 'Receiver');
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
      final ack = await client.next('ack');
      expect(ack['id'], 'm-text-1');
    },
  );

  test('sendMessage writes a newline-terminated secure_msg', () async {
    await client.sendSecure({'type': 'handshake', 'name': 'Alice'});
    await client.nextSecure('handshake'); // the connection is active
    final ok = await service.sendMessage(
      GhostPeer(
        id: 'ghost_peer',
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
    expect((await client.next('ack'))['id'], 'm-after-clear');
    expect(
        service.getConversation(peerIp).any((m) => m.id == 'f-clear'), isFalse);
  });

  test(
    'multi-byte UTF-8 character split across TCP reads is not corrupted',
    () async {
      // Unknown fields are ignored: "pad" carries the multi-byte character.
      final packet = jsonDecode(await _sealWith(await _codec, {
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
    expect((await client.next('ack'))['id'], 'm-seq-1');
    expect((await client.next('ack'))['id'], 'm-seq-2');
    // No duplicate ACK (a packet handled twice) and nothing lost.
    await expectLater(
      client.next('ack', timeout: const Duration(seconds: 1)),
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
      expect((await client.next('ack'))['id'], id);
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
      client.socket.write('${await _sealWith(other, {
            ...fromMe,
            'id': 'm-other',
            'text': 'x'
          })}\n');
      await expectLater(
        client.next('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('a stale packet (outside the replay window) is rejected', () async {
      final old = GhostLinkCodec(
        keys: await _keys,
        identity: await _identity,
        now: () => DateTime.now().subtract(const Duration(minutes: 10)),
      );
      client.socket.write(
          '${await _sealWith(old, {...fromMe, 'id': 'm-old', 'text': 'x'})}\n');
      await expectLater(
        client.next('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('a replayed encrypted packet is rejected', () async {
      final line = await _sealWith(await _codec, {
        ...fromMe,
        'id': 'm-replay',
        'text': 'once',
      });
      client.socket.write('$line\n');
      expect((await client.next('ack'))['id'], 'm-replay');
      client.socket.write('$line\n');
      await expectLater(
        client.next('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('cleartext req_info gets no answer', () async {
      client.send({'type': 'req_info'});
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
      expect((await client.next('ack'))['id'], id);
    }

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

    test('one sender holds at most one transfer slot (F29)', () async {
      for (var i = 0; i < 6; i++) {
        await meta('f-c$i', 10);
      }
      await barrier('m-after-cap');
      expect(service.incomingTransferCount, 1);
    });
  });

  group('audit F24/F28/F32/F42/F9', () {
    test('F42: a packet made for one connection is refused on another',
        () async {
      final forOther = await _sealWith(await _codec, {
        ...fromMe,
        'id': 'm-xconn',
        'text': 'x',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      final second = await _Client.connect(); // _channel is now the second's
      second.socket.write('$forOther\n');
      await expectLater(
        second.next('ack', timeout: const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
      await second.close();
      expect(service.getConversation(peerIp).any((m) => m.id == 'm-xconn'),
          isFalse);
    });

    test('F32: names coming from the peer are cleaned and bounded', () async {
      await client.sendSecure({
        'fromName': 'x' * 5000,
        'id': 'm-longname',
        'text': 'hi',
        'fileName': 'f\u202E${'y' * 5000}',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      await _until(
        () => service.getConversation(peerIp).any((m) => m.id == 'm-longname'),
      );
      final m = service
          .getConversation(peerIp)
          .firstWhere((m) => m.id == 'm-longname');
      expect(m.fromName.length, lessThanOrEqualTo(64));
      expect(m.fileName!.length, lessThanOrEqualTo(128));
      expect(m.fileName, isNot(contains('\u202E')));
    });

    test('F28: another identity speaking from a bound address is dropped',
        () async {
      final intruder = GhostLinkCodec(
        keys: await _keys,
        identity: await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 9)),
      );
      client.socket.write('${await _sealWith(intruder, {
            'fromName': 'Professeur',
            'id': 'm-intruder',
            'text': 'x',
            'ts': DateTime.now().millisecondsSinceEpoch,
          })}\n');
      await _until(() => service.identityConflict(peerIp));
      expect(service.getConversation(peerIp).any((m) => m.id == 'm-intruder'),
          isFalse);
      // The legitimate identity is not locked out.
      await client.sendSecure({
        ...fromMe,
        'id': 'm-legit-after',
        'text': 'x',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      expect((await client.next('ack'))['id'], 'm-legit-after');
    });

    test('F24: unauthenticated connections cannot lock out a real peer',
        () async {
      final flood = <Socket>[];
      for (var i = 0; i < 40; i++) {
        flood.add(await Socket.connect('127.0.0.1', 54322));
      }
      // A member still gets in and is answered.
      final member = await _Client.connect();
      await member.sendSecure({'type': 'handshake', 'name': 'Alice'});
      await member.nextSecure('handshake');
      await member.close();
      for (final f in flood) {
        f.destroy();
      }
    });

    test('F24: a connection that never authenticates is closed', () async {
      final idle = await _Client.connect();
      await idle.closed.timeout(const Duration(seconds: 15));
    });

    test('F9/F30: the UDP budget is global, not per source address', () {
      var unknown = 0;
      while (service.udpBudgetAllows(known: false)) {
        if (++unknown > 100000) break;
      }
      expect(unknown, lessThan(1000)); // bounded...
      // ...and it does not starve the sources of known peers.
      expect(service.udpBudgetAllows(known: true), isTrue);
    });
  });

  test('sans trousseau, aucun secret n\'est écrit en clair', () async {
    // flutter_secure_storage n'existe pas dans les tests : cas « indisponible ».
    expect(service.secretsInMemoryOnly, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.contains('fallback')), isEmpty);
    final id = service.localId;
    await service.stop();
    expect(await _startWithRetry(service), isTrue,
        reason: service.lastStartError);
    expect(service.roomPassword, _password);
    expect(service.localId, id);
  });

  test('les messages reçus sont bornés par conversation', () async {
    // Dernier test : il remplit la conversation. Messages scellés d'avance.
    const n = GhostLinkService.maxConversationMessages + 20;
    final codec = await _codec;
    for (var i = 0; i < n; i++) {
      client.socket.write('${await _sealWith(codec, {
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
