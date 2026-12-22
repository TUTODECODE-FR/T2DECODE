// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'classroom_models.dart';
import 'classroom_store.dart';
import 'session_crypto.dart';
import 'package:tutodecode/core/security/network_policy.dart';

/// Protocole du mode classe (v1).
abstract class ClassProtocol {
  static const app = 't2decode-classe';
  static const version = 1;
  static const defaultPort = 47801;
  static const discoveryPort = 47800;
  static const maxBodyBytes = 64 * 1024;
  static const hello = '/api/v1/hello';
  static const join = '/api/v1/join';
  static const quiz = '/api/v1/quiz';
  static const submit = '/api/v1/submit';

  static String requestLabel(String path) => 'POST $path';
  static String responseLabel(String path) => 'RESP $path';

  static bool validPort(int p) => p >= 1024 && p <= 65535;
}

enum ClassState { waiting, open, closed }

class ClassSession {
  final String id;
  final String code;
  final String className;
  final ClassQuiz quiz;
  final SessionCrypto crypto;
  final DateTime createdAt;
  ClassState state = ClassState.waiting;
  final Map<String, StudentRecord> _byToken = {};

  /// Nonces des requêtes déjà traitées : une requête captée sur le Wi-Fi ne
  /// peut pas être rejouée. Seul un porteur du code peut en ajouter.
  final Set<String> _seenNonces = {};

  ClassSession._(this.id, this.code, this.className, this.quiz, this.crypto,
      this.createdAt);

  List<StudentRecord> get students => _byToken.values.toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'className': className,
        'createdAt': createdAt.toIso8601String(),
        'state': state.name,
        'quiz': quiz.toJson(),
        'students': [for (final s in _byToken.values) s.toJson()],
      };
}

/// Serveur HTTP de l'enseignant (unique pour toute l'application).
///
/// Écoute sur le réseau local (les élèves doivent pouvoir le joindre), mais
/// toute requête autre que `hello` est chiffrée et authentifiée avec la clé
/// dérivée du code de session : sans le code affiché au tableau, rien n'est
/// lisible ni accepté. La note est recalculée ici à partir des réponses.
class ClassroomServer {
  final ClassroomStore store;
  final int discoveryPort;
  final bool broadcast;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _beacon;
  ClassSession? _session;
  final _changes = StreamController<void>.broadcast();
  final Map<String, _IpGuard> _guards = {};
  final Random _rng;

  ClassroomServer({
    required this.store,
    this.discoveryPort = ClassProtocol.discoveryPort,
    this.broadcast = true,
    Random? rng,
  }) : _rng = rng ?? Random.secure();

  Stream<void> get changes => _changes.stream;
  bool get running => _http != null;
  int? get port => _http?.port;
  ClassSession? get session => _session;

  /// Démarre une session pour [quiz]. [port] = 0 choisit un port libre.
  Future<ClassSession> start({
    required ClassQuiz quiz,
    String className = 'Classe',
    int port = ClassProtocol.defaultPort,
  }) async {
    final err = quiz.validate();
    if (err != null) throw ArgumentError(err);
    if (port != 0 && !ClassProtocol.validPort(port)) {
      throw ArgumentError('Port invalide (1024 à 65535)');
    }
    await stop();
    // Network settings (GHSA-hpf8-m9jq-89w4): Zero Network refuses the server.
    await NetworkPolicy.ensure(NetKind.local);
    final code = SessionCrypto.newCode(_rng);
    final sid = SessionCrypto.newSessionId(_rng);
    final crypto = await SessionCrypto.derive(code, sid);
    final s = ClassSession._(
        sid, code, className.trim(), quiz, crypto, DateTime.now());
    final http = await HttpServer.bind(InternetAddress.anyIPv4, port);
    http.idleTimeout = const Duration(seconds: 20);
    http.autoCompress = false;
    _http = http;
    _session = s;
    http.listen(_handle, onError: (_) {});
    NetworkPolicy.changes.addListener(_enforcePolicy);
    await _persist();
    if (broadcast) await _startBeacon();
    _changes.add(null);
    return s;
  }

  /// Stops the session as soon as a network setting forbids the server.
  Future<void> _enforcePolicy() async {
    if (_http == null) return;
    if (!(await NetworkPolicy.check(NetKind.local)).allowed) await stop();
  }

  Future<void> stop() async {
    NetworkPolicy.changes.removeListener(_enforcePolicy);
    _beacon?.cancel();
    _beacon = null;
    _udp?.close();
    _udp = null;
    final h = _http;
    _http = null;
    if (h != null) await h.close(force: true);
    if (_session != null) {
      await _persist();
      _session = null;
    }
    _guards.clear();
    _changes.add(null);
  }

  Future<void> setState(ClassState state) async {
    final s = _session;
    if (s == null) return;
    s.state = state;
    await _persist();
    _changes.add(null);
  }

  Future<void> dispose() async {
    await stop();
    await _changes.close();
  }

  Future<void> _persist() async {
    final s = _session;
    if (s != null) await store.saveSession(s.id, s.toJson());
  }

  // ─── Découverte (diffusion UDP sur le réseau local) ────────────────────
  Future<void> _startBeacon() async {
    try {
      await NetworkPolicy.ensure(NetKind.local);
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      udp.broadcastEnabled = true;
      _udp = udp;
      void send() {
        final s = _session;
        final p = port;
        if (s == null || p == null) return;
        try {
          udp.send(
            utf8.encode(jsonEncode({
              't2d': ClassProtocol.app,
              'v': ClassProtocol.version,
              'name': s.className,
              'quiz': s.quiz.title,
              'port': p,
              'sid': s.id,
            })),
            InternetAddress('255.255.255.255'),
            discoveryPort,
          );
        } catch (_) {
          // Réseau sans diffusion : la saisie manuelle de l'adresse reste possible.
        }
      }

      send();
      _beacon = Timer.periodic(const Duration(seconds: 2), (_) => send());
    } catch (_) {
      // Idem : pas de découverte automatique, l'adresse est affichée.
    }
  }

  // ─── HTTP ──────────────────────────────────────────────────────────────
  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.persistentConnection = false;
    res.headers
      ..set('Cache-Control', 'no-store')
      ..set('X-Content-Type-Options', 'nosniff')
      ..contentType = ContentType.json;
    final ip = req.connectionInfo?.remoteAddress.address ?? '?';
    try {
      await _route(req, ip).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      _reply(res, HttpStatus.requestTimeout, {'error': 'délai dépassé'});
    } catch (_) {
      _reply(res, HttpStatus.badRequest, {'error': 'requête invalide'});
    }
    try {
      await res.close();
    } catch (_) {}
  }

  void _reply(HttpResponse res, int status, Map<String, dynamic> body) {
    try {
      res.statusCode = status;
      res.write(jsonEncode(body));
    } catch (_) {
      // En-têtes déjà envoyés : rien de plus à faire.
    }
  }

  Future<void> _route(HttpRequest req, String ip) async {
    final res = req.response;
    final s = _session;
    if (s == null) {
      return _reply(res, HttpStatus.serviceUnavailable, {'error': 'fermé'});
    }
    // GHSA-cq26-3p98-r366: the pupils' app is not a browser. A request with
    // an Origin header comes from a web page (CSRF, DNS rebinding): refused.
    if (req.headers.value('origin') != null) {
      return _reply(res, HttpStatus.forbidden, {'error': 'origine refusée'});
    }
    // Offline mode: only loopback / local-network pupils.
    final peer =
        await NetworkPolicy.checkPeer(req.connectionInfo?.remoteAddress);
    if (!peer.allowed) {
      return _reply(res, HttpStatus.forbidden, {'error': peer.message});
    }
    final guard = _guards.putIfAbsent(ip, () => _IpGuard());
    if (_guards.length > 2000) _guards.clear();
    if (!guard.allow()) {
      return _reply(res, HttpStatus.tooManyRequests, {'error': 'trop vite'});
    }
    final path = req.uri.path;
    if (req.method == 'GET' && path == ClassProtocol.hello) {
      return _reply(res, HttpStatus.ok, {
        'app': ClassProtocol.app,
        'v': ClassProtocol.version,
        'sid': s.id,
        'name': s.className,
      });
    }
    const posts = {
      ClassProtocol.join,
      ClassProtocol.quiz,
      ClassProtocol.submit,
    };
    if (!posts.contains(path)) {
      return _reply(res, HttpStatus.notFound, {'error': 'inconnu'});
    }
    if (req.method != 'POST') {
      return _reply(res, HttpStatus.methodNotAllowed, {'error': 'méthode'});
    }
    // Only JSON: no "simple" cross-site form or text/plain POST.
    if (req.headers.contentType?.mimeType != ContentType.json.mimeType) {
      return _reply(res, HttpStatus.unsupportedMediaType, {'error': 'type'});
    }
    final body = await _readBody(req);
    if (body == null) {
      return _reply(
          res, HttpStatus.requestEntityTooLarge, {'error': 'trop volumineux'});
    }
    final Object? envelope;
    try {
      envelope = jsonDecode(utf8.decode(body));
    } catch (_) {
      return _reply(res, HttpStatus.badRequest, {'error': 'JSON invalide'});
    }
    final Map<String, dynamic> payload;
    try {
      payload = await s.crypto.open(envelope, ClassProtocol.requestLabel(path));
    } on SessionCryptoException {
      guard.failure();
      return _reply(res, HttpStatus.unauthorized, {'error': 'code invalide'});
    }
    final bind = SessionCrypto.nonceOf(envelope as Map);
    // base64 canonique : la même suite d'octets donne toujours la même clé
    if (!s._seenNonces.add(base64.encode(bind))) {
      return _reply(res, HttpStatus.conflict, {'error': 'rejeu'});
    }
    final r = await _dispatch(s, path, payload, ip);
    final status = r.status;
    final out = r.body;
    if (!identical(_session, s)) {
      return _reply(res, HttpStatus.serviceUnavailable, {'error': 'fermé'});
    }
    final sealed =
        await s.crypto.seal(out, ClassProtocol.responseLabel(path), bind: bind);
    _reply(res, status, sealed);
  }

  Future<Uint8List?> _readBody(HttpRequest req) async {
    if (req.contentLength > ClassProtocol.maxBodyBytes) return null;
    final b = BytesBuilder(copy: false);
    await for (final chunk in req) {
      if (b.length + chunk.length > ClassProtocol.maxBodyBytes) return null;
      b.add(chunk);
    }
    return b.takeBytes();
  }

  Future<_Reply> _dispatch(
      ClassSession s, String path, Map<String, dynamic> p, String ip) async {
    switch (path) {
      case ClassProtocol.join:
        return _join(s, p, ip);
      case ClassProtocol.quiz:
        final st = s._byToken[p['token']];
        if (st == null) return _Reply(HttpStatus.forbidden, _err('inconnu'));
        return _Reply(HttpStatus.ok, _quizView(s, st));
      default:
        return _submit(s, p);
    }
  }

  Map<String, dynamic> _err(String e) => {'error': e};

  Future<_Reply> _join(
      ClassSession s, Map<String, dynamic> p, String ip) async {
    final name = cleanStudentName(p['name']);
    if (name == null) {
      return _Reply(HttpStatus.badRequest, _err('nom invalide'));
    }
    if (s._byToken.length >= ClassLimits.maxStudents) {
      return _Reply(HttpStatus.forbidden, _err('classe complète'));
    }
    final taken = s._byToken.values.map((e) => e.name).toSet();
    var unique = name;
    for (var i = 2; taken.contains(unique); i++) {
      unique = '$name ($i)';
    }
    final token = _randomToken(32);
    final record = StudentRecord(
      id: _randomToken(6),
      name: unique,
      ip: ip,
      joinedAt: DateTime.now(),
    );
    s._byToken[token] = record;
    await _persist();
    _changes.add(null);
    return _Reply(HttpStatus.ok, {'token': token, 'name': unique});
  }

  Map<String, dynamic> _quizView(ClassSession s, StudentRecord st) => {
        'state': s.state.name,
        'submitted': st.submitted,
        if (s.state != ClassState.waiting) 'quiz': s.quiz.toStudentJson(),
        if (st.submitted && s.quiz.revealScore && st.score != null) ...{
          'points': st.score!.points,
          'total': st.score!.total,
        },
      };

  Future<_Reply> _submit(ClassSession s, Map<String, dynamic> p) async {
    final st = s._byToken[p['token']];
    if (st == null) return _Reply(HttpStatus.forbidden, _err('inconnu'));
    if (s.state != ClassState.open) {
      return _Reply(HttpStatus.forbidden, _err('épreuve fermée'));
    }
    if (st.submitted) return _Reply(HttpStatus.conflict, _err('déjà envoyée'));
    if (p['quizId'] != s.quiz.id) {
      return _Reply(HttpStatus.badRequest, _err('mauvais QCM'));
    }
    final answers = parseAnswers(s.quiz, p['answers']);
    if (answers == null) {
      return _Reply(HttpStatus.badRequest, _err('réponses invalides'));
    }
    st
      ..answers = answers
      ..score = scoreAnswers(s.quiz, answers)
      ..submittedAt = DateTime.now();
    await _persist();
    _changes.add(null);
    return _Reply(HttpStatus.ok, _quizView(s, st));
  }

  String _randomToken(int bytes) => base64Url
      .encode(List.generate(bytes, (_) => _rng.nextInt(256)))
      .replaceAll('=', '');
}

/// Limite de débit par adresse : 40 requêtes par fenêtre de 10 s, et blocage
/// d'une minute après 10 messages non déchiffrables.
class _IpGuard {
  DateTime _windowStart = DateTime.now();
  int _count = 0;
  int _failures = 0;
  DateTime? _blockedUntil;

  bool allow() {
    final now = DateTime.now();
    if (_blockedUntil != null && now.isBefore(_blockedUntil!)) return false;
    if (now.difference(_windowStart) > const Duration(seconds: 10)) {
      _windowStart = now;
      _count = 0;
    }
    return ++_count <= 40;
  }

  void failure() {
    if (++_failures >= 10) {
      _failures = 0;
      _blockedUntil = DateTime.now().add(const Duration(minutes: 1));
    }
  }
}

class _Reply {
  final int status;
  final Map<String, dynamic> body;
  const _Reply(this.status, this.body);
}
