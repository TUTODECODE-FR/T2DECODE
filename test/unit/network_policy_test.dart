// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/security/enrollment_service.dart';
import 'package:tutodecode/core/security/network_policy.dart';
import 'package:tutodecode/core/services/backup_service.dart';
import 'package:tutodecode/core/services/github_service.dart';
import 'package:tutodecode/core/services/phantom_courses_service.dart';
import 'package:tutodecode/features/courses/data/course_lab.dart';
import 'package:tutodecode/features/courses/screens/course_lab_screen.dart';
import 'package:tutodecode/features/education/classroom/classroom_client.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/classroom/classroom_server.dart';
import 'package:tutodecode/features/education/classroom/classroom_store.dart';
import 'package:tutodecode/features/ghost_ai/service/ollama_service.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_protocol.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';
import 'package:tutodecode/features/netkit/screens/netkit_screen.dart';

const _zeroKey = 'zero_network_mode';
const _offlineKey = 'offline_mode';
const _zeroText = 'Réseau désactivé (mode zéro réseau)';
const _offlineText = 'Mode hors-ligne activé';

/// A public address (TEST-NET-3) and a LAN address.
final _public = InternetAddress('203.0.113.7');
final _lan = InternetAddress('192.168.1.20');

late _Net _net;

bool _isLoopback(Object? host) {
  if (host is InternetAddress) return host.isLoopback;
  final h = '$host';
  return h == 'localhost' || (InternetAddress.tryParse(h)?.isLoopback ?? false);
}

/// Records the connections and servers the app opens. Loopback connections
/// go through (the tests' own listeners); any other connection fails here,
/// so no test reaches another machine. A server bound to a non-loopback address gets a
/// fake listening socket, so a test can hand it a client from any address.
class _Net extends IOOverrides {
  final connects = <String>[];
  final servers = <_FakeServerSocket>[];

  /// Addresses that never answer: a connection to one waits for its timeout,
  /// like a host that drops packets.
  final silent = <String>{};

  Future<T> _refuse<T>(Object host, int port) =>
      Future<T>.error(const SocketException('no network in tests'));

  static String _host(Object host) =>
      host is InternetAddress ? host.address : '$host';

  bool _record(Object host, int port) {
    connects.add('${_host(host)}:$port');
    return _isLoopback(host);
  }

  @override
  Future<Socket> socketConnect(
    host,
    int port, {
    sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    if (silent.contains(_host(host))) {
      connects.add('${_host(host)}:$port');
      final never = Completer<Socket>().future;
      return timeout == null
          ? never
          : never.timeout(timeout,
              onTimeout: () =>
                  throw const SocketException('Connection timed out'));
    }
    return _record(host, port)
        ? super.socketConnect(host, port, timeout: timeout)
        : _refuse(host, port);
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    host,
    int port, {
    sourceAddress,
    int sourcePort = 0,
  }) =>
      _record(host, port)
          ? super.socketStartConnect(host, port)
          : _refuse(host, port);

  @override
  Future<ServerSocket> serverSocketBind(
    address,
    int port, {
    int backlog = 0,
    bool v6Only = false,
    bool shared = false,
  }) async {
    if (_isLoopback(address)) return super.serverSocketBind(address, port);
    final server = _FakeServerSocket(port);
    servers.add(server);
    return server;
  }
}

/// Routes every HttpClient connection (http and https) through [_Net].
class _Http extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (uri, proxyHost, proxyPort) {
          final host = proxyHost ?? uri.host;
          final port = proxyPort ?? uri.port;
          // Loopback goes on to Socket.startConnect, recorded there.
          if (_isLoopback(host)) return Socket.startConnect(host, port);
          _net._record(host, port);
          return _net._refuse(host, port);
        };
}

class _FakeServerSocket extends Stream<Socket> implements ServerSocket {
  _FakeServerSocket(this.port);

  final _clients = StreamController<Socket>();
  bool closed = false;

  @override
  final int port;

  @override
  InternetAddress get address => InternetAddress.anyIPv4;

  /// Hands the server a client connection.
  void accept(Socket client) => _clients.add(client);

  @override
  StreamSubscription<Socket> listen(
    void Function(Socket event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _clients.stream.listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  Future<ServerSocket> close() async {
    closed = true;
    unawaited(_clients.close());
    return this;
  }
}

/// A client connection from [remoteAddress] that sends [input] and records
/// what the app writes back.
class _FakeSocket extends Stream<Uint8List> implements Socket {
  _FakeSocket(this.remoteAddress, [String input = '']) {
    if (input.isNotEmpty) _input.add(Uint8List.fromList(utf8.encode(input)));
  }

  final _input = StreamController<Uint8List>();

  /// Lines sent by the peer after the connection was accepted.
  void feed(String line) =>
      _input.add(Uint8List.fromList(utf8.encode('$line\n')));
  final _out = BytesBuilder();
  final _done = Completer<void>();
  bool destroyed = false;

  /// Closed or destroyed by the app.
  bool get finished => _done.isCompleted;

  String get written => utf8.decode(_out.toBytes(), allowMalformed: true);

  @override
  final InternetAddress remoteAddress;
  @override
  int get remotePort => 40000;
  @override
  int get port => 8080;
  @override
  InternetAddress get address => InternetAddress.anyIPv4;
  @override
  Encoding encoding = utf8;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _input.stream.listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  void add(List<int> data) => _out.add(data);
  @override
  void write(Object? object) => add(utf8.encode('$object'));
  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.forEach(add);
  @override
  Future<void> flush() async {}
  // Like a real socket, close() ends the output only; destroy() ends both.
  @override
  Future<void> close() async {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void destroy() {
    destroyed = true;
    if (!_done.isCompleted) _done.complete();
    if (!_input.isClosed) unawaited(_input.close());
  }

  @override
  Future<void> get done => _done.future;
  @override
  bool setOption(SocketOption option, bool enabled) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Sends one GET request from [from] to a fake-bound HTTP server and returns
/// the raw response.
Future<String> _httpGet(
  _FakeServerSocket server,
  InternetAddress from,
  String path,
) async {
  final client = _FakeSocket(
    from,
    'GET $path HTTP/1.1\r\nHost: t\r\nConnection: close\r\n\r\n',
  );
  server.accept(client);
  await client.done.timeout(const Duration(seconds: 5));
  return client.written;
}

/// Loopback HTTP server that counts the requests it receives.
class _Listener {
  _Listener(this.server, this.handler) {
    server.listen((req) async {
      hits++;
      handler(req);
    });
  }
  final HttpServer server;
  final void Function(HttpRequest) handler;
  int hits = 0;
  String get base => 'http://127.0.0.1:${server.port}';

  static Future<_Listener> start(void Function(HttpRequest) handler) async =>
      _Listener(await HttpServer.bind('127.0.0.1', 0), handler);

  Future<void> close() => server.close(force: true);
}

/// Loopback TCP listener that counts incoming connections.
class _TcpCounter {
  _TcpCounter(this.server) {
    server.listen((socket) {
      hits++;
      socket.destroy();
    });
  }
  final ServerSocket server;
  int hits = 0;

  static Future<_TcpCounter> start() async =>
      _TcpCounter(await ServerSocket.bind('127.0.0.1', 0));

  Future<void> close() => server.close();
}

void _answer(HttpRequest req, [String body = '{"version":"0.0.0"}']) {
  req.response
    ..statusCode = 200
    ..write(body);
  req.response.close();
}

void _secureStorage({String? ollamaHost}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async => call.method == 'read' &&
            (call.arguments as Map)['key'] == 'secure_ollama_host'
        ? ollamaHost
        : null,
  );
}

void _settings({bool zero = false, bool offline = false}) =>
    SharedPreferences.setMockInitialValues({
      _zeroKey: zero,
      _offlineKey: offline,
    });

Future<void> _settle([int ms = 200]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// Name of the loopback interface (a zone id that exists on this machine).
Future<String> _loopbackInterface() async => (await NetworkInterface.list(
      includeLoopback: true,
      type: InternetAddressType.any,
    ))
        .firstWhere((i) => i.addresses.any((a) => a.isLoopback))
        .name;

/// Sends a GET to [uri] with [client] and returns the status code.
Future<int> _getStatus(HttpClient client, Uri uri) async {
  final res = await (await client.getUrl(uri)).close();
  await res.drain<void>();
  return res.statusCode;
}

GhostPeer _peer(InternetAddress ip) => GhostPeer(
      id: 'p_${ip.address}',
      name: 'peer',
      ip: ip.address,
      lastSeen: DateTime.now(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _settings();
    _secureStorage();
    _net = _Net();
    IOOverrides.global = _net;
    HttpOverrides.global = _Http();
  });

  tearDown(() {
    IOOverrides.global = null;
    HttpOverrides.global = null;
  });

  group('policy table', () {
    // [zero, offline, kind, allowed]
    final table = <List<Object>>[
      [false, false, NetKind.internet, true],
      [false, false, NetKind.local, true],
      [false, true, NetKind.internet, false],
      [false, true, NetKind.local, true],
      [true, false, NetKind.internet, false],
      [true, false, NetKind.local, false],
      [true, true, NetKind.internet, false],
      [true, true, NetKind.local, false],
    ];

    for (final row in table) {
      final zero = row[0] as bool;
      final offline = row[1] as bool;
      final kind = row[2] as NetKind;
      final allowed = row[3] as bool;
      test('zero=$zero offline=$offline $kind -> $allowed', () async {
        final d = NetworkPolicy.decide(
          kind,
          zeroNetwork: zero,
          offline: offline,
        );
        expect(d.allowed, allowed);
        expect(d.message, allowed ? isEmpty : isNotEmpty);

        _settings(zero: zero, offline: offline);
        expect((await NetworkPolicy.check(kind)).allowed, allowed);
        if (allowed) {
          await NetworkPolicy.ensure(kind);
        } else {
          await expectLater(
            NetworkPolicy.ensure(kind),
            throwsA(isA<NetworkBlockedException>()),
          );
        }
      });
    }

    test('refusal messages are the existing French texts', () {
      final zero = NetworkPolicy.decide(
        NetKind.local,
        zeroNetwork: true,
        offline: true,
      );
      final offline = NetworkPolicy.decide(
        NetKind.internet,
        zeroNetwork: false,
        offline: true,
      );
      expect(zero.message, _zeroText);
      expect(offline.message, _offlineText);
      expect('${NetworkBlockedException(offline)}', _offlineText);
    });

    test('checkPeer judges the address of the other side', () async {
      _settings(offline: true);
      expect((await NetworkPolicy.checkPeer(_lan)).allowed, isTrue);
      expect((await NetworkPolicy.checkPeer(_public)).allowed, isFalse);
      expect((await NetworkPolicy.checkPeer(null)).allowed, isFalse);
    });
  });

  group('kindForHost', () {
    // Only address literals are judged without a lookup; names are `internet`
    // here and go through NetworkPolicy.resolve (see the resolve group).
    const local = [
      '127.0.0.1',
      '127.0.0.1.', // the trailing dot is dropped
      '127.1.2.3',
      '10.0.0.5',
      '172.16.0.1',
      '172.31.255.255',
      '192.168.1.20',
      '169.254.1.1',
      '100.64.0.1',
      '100.127.255.255',
      '::1',
      '[::1]',
      'fd12:3456::1',
      'fe80::1%eth0',
      '::ffff:192.168.0.9',
    ];
    const internet = [
      '1.1.1.1',
      '8.8.8.8',
      '172.15.0.1',
      '172.32.0.1',
      '100.63.0.1',
      '100.128.0.1',
      '192.169.0.1',
      '169.253.0.1',
      '2001:db8::1',
      '::ffff:8.8.8.8',
      'google.com',
      'localhost.evil.com',
      '10.0.0.1.evil.com',
      '2130706433',
      '0x7f.1',
      '',
      'fe80.example.com',
      'localhost', // a name: only resolve() may call it local
      'LOCALHOST.',
      'printer.local',
      'Nas.LOCAL.',
      'nas',
      '::127.0.0.1', // deprecated IPv4-compatible IPv6: not judged by its tail
      '64:ff9b::7f00:1', // NAT64 embedding of 127.0.0.1: not judged by its tail
      '0.0.0.0', // unspecified address: refused rather than guessed
      '224.0.0.1', // multicast
    ];
    for (final h in local) {
      test(
        'local: "$h"',
        () => expect(NetworkPolicy.kindForHost(h), NetKind.local),
      );
    }
    // Platform-dependent: the macOS parser reads it as 10.0.0.1, Linux
    // refuses it. Either way the kind must match the address it parses to,
    // since resolve() connects to that parsed address.
    test('"010.0.0.1" is judged by what it parses to', () {
      final parsed = InternetAddress.tryParse('010.0.0.1');
      expect(
        NetworkPolicy.kindForHost('010.0.0.1'),
        parsed == null
            ? NetKind.internet
            : NetworkPolicy.kindForAddress(parsed),
      );
    });
    for (final h in internet) {
      test(
        'internet: "$h"',
        () => expect(NetworkPolicy.kindForHost(h), NetKind.internet),
      );
    }
  });

  group('resolve', () {
    final calls = <String>[];
    Future<List<InternetAddress>> Function(String) lookup(
      List<String> answer,
    ) =>
        (name) async {
          calls.add(name);
          return [for (final a in answer) InternetAddress(a)];
        };
    setUp(calls.clear);

    test('a literal is returned as is, without a lookup', () async {
      final r =
          await NetworkPolicy.resolve('[::1]', lookup: lookup(['1.1.1.1']));
      expect(r.single.address, '::1');
      expect(
        (await NetworkPolicy.resolve('127.0.0.1.')).single.address,
        '127.0.0.1',
      );
      expect(calls, isEmpty);
    });

    test('Zero Network refuses any host before a lookup', () async {
      _settings(zero: true);
      for (final host in ['nas.local', 'localhost', 'example.test']) {
        await expectLater(
          NetworkPolicy.resolve(host, lookup: lookup(['192.168.1.5'])),
          throwsA(isA<NetworkBlockedException>()),
        );
      }
      await expectLater(
        NetworkPolicy.resolve('127.0.0.1'),
        throwsA(isA<NetworkBlockedException>()),
      );
      expect(calls, isEmpty);
    });

    test(
        'Offline: other names than localhost and *.local are refused '
        'without a lookup', () async {
      _settings(offline: true);
      for (final host in [
        'fritz.box',
        'nas',
        'example.test',
        'localhost.evil.test',
        'local',
        'nas.local.evil.test',
      ]) {
        await expectLater(
          NetworkPolicy.resolve(host, lookup: lookup(['192.168.1.5'])),
          throwsA(
            isA<NetworkBlockedException>().having(
              (e) => e.decision.message,
              'message',
              _offlineText,
            ),
          ),
          reason: host,
        );
      }
      expect(calls, isEmpty);
    });

    test('Offline: localhost and *.local must resolve to local addresses',
        () async {
      _settings(offline: true);
      expect(
        await NetworkPolicy.resolve('localhost',
            lookup: lookup(['::1', '127.0.0.1'])),
        hasLength(2),
      );
      expect(
        await NetworkPolicy.resolve('nas.local',
            lookup: lookup(['192.168.178.1', 'fe80::1'])),
        hasLength(2),
      );
      await expectLater(
        NetworkPolicy.resolve('printer.local', lookup: lookup(['8.8.8.8'])),
        throwsA(isA<NetworkBlockedException>()),
      );
      // one public address among local ones is enough to refuse
      await expectLater(
        NetworkPolicy.resolve('mixed.local',
            lookup: lookup(['10.0.0.1', '8.8.8.8'])),
        throwsA(isA<NetworkBlockedException>()),
      );
      expect(calls, ['localhost', 'nas.local', 'printer.local', 'mixed.local']);
    });

    test('Offline: the name is normalised before the lookup', () async {
      _settings(offline: true);
      await NetworkPolicy.resolve('NAS.Local.', lookup: lookup(['10.0.0.2']));
      expect(calls, ['nas.local']);
    });

    test('no setting: any name is looked up and any answer allowed', () async {
      final r = await NetworkPolicy.resolve('example.test',
          lookup: lookup(['8.8.8.8']));
      expect(r.single.address, '8.8.8.8');
      expect(calls, ['example.test']);
    });

    test('an empty answer is an error', () async {
      await expectLater(
        NetworkPolicy.resolve('x', lookup: lookup([])),
        throwsA(isA<SocketException>()),
      );
    });

    test('a zone id escaped in a URI host is kept', () async {
      final lo = await _loopbackInterface();
      final host = Uri.parse('http://[fe80::1%25$lo]:5000').host;
      final r = await NetworkPolicy.resolve(host, lookup: lookup(['1.1.1.1']));
      expect(r.single.address, 'fe80::1%$lo');
      expect(NetworkPolicy.kindForHost(host), NetKind.local);
      expect(calls, isEmpty);
    });
  });

  group('every checked address is tried', () {
    test('connect falls through to the next address', () async {
      final l = await _TcpCounter.start(); // listens on 127.0.0.1 only
      addTearDown(l.close);
      final socket = await NetworkPolicy.connect(
        [InternetAddress.loopbackIPv6, InternetAddress.loopbackIPv4],
        l.server.port,
      );
      socket.destroy();
      await _settle(100);
      expect(l.hits, 1);
    });

    test('connect throws when no address works', () async {
      final l = await _TcpCounter.start();
      final port = l.server.port;
      await l.close();
      await expectLater(
        NetworkPolicy.connect([InternetAddress.loopbackIPv4], port),
        throwsA(isA<SocketException>()),
      );
      await expectLater(
        NetworkPolicy.connect(const [], port),
        throwsA(isA<SocketException>()),
      );
    });

    test('the class client reaches a 127.0.0.1-only server by name', () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      final c = ClassroomClient(Uri.parse('http://localhost:${l.server.port}'));
      addTearDown(c.close);
      // The listener is not a teacher post: only the request counts here.
      await expectLater(
          c.connect('ABCD-EFGH-JKMN-PQRS-TVWX'), throwsA(isA<ClassroomException>()));
      expect(l.hits, 1);
    });

    test('the class client connects to the address it checked', () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      _settings(offline: true);
      final c = ClassroomClient(Uri.parse('http://localhost:${l.server.port}'));
      addTearDown(c.close);
      await expectLater(
          c.connect('ABCD-EFGH-JKMN-PQRS-TVWX'), throwsA(isA<ClassroomException>()));
      expect(l.hits, 1);
      // The name is looked up once, by the policy: the request goes to an
      // address literal, never to the name again.
      expect(_net.connects, isNotEmpty);
      for (final target in _net.connects) {
        final host = target.substring(0, target.lastIndexOf(':'));
        expect(InternetAddress.tryParse(host)?.isLoopback, isTrue,
            reason: target);
      }
    });

    test('the HTTP client connects to the given addresses only', () async {
      String? host;
      final l = await _Listener.start((req) {
        host = req.headers.value('host');
        _answer(req);
      });
      addTearDown(l.close);
      final port = l.server.port;
      final client =
          NetworkPolicy.httpClient(() => [InternetAddress.loopbackIPv4]);
      addTearDown(() => client.close(force: true));
      // The name in the URI is never looked up: it is only sent as Host.
      final status =
          await _getStatus(client, Uri.parse('http://teacher.test:$port/'));
      expect(status, 200);
      expect(l.hits, 1);
      expect(host, 'teacher.test:$port');
      expect(_net.connects, ['127.0.0.1:$port']);
    });

    test('the HTTP client falls through to the next address', () async {
      final l = await _Listener.start(_answer); // 127.0.0.1 only
      addTearDown(l.close);
      final port = l.server.port;
      final client = NetworkPolicy.httpClient(
        () => [InternetAddress.loopbackIPv6, InternetAddress.loopbackIPv4],
      );
      addTearDown(() => client.close(force: true));
      final status =
          await _getStatus(client, Uri.parse('http://localhost:$port/'));
      expect(status, 200);
      expect(l.hits, 1);
      expect(_net.connects, ['::1:$port', '127.0.0.1:$port']);
    });

    test('the HTTP client moves on from an address that does not answer',
        () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      final port = l.server.port;
      _net.silent.add(_lan.address);
      final client = NetworkPolicy.httpClient(
        () => [_lan, InternetAddress.loopbackIPv4],
      );
      addTearDown(() => client.close(force: true));
      final watch = Stopwatch()..start();
      final status =
          await _getStatus(client, Uri.parse('http://teacher.local:$port/'));
      expect(status, 200);
      expect(l.hits, 1);
      expect(_net.connects, ['${_lan.address}:$port', '127.0.0.1:$port']);
      // Each address has its own connect timeout, well inside the class
      // client's 8 s answer time.
      expect(watch.elapsed, lessThan(const Duration(seconds: 6)));
    });

    test('the HTTP client speaks TLS to an https URI', () async {
      final l = await _Listener.start(_answer); // plain HTTP only
      addTearDown(l.close);
      final client =
          NetworkPolicy.httpClient(() => [InternetAddress.loopbackIPv4]);
      addTearDown(() => client.close(force: true));
      await expectLater(
        _getStatus(client, Uri.parse('https://localhost:${l.server.port}/')),
        throwsA(isA<TlsException>()),
      );
      expect(l.hits, 0);
    });

    test('a failed TLS handshake closes the connection', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final closed = Completer<void>();
      server.listen((s) {
        addTearDown(s.destroy);
        s.listen(
          (_) => s.write('HTTP/1.1 400 Bad Request\r\n\r\n'),
          onDone: () => closed.isCompleted ? null : closed.complete(),
          onError: (_) => closed.isCompleted ? null : closed.complete(),
        );
      });
      final client =
          NetworkPolicy.httpClient(() => [InternetAddress.loopbackIPv4]);
      addTearDown(() => client.close(force: true));
      await expectLater(
        _getStatus(client, Uri.parse('https://localhost:${server.port}/')),
        throwsA(isA<TlsException>()),
      );
      await closed.future.timeout(const Duration(seconds: 2));
    });

    test('the HTTP client reads the addresses at each connection', () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      final port = l.server.port;
      var addrs = [InternetAddress('127.0.0.2')];
      final client = NetworkPolicy.httpClient(() => addrs);
      addTearDown(() => client.close(force: true));
      final uri = Uri.parse('http://teacher.local:$port/');
      // 127.0.0.2 has no listener on this port: the connection is refused.
      await expectLater(
          _getStatus(client, uri), throwsA(isA<SocketException>()));
      addrs = [InternetAddress.loopbackIPv4];
      expect(await _getStatus(client, uri), 200);
      expect(l.hits, 1);
    });
  });

  group('setting changes apply at once', () {
    test('SettingsProvider signals a change after saving', () async {
      final settings = SettingsProvider();
      await _settle(50);
      final before = NetworkPolicy.changes.value;
      await settings.setZeroNetworkMode(true);
      expect(NetworkPolicy.changes.value, greaterThan(before));
      final mid = NetworkPolicy.changes.value;
      await settings.setOfflineMode(true);
      expect(NetworkPolicy.changes.value, greaterThan(mid));
      // the value was persisted before the signal
      expect((await NetworkPolicy.check(NetKind.local)).allowed, isFalse);
      final last = NetworkPolicy.changes.value;
      await settings.reload(); // e.g. after a backup restore
      expect(NetworkPolicy.changes.value, greaterThan(last));
    });

    test('a running class server stops when Zero Network is turned on',
        () async {
      final server = await _classServer();
      await server.start(quiz: _classQuiz(), port: 0);
      expect(server.running, isTrue);

      _settings(zero: true);
      NetworkPolicy.notifyChanged();
      await _settle();
      expect(server.running, isFalse);
      expect(_net.servers.single.closed, isTrue);
    });

    test('a running class server survives Offline mode', () async {
      final server = await _classServer();
      await server.start(quiz: _classQuiz(), port: 0);

      _settings(offline: true);
      NetworkPolicy.notifyChanged();
      await _settle();
      expect(server.running, isTrue);
    });

    test('a refused class server start says why', () async {
      _settings(zero: true);
      final server = await _classServer();
      await expectLater(
        server.start(quiz: _classQuiz(), port: 0),
        throwsA(isA<NetworkBlockedException>()
            .having((e) => e.toString(), 'message', _zeroText)),
      );
    });

    test('Ghost Link stops when Zero Network is turned on', () async {
      final gl = GhostLinkService();
      addTearDown(gl.stop);
      expect(await gl.start(), isTrue);
      _settings(zero: true);
      NetworkPolicy.notifyChanged();
      await _settle(300);
      expect(gl.isRunning, isFalse);
    });

    test('Offline mode closes Ghost Link connections to public addresses',
        () async {
      final gl = GhostLinkService();
      addTearDown(gl.stop);
      expect(await gl.start(), isTrue);
      final public = _FakeSocket(_public);
      final lan = _FakeSocket(_lan);
      _net.servers.single
        ..accept(public)
        ..accept(lan);
      await _settle();
      expect(public.finished, isFalse);

      _settings(offline: true);
      NetworkPolicy.notifyChanged();
      await _settle(300);
      expect(gl.isRunning, isTrue);
      await public.done.timeout(const Duration(seconds: 1));
      expect(lan.destroyed, isFalse);
    });
  });

  group('Ghost Link discovery source filter', () {
    test('no setting: announces from any source are accepted', () {
      expect(
        GhostLinkService.udpSourceAllowed(_public, internetAllowed: true),
        isTrue,
      );
      expect(
        GhostLinkService.udpSourceAllowed(_lan, internetAllowed: true),
        isTrue,
      );
    });

    test('a refused Internet class drops public sources only', () {
      expect(
        GhostLinkService.udpSourceAllowed(_public, internetAllowed: false),
        isFalse,
      );
      expect(
        GhostLinkService.udpSourceAllowed(_lan, internetAllowed: false),
        isTrue,
      );
    });
  });

  // The groups below use the services' existing API only.

  group('Ghost Link', () {
    tearDown(() => GhostLinkService().stop());

    test('start under Zero Network opens nothing', () async {
      _settings(zero: true);
      final gl = GhostLinkService();
      expect(await gl.start(), isFalse);
      expect(gl.isRunning, isFalse);
      expect(gl.lastStartError, _zeroText);
      expect(_net.servers, isEmpty);
    });

    test('Offline: a client from a public address is dropped unanswered',
        () async {
      _settings(offline: true);
      final gl = GhostLinkService();
      expect(await gl.start(), isTrue);
      final public = _FakeSocket(_public);
      final lan = _FakeSocket(_lan);
      _net.servers.single
        ..accept(public)
        ..accept(lan);
      await _settle();

      expect(public.destroyed, isTrue);
      expect(public.written, isEmpty);
      expect(lan.destroyed, isFalse);
      // Protocol v4: only a random challenge goes out until the client has
      // proved the room key; nothing sealed is sent to an unknown host.
      expect(lan.written, contains('challenge'));
      expect(lan.written, isNot(contains('secure_msg')));
    });

    test('a packet is not sent once the settings refuse its peer', () async {
      final gl = GhostLinkService();
      expect(await gl.start(), isTrue);
      final public = _FakeSocket(_public);
      _net.servers.single.accept(public);
      await _settle();
      // The peer proves the room key with a sealed handshake bound to the
      // challenge it was given: only then does the service talk back.
      final nonce = (jsonDecode(public.written.trim().split('\n').first)
          as Map<String, dynamic>)['nonce'] as String;
      final codec = GhostLinkCodec(
        keys: await GhostRoomKeys.derive(gl.roomPassword),
        identity: await GhostDeviceIdentity.fromSeed(List<int>.filled(32, 7)),
      );
      public.feed('{"type":"challenge","nonce":"${'ab' * 16}"}');
      public.feed(
          (await codec.seal({'type': 'handshake', 'name': 'P'}, channel: nonce))
              .wire);
      await _settle(500);
      final before = public.written;
      expect(before, contains('secure_msg')); // accepted with no setting on

      // Changed behind the service's back: the send path checks by itself.
      _settings(offline: true);
      await gl.requestRemoteInfo(_peer(_public));
      await _settle();
      expect(public.written, before);
      expect(public.destroyed, isTrue);
    });

    test('Offline: no message is sent to a public address', () async {
      _settings(offline: true);
      final gl = GhostLinkService();
      expect(await gl.sendMessage(_peer(_public), 'hi'), isFalse);
      expect(_net.connects, isEmpty);
    });

    test('Offline: a manual peer given by name is not looked up', () async {
      _settings(offline: true);
      final gl = GhostLinkService();
      await gl.addManualPeer('peer.example', '');
      expect(await gl.verifyPeerConnection('peer.example'), isFalse);
      expect(_net.connects, isEmpty);
    });

    test('Zero Network: no message is sent, even to loopback', () async {
      _settings(zero: true);
      final gl = GhostLinkService();
      expect(
        await gl.sendMessage(_peer(InternetAddress.loopbackIPv4), 'hi'),
        isFalse,
      );
      expect(_net.connects, isEmpty);
    });
  });

  group('class server and client', () {
    test('the server does not start under Zero Network', () async {
      _settings(zero: true);
      final server = await _classServer();
      await expectLater(server.start(quiz: _classQuiz(), port: 0),
          throwsA(isA<NetworkBlockedException>()));
      expect(server.running, isFalse);
      expect(_net.servers, isEmpty);
    });

    test('Offline: the server answers LAN clients only', () async {
      _settings(offline: true);
      final server = await _classServer();
      await server.start(quiz: _classQuiz(), port: 0);
      final bound = _net.servers.single;

      expect(await _httpGet(bound, _lan, ClassProtocol.hello),
          startsWith('HTTP/1.1 200'));
      expect(await _httpGet(bound, _public, ClassProtocol.hello),
          startsWith('HTTP/1.1 403'));
      expect(server.running, isTrue);
    });

    test('the client sends nothing under Zero Network', () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      _settings(zero: true);
      final c = ClassroomClient(Uri.parse(l.base));
      addTearDown(c.close);
      await expectLater(
        c.connect('ABCD-EFGH-JKMN-PQRS-TVWX'),
        throwsA(isA<ClassroomException>()
            .having((e) => e.toString(), 'message', contains(_zeroText))),
      );
      expect(l.hits, 0);
    });

    for (final teacher in ['203.0.113.7', 'teacher.example']) {
      test('Offline: the client refuses "$teacher"', () async {
        _settings(offline: true);
        final c = ClassroomClient(Uri.parse('http://$teacher:5000'));
        addTearDown(c.close);
        await expectLater(
          c.connect('ABCD-EFGH-JKMN-PQRS-TVWX'),
          throwsA(isA<ClassroomException>()
              .having((e) => e.toString(), 'message', contains(_offlineText))),
        );
        expect(_net.connects, isEmpty);
      });
    }

    test('discovery does not listen under Zero Network', () async {
      _settings(zero: true);
      final d = TeacherDiscovery(port: 0);
      expect(await d.start(), isFalse);
    });
  });

  group('enrollment', () {
    for (final mode in ['zero', 'offline']) {
      test('$mode: nothing is sent to a public enrollment server', () async {
        _settings(zero: mode == 'zero', offline: mode == 'offline');
        await EnrollmentService.enrollDevice(EnrollmentToken(
          lxcUrl: 'http://203.0.113.7:8443',
          lxcPublicKey: '',
          tenantId: 't',
          profileType: 'student',
        ));
        expect(_net.connects, isEmpty);
      });
    }
  });

  group('Ollama', () {
    test('Zero Network: no request reaches a loopback server', () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      _secureStorage(ollamaHost: l.base);
      _settings(zero: true);

      final status = await OllamaService.checkStatus();
      expect(status.running, isFalse);
      await expectLater(
        OllamaService.stream('m', [
          {'role': 'user', 'content': 'hi'},
        ]).toList(),
        throwsA(anything),
      );
      expect(await OllamaService.generateQcm('m', 'text'), isNull);
      expect(l.hits, 0);
    });

    test('Offline mode: loopback Ollama stays reachable', () async {
      final l = await _Listener.start(_answer);
      addTearDown(l.close);
      _secureStorage(ollamaHost: l.base);
      _settings(offline: true);

      final status = await OllamaService.checkStatus(includeModels: false);
      expect(status.running, isTrue);
      expect(l.hits, 1);
    });

    test('redirects are not followed', () async {
      final target = await _Listener.start(_answer);
      addTearDown(target.close);
      final first = await _Listener.start((req) {
        req.response
          ..statusCode = 302
          ..headers.set('location', '${target.base}/api/version');
        req.response.close();
      });
      addTearDown(first.close);
      _secureStorage(ollamaHost: first.base);

      final status = await OllamaService.checkStatus(includeModels: false);
      expect(status.running, isFalse);
      expect(first.hits, 1);
      expect(target.hits, 0);
    });

    test('requests go to the address the policy returned', () async {
      final hosts = <String?>[];
      final l = await _Listener.start((req) {
        hosts.add(req.headers.value('host'));
        _answer(req);
      });
      addTearDown(l.close);
      final port = l.server.port;
      _secureStorage(ollamaHost: 'http://localhost:$port');
      _settings(offline: true);

      expect((await OllamaService.checkStatus()).running, isTrue); // 2
      await OllamaService.stream('m', [
        {'role': 'user', 'content': 'hi'},
      ]).toList(); // 1
      await OllamaService.generateQcm('m', 'text'); // 1
      expect(l.hits, 4);
      // The name is looked up once, by the policy; it stays in Host.
      expect(hosts, everyElement('localhost:$port'));
      expect(_net.connects, isNotEmpty);
      for (final target in _net.connects) {
        final host = target.substring(0, target.lastIndexOf(':'));
        expect(InternetAddress.tryParse(host)?.isLoopback, isTrue,
            reason: target);
      }
    });
  });

  group('GitHub and the course relay', () {
    for (final mode in ['zero', 'offline']) {
      final text = mode == 'zero' ? _zeroText : _offlineText;

      test('$mode: GitHub is not contacted', () async {
        _settings(zero: mode == 'zero', offline: mode == 'offline');
        final gh = GithubService();
        Object? error;
        try {
          await gh.listAvailableUpdates();
        } catch (e) {
          error = e;
        }
        expect('$error', contains(text));
        expect(await gh.fetchOfficialAppVersion(), isNull);
        expect(await gh.countAvailableModuleUpdates(), isNot(greaterThan(0)));
        expect(_net.connects, isEmpty);
      });

      test('$mode: the relay proxy is not contacted', () async {
        final proxy = await _Listener.start(_answer);
        addTearDown(proxy.close);
        _settings(zero: mode == 'zero', offline: mode == 'offline');

        Object? error;
        try {
          await PhantomCoursesService.checkForUpdates(
            proxyPort: proxy.server.port,
          );
        } catch (e) {
          error = e;
        }
        expect('$error', contains(text));
        expect(proxy.hits, 0);
      });
    }
  });

  group('backup restore', () {
    late Uint8List allOff;
    late Uint8List allOn;
    const password = 'pw';

    setUpAll(() async {
      final backup = BackupService();
      SharedPreferences.setMockInitialValues({});
      _secureStorage();
      allOff = await backup.exportEncrypted(password: password);
      _settings(zero: true, offline: true);
      allOn = await backup.exportEncrypted(password: password);
    });

    /// Restores [file] and returns [zero, offline] afterwards.
    Future<List<bool>> restore(Uint8List file) async {
      await BackupService().importEncrypted(bytes: file, password: password);
      final prefs = await SharedPreferences.getInstance();
      return [
        prefs.getBool(_zeroKey) ?? false,
        prefs.getBool(_offlineKey) ?? false,
      ];
    }

    test('never switches a network setting off', () async {
      _settings(zero: true, offline: true);
      expect(await restore(allOff), [true, true]);
      _settings(zero: false, offline: true);
      expect(await restore(allOff), [false, true]);
    });

    test('applies the stricter settings of the backup', () async {
      _settings();
      expect(await restore(allOn), [true, true]);
    });
  });

  group('NetKit', () {
    Future<void> openTab(WidgetTester tester, String tab) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider(create: (_) => ShellProvider()),
          ],
          child: const MaterialApp(home: Scaffold(body: NetKitScreen())),
        ),
      );
      await tester.pump();
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
    }

    Future<void> scan(WidgetTester tester, String host, int port) async {
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), host);
      await tester.enterText(fields.at(1), '$port');
      // Real sockets only make progress outside the fake-async zone.
      await tester.runAsync(() async {
        await tester.tap(find.text('Scanner'));
        await _settle(400);
      });
      await tester.pump();
    }

    Future<void> press(WidgetTester tester, String button) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(button));
        await _settle(400);
      });
      await tester.pump();
    }

    testWidgets('port scan under Zero Network connects to nothing', (
      tester,
    ) async {
      _settings(zero: true);
      late _TcpCounter l;
      await tester.runAsync(() async => l = await _TcpCounter.start());
      addTearDown(() => l.close());

      await openTab(tester, 'Port Scanner');
      await scan(tester, '127.0.0.1', l.server.port);

      expect(l.hits, 0);
      expect(find.text(_zeroText), findsOneWidget);
    });

    testWidgets('port scan under Offline mode: LAN yes, Internet no', (
      tester,
    ) async {
      _settings(offline: true);
      late _TcpCounter l;
      await tester.runAsync(() async => l = await _TcpCounter.start());
      addTearDown(() => l.close());

      await openTab(tester, 'Port Scanner');
      await scan(tester, '203.0.113.9', 80);
      expect(find.text(_offlineText), findsOneWidget);
      expect(_net.connects, isEmpty);

      await scan(tester, '127.0.0.1', l.server.port);
      expect(l.hits, 1);
    });

    testWidgets('port scan of a name under Offline mode', (tester) async {
      _settings(offline: true);
      late _TcpCounter l;
      await tester.runAsync(() async => l = await _TcpCounter.start());
      addTearDown(() => l.close());

      await openTab(tester, 'Port Scanner');
      await scan(tester, 'scanme.example', 80);
      expect(find.text(_offlineText), findsOneWidget);
      expect(_net.connects, isEmpty);

      // localhost may resolve to ::1 first: every address is tried
      await scan(tester, 'localhost', l.server.port);
      expect(l.hits, 1);
    });

    for (final mode in ['zero', 'offline']) {
      final text = mode == 'zero' ? _zeroText : _offlineText;

      testWidgets('$mode: dns lookup of a name is refused', (tester) async {
        _settings(zero: mode == 'zero', offline: mode == 'offline');
        await openTab(tester, 'DNS');
        await tester.enterText(find.byType(TextField).first, 'example.test');
        await press(tester, 'dig');
        expect(find.text(text), findsOneWidget);
      });

      testWidgets('$mode: batch dns lookup is refused', (tester) async {
        _settings(zero: mode == 'zero', offline: mode == 'offline');
        await openTab(tester, 'DNS');
        await press(tester, 'Batch');
        expect(find.text(text), findsOneWidget);
      });
    }
  });

  group('course lab markdown', () {
    testWidgets('a remote image is replaced by the blocked placeholder', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const lab = CourseLab(
        id: 't',
        title: 'Test',
        scenario: 'Intro ![pixel](http://127.0.0.1:9/p.png) fin.',
        steps: [
          LabStep(task: 'x', checks: [LabCheck('dir', '~/x')]),
        ],
        debrief: 'Bravo.',
      );
      await tester.pumpWidget(
        const MaterialApp(home: CourseLabScreen(lab: lab)),
      );

      expect(find.byType(Image), findsNothing);
      expect(find.textContaining('Image bloquée par sécurité'), findsOneWidget);
    });
  });
}

ClassQuiz _classQuiz() => ClassQuiz(
      id: 'q1',
      title: 'Réseaux',
      questions: const [
        ClassQuestion(
            id: 'a', text: 'Port SSH ?', choices: ['21', '22'], correct: [1]),
      ],
    );

/// A class server on a temporary store, without UDP beacon; disposed after
/// the test.
Future<ClassroomServer> _classServer() async {
  final dir = await Directory.systemTemp.createTemp('class_policy');
  final server = ClassroomServer(store: ClassroomStore(dir), broadcast: false);
  addTearDown(() async {
    await server.dispose();
    await dir.delete(recursive: true);
  });
  return server;
}
