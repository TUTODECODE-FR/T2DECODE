// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:tutodecode/features/education/classroom/classroom_client.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/classroom/classroom_server.dart';
import 'package:tutodecode/features/education/classroom/classroom_store.dart';
import 'package:tutodecode/features/education/classroom/session_crypto.dart';

ClassQuiz _quiz({bool reveal = false}) => ClassQuiz(
      id: 'q1',
      title: 'Réseaux',
      revealScore: reveal,
      questions: const [
        ClassQuestion(
            id: 'a',
            text: 'Port SSH ?',
            choices: ['21', '22', '80'],
            correct: [1],
            points: 2),
        ClassQuestion(
            id: 'b',
            text: 'Protocoles chiffrés ?',
            choices: ['HTTPS', 'Telnet', 'SSH'],
            correct: [0, 2]),
      ],
    );

/// Loopback HTTP server that answers with [handler] and records the requests
/// it receives (their number and `Host` headers).
class _Post {
  _Post(this.server, this.handler) {
    server.listen((req) {
      hits++;
      hosts.add(req.headers.value('host'));
      handler(req);
    });
  }
  final HttpServer server;
  final void Function(HttpRequest) handler;
  int hits = 0;
  final hosts = <String?>[];
  String get base => 'http://127.0.0.1:${server.port}';

  static Future<_Post> start(void Function(HttpRequest) handler) async =>
      _Post(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), handler);

  Future<void> close() => server.close(force: true);
}

void _json(HttpRequest req, int status, Object body) {
  req.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  req.response.close();
}

/// What a teacher's post answers to `hello`.
void _hello(HttpRequest req) => _json(req, HttpStatus.ok, {
      'app': ClassProtocol.app,
      'v': ClassProtocol.version,
      'sid': 's1',
      'name': 'c',
    });

/// Answers [status] with a `Location` on [to], same path.
void Function(HttpRequest) _moved(int status, String to) => (req) {
      req.response
        ..statusCode = status
        ..headers.set('location', '$to${req.uri.path}');
      req.response.close();
    };

/// Records the hosts the app connects to and refuses every connection that
/// is not loopback, so no test reaches another machine.
base class _Connects extends IOOverrides {
  final hosts = <String>[];

  bool _record(Object host) {
    hosts.add(host is InternetAddress ? host.address : '$host');
    return host is InternetAddress
        ? host.isLoopback
        : (InternetAddress.tryParse('$host')?.isLoopback ?? false);
  }

  @override
  Future<Socket> socketConnect(
    host,
    int port, {
    sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) =>
      _record(host)
          ? super.socketConnect(host, port, timeout: timeout)
          : Future.error(const SocketException('no network in tests'));

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    host,
    int port, {
    sourceAddress,
    int sourcePort = 0,
  }) =>
      _record(host)
          ? super.socketStartConnect(host, port)
          : Future.error(const SocketException('no network in tests'));
}

void main() {
  // The class server and client read the network settings (no setting on).
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real loopback HTTP, as before the binding
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('notation', () {
    test('ensemble exact = juste, sinon 0 (pas de points partiels)', () {
      final q = _quiz();
      final s = scoreAnswers(q, {
        'a': [1],
        'b': [0],
      });
      expect(s.points, 2);
      expect(s.total, 3);
      expect(s.perQuestion, {'a': true, 'b': false});
      expect(
          scoreAnswers(q, {
            'a': [1],
            'b': [2, 0],
          }).points,
          3);
      expect(
          scoreAnswers(q, {
            'b': [0, 1, 2]
          }).points,
          0);
      expect(scoreAnswers(q, {}).outOf20, 0);
      expect(
          scoreAnswers(q, {
            'a': [1],
            'b': [0, 2]
          }).outOf20,
          20);
    });

    test('parseAnswers refuse les réponses mal formées', () {
      final q = _quiz();
      expect(parseAnswers(q, 'x'), isNull);
      expect(
          parseAnswers(q, {
            'zz': [0]
          }),
          isNull);
      expect(
          parseAnswers(q, {
            'a': [3]
          }),
          isNull);
      expect(
          parseAnswers(q, {
            'a': ['1']
          }),
          isNull);
      expect(
          parseAnswers(q, {
            'a': [0, 1]
          }),
          isNull,
          reason: 'question à réponse unique');
      expect(
          parseAnswers(q, {
            'b': [2, 0, 2]
          }),
          {
            'b': [0, 2]
          });
    });

    test('validation du QCM : total jamais nul', () {
      expect(_quiz().validate(), isNull);
      expect(const ClassQuiz(id: 'x', title: 'T', questions: []).validate(),
          isNotNull);
      final bad = _quiz().copyWith(questions: [
        const ClassQuestion(
            id: 'a', text: 'Q', choices: ['1', '2'], correct: [], points: 1),
      ]);
      expect(bad.validate(), contains('bonne réponse'));
      final zero = _quiz().copyWith(questions: [
        const ClassQuestion(
            id: 'a', text: 'Q', choices: ['1', '2'], correct: [0], points: 0),
      ]);
      expect(zero.validate(), isNotNull);
    });

    test('noms d’élèves nettoyés', () {
      expect(cleanStudentName('  Léa   Martin '), 'Léa Martin');
      expect(cleanStudentName(''), isNull);
      expect(cleanStudentName('a' * 61), isNull);
      expect(cleanStudentName('x\u0000y'), isNull);
      expect(cleanStudentName(42), isNull);
    });

    test('CSV : guillemets échappés et formules neutralisées', () {
      expect(csvField('=HYPERLINK("x")'), '"\'=HYPERLINK(""x"")"');
      expect(csvField('+1'), '"\'+1"');
      expect(csvField('a;b\nc'), '"a;b c"');
      final s = StudentRecord(
          id: '1', name: '@evil', ip: '', joinedAt: DateTime(2026));
      final csv = exportResultsCsv(_quiz(), [s]);
      expect(csv, contains('"\'@evil";"ABS"'));
    });
  });

  group('chiffrement de session', () {
    test('aller-retour, mauvais code, altération, mauvais contexte', () async {
      final code = SessionCrypto.newCode();
      final a = await SessionCrypto.derive(code, 'sid1');
      final b = await SessionCrypto.derive(
          SessionCrypto.formatCode(code).toLowerCase(), 'sid1');
      final env = await a.seal({'x': 1}, 'L');
      expect(await b.open(env, 'L'), {'x': 1});

      var other = SessionCrypto.newCode();
      while (other == code) {
        other = SessionCrypto.newCode();
      }
      final wrong = await SessionCrypto.derive(other, 'sid1');
      expect(
          () => wrong.open(env, 'L'), throwsA(isA<SessionCryptoException>()));
      expect(() => b.open(env, 'M'), throwsA(isA<SessionCryptoException>()));

      final bytes = base64.decode(env['c']!);
      bytes[0] ^= 1;
      final tampered = {...env, 'c': base64.encode(bytes)};
      expect(
          () => b.open(tampered, 'L'), throwsA(isA<SessionCryptoException>()));
    });

    test('normalisation du code saisi', () {
      expect(SessionCrypto.normalizeCode('abcd-efgh-jkmn'), 'ABCDEFGHJKMN');
      expect(SessionCrypto.normalizeCode('0OIL 1234 5678'), '001112345678');
      expect(SessionCrypto.normalizeCode('ABCD'), isNull);
      expect(SessionCrypto.normalizeCode('ABCD-EFGH-JKMU'), isNull);
      expect(SessionCrypto.formatCode('ABCDEFGHJKMN'), 'ABCD-EFGH-JKMN');
    });
  });

  group('adresses', () {
    test('IPv4, port, IPv6, nom', () {
      expect(ClassroomClient.parseAddress('192.168.1.5').toString(),
          'http://192.168.1.5:${ClassProtocol.defaultPort}');
      expect(ClassroomClient.parseAddress('192.168.1.5:5000')!.port, 5000);
      expect(ClassroomClient.parseAddress('[fe80::1]:5000')!.host, 'fe80::1');
      expect(ClassroomClient.parseAddress('fe80::1')!.host, 'fe80::1');
      expect(ClassroomClient.parseAddress('prof.local')!.host, 'prof.local');
      expect(ClassroomClient.parseAddress(''), isNull);
      expect(ClassroomClient.parseAddress('h:80'), isNull);
      expect(ClassroomClient.parseAddress('ftp://h'), isNull);
    });
  });

  group('class client requests', () {
    for (final status in [301, 302, 303, 307, 308]) {
      test('connect does not follow a $status answer', () async {
        final other = await _Post.start(_hello);
        addTearDown(other.close);
        final first = await _Post.start(_moved(status, other.base));
        addTearDown(first.close);
        final c = ClassroomClient(Uri.parse(first.base));
        addTearDown(c.close);
        await expectLater(
            c.connect('ABCD-EFGH-JKMN'), throwsA(isA<ClassroomException>()));
        expect(first.hits, 1);
        expect(other.hits, 0);
      });
    }

    // A POST answered with 303 is the redirect an HTTP client would follow.
    final posts = <String, Future<Object?> Function(ClassroomClient)>{
      'join': (c) => c.join('Lea'),
      'fetch': (c) => c.fetch(),
      'submit': (c) => c.submit('q1', const {}),
    };
    for (final call in posts.entries) {
      test('${call.key} does not follow a 303 answer', () async {
        final other = await _Post.start((req) => _json(req, HttpStatus.ok, {}));
        addTearDown(other.close);
        final first = await _Post.start((req) => req.method == 'GET'
            ? _hello(req)
            : _moved(HttpStatus.seeOther, other.base)(req));
        addTearDown(first.close);
        final c = ClassroomClient(Uri.parse(first.base));
        addTearDown(c.close);
        await c.connect('ABCD-EFGH-JKMN');
        await expectLater(call.value(c), throwsA(isA<ClassroomException>()));
        expect(first.hits, 2);
        expect(other.hits, 0);
      });
    }

    test('requests carry the host name the pupil typed', () async {
      final teacher = await _Post.start(_hello);
      addTearDown(teacher.close);
      final port = teacher.server.port;
      final c = ClassroomClient(Uri.parse('http://localhost:$port'));
      addTearDown(c.close);
      await c.connect('ABCD-EFGH-JKMN');
      expect(teacher.hosts, ['localhost:$port']);
    });

    test('a link-local teacher address keeps its zone id', () async {
      final lo = (await NetworkInterface.list(
              includeLoopback: true, type: InternetAddressType.any))
          .firstWhere((i) => i.addresses.any((a) => a.isLoopback))
          .name;
      final net = _Connects();
      IOOverrides.global = net;
      addTearDown(() => IOOverrides.global = null);
      final c = ClassroomClient(Uri.parse('http://[fe80::1%25$lo]:5000'));
      addTearDown(c.close);
      // Refused by the test (not loopback): only the target counts here.
      await expectLater(
          c.connect('ABCD-EFGH-JKMN'), throwsA(isA<ClassroomException>()));
      expect(net.hosts, isNotEmpty);
      expect(net.hosts, everyElement('fe80::1%$lo'));
    });
  });

  group('serveur', () {
    late Directory dir;
    late ClassroomServer server;
    late Uri base;

    Future<ClassSession> startWith(ClassQuiz q) async {
      final s = await server.start(quiz: q, className: '2nde B', port: 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
      return s;
    }

    Future<ClassroomClient> joined(ClassSession s, String name) async {
      final c = ClassroomClient(base);
      await c.connect(s.code);
      await c.join(name);
      return c;
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('classe_test');
      server = ClassroomServer(
          store: ClassroomStore(dir), broadcast: false, rng: Random(1));
    });

    tearDown(() async {
      await server.dispose();
      await dir.delete(recursive: true);
    });

    test('parcours complet : note recalculée côté enseignant', () async {
      final s = await startWith(_quiz());
      final c = await joined(s, 'Léa');

      var v = await c.fetch();
      expect(v.state, ClassState.waiting);
      expect(v.quiz, isNull, reason: 'QCM invisible avant le lancement');
      await expectLater(c.submit('q1', {}), throwsA(isA<ClassroomException>()));

      await server.setState(ClassState.open);
      v = await c.fetch();
      expect(v.quiz!.questions.length, 2);
      expect(v.quiz!.questions[1].multiple, isTrue);

      v = await c.submit('q1', {
        'a': [1],
        'b': [0, 2],
      });
      expect(v.submitted, isTrue);
      expect(v.points, isNull, reason: 'note non révélée par défaut');

      final st = server.session!.students.single;
      expect(st.score!.points, 3);
      expect(st.score!.outOf20, 20);

      await expectLater(
          c.submit('q1', {
            'a': [1]
          }),
          throwsA(isA<ClassroomException>()
              .having((e) => e.message, 'message', contains('déjà'))));
      c.close();

      final saved = jsonDecode(
              await File('${dir.path}/sessions/${s.id}.json').readAsString())
          as Map;
      expect((saved['students'] as List).single['points'], 3);
    });

    test('le corrigé ne quitte jamais le poste enseignant', () async {
      final s = await startWith(_quiz());
      await server.setState(ClassState.open);
      final crypto = await SessionCrypto.derive(s.code, s.id);
      Future<Map<String, dynamic>> post(
          String path, Map<String, dynamic> p) async {
        final env = await crypto.seal(p, ClassProtocol.requestLabel(path));
        final r = await http.post(base.resolve(path),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(env));
        return crypto.open(
            jsonDecode(r.body), ClassProtocol.responseLabel(path),
            bind: SessionCrypto.nonceOf(env));
      }

      final j = await post(ClassProtocol.join, {'name': 'Tom'});
      final v = await post(ClassProtocol.quiz, {'token': j['token']});
      expect(jsonEncode(v), isNot(contains('correct')));
    });

    test('une requête captée puis rejouée est refusée', () async {
      final s = await startWith(_quiz());
      final crypto = await SessionCrypto.derive(s.code, s.id);
      final env = await crypto.seal(
          {'name': 'Alice'}, ClassProtocol.requestLabel(ClassProtocol.join));
      Future<int> send() async =>
          (await http.post(base.resolve(ClassProtocol.join),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode(env)))
              .statusCode;
      expect(await send(), 200);
      for (var i = 0; i < 5; i++) {
        expect(await send(), HttpStatus.conflict);
      }
      expect(s.students, hasLength(1));
    });

    test('note révélée si l’enseignant l’a choisi ; doublons de noms',
        () async {
      final s = await startWith(_quiz(reveal: true));
      await server.setState(ClassState.open);
      final c1 = await joined(s, 'Léa');
      final c2 = await joined(s, 'Léa');
      expect(c2.name, 'Léa (2)');
      final v = await c1.submit('q1', {
        'a': [0]
      });
      expect(v.points, 0);
      expect(v.total, 3);
      c1.close();
      c2.close();
    });

    test('sans le code : 401, et blocage après trop d’échecs', () async {
      final s = await startWith(_quiz());
      var other = SessionCrypto.newCode();
      while (other == s.code) {
        other = SessionCrypto.newCode();
      }
      final c = ClassroomClient(base);
      await c.connect(other);
      await expectLater(
          c.join('Intrus'),
          throwsA(isA<ClassroomException>()
              .having((e) => e.message, 'message', contains('incorrect'))));
      for (var i = 0; i < 9; i++) {
        await expectLater(c.join('Intrus'), throwsA(anything));
      }
      final r = await http.get(base.resolve(ClassProtocol.hello));
      expect(r.statusCode, HttpStatus.tooManyRequests);
      expect(server.session!.students, isEmpty);
      c.close();
    });

    test('requêtes en clair, trop grosses ou inconnues refusées', () async {
      await startWith(_quiz());
      const json = {'Content-Type': 'application/json'};
      var r = await http.post(base.resolve(ClassProtocol.submit),
          headers: json,
          body: jsonEncode({'name': 'x', 'score': 20, 'total': 20}));
      expect(r.statusCode, HttpStatus.unauthorized);
      r = await http.post(base.resolve(ClassProtocol.join),
          headers: json, body: 'a' * (ClassProtocol.maxBodyBytes + 1));
      expect(r.statusCode, HttpStatus.requestEntityTooLarge);
      r = await http.get(base.resolve('/api/submit-score'));
      expect(r.statusCode, HttpStatus.notFound);
      r = await http.get(base.resolve(ClassProtocol.join));
      expect(r.statusCode, HttpStatus.methodNotAllowed);
      expect(r.headers['access-control-allow-origin'], isNull);
    });

    test('requêtes de navigateur refusées (Origin, text/plain)', () async {
      await startWith(_quiz());
      // A web page: Origin header, on any route (GHSA-cq26-3p98-r366).
      var r = await http.get(base.resolve(ClassProtocol.hello),
          headers: {'Origin': 'http://evil.example'});
      expect(r.statusCode, HttpStatus.forbidden);
      r = await http.post(base.resolve(ClassProtocol.join),
          headers: {
            'Origin': 'http://evil.example',
            'Content-Type': 'application/json'
          },
          body: '{}');
      expect(r.statusCode, HttpStatus.forbidden);
      // A "simple" cross-site POST (no preflight): text/plain is refused.
      r = await http.post(base.resolve(ClassProtocol.join),
          headers: {'Content-Type': 'text/plain'}, body: '{}');
      expect(r.statusCode, HttpStatus.unsupportedMediaType);
      expect(r.headers['access-control-allow-origin'], isNull);
    });

    test('épreuve fermée : plus de copie acceptée', () async {
      final s = await startWith(_quiz());
      final c = await joined(s, 'Zoé');
      await server.setState(ClassState.closed);
      await expectLater(
          c.submit('q1', {
            'a': [1]
          }),
          throwsA(isA<ClassroomException>()
              .having((e) => e.message, 'message', contains('ouverte'))));
      c.close();
    });

    test('réponses invalides refusées, port invalide refusé', () async {
      final s = await startWith(_quiz());
      await server.setState(ClassState.open);
      final c = await joined(s, 'Max');
      await expectLater(
          c.submit('q1', {
            'a': [7]
          }),
          throwsA(isA<ClassroomException>()));
      await expectLater(
          c.submit('autre', {}), throwsA(isA<ClassroomException>()));
      expect(server.session!.students.single.submitted, isFalse);
      c.close();
      expect(() => server.start(quiz: _quiz(), port: 80),
          throwsA(isA<ArgumentError>()));
    });

    test('bibliothèque de QCM persistante', () async {
      final store = ClassroomStore(dir);
      await store.saveQuizzes([_quiz()]);
      final back = await ClassroomStore(dir).loadQuizzes();
      expect(back.single.toJson(), _quiz().toJson());
      await store.saveConfig({'port': 5000});
      expect((await store.loadConfig())['port'], 5000);
    });
  });
}
