// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show SimpleKeyPair;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as http;

import 'package:tutodecode/core/security/network_policy.dart';

import 'classroom_server.dart';
import 'session_crypto.dart';

/// Question telle que vue par l'élève (sans corrigé).
class StudentQuestion {
  final String id;
  final String text;
  final List<String> choices;
  final bool multiple;
  final int points;

  const StudentQuestion(
    this.id,
    this.text,
    this.choices,
    this.multiple,
    this.points,
  );

  factory StudentQuestion.fromJson(Map m) => StudentQuestion(
        m['id'] as String,
        m['text'] as String,
        (m['choices'] as List).cast<String>(),
        m['multiple'] == true,
        (m['points'] as int?) ?? 1,
      );
}

class StudentQuiz {
  final String id;
  final String title;
  final List<StudentQuestion> questions;
  const StudentQuiz(this.id, this.title, this.questions);

  factory StudentQuiz.fromJson(Map m) =>
      StudentQuiz(m['id'] as String, m['title'] as String, [
        for (final q in m['questions'] as List)
          StudentQuestion.fromJson(q as Map),
      ]);
}

/// État renvoyé par l'enseignant.
class StudentView {
  final ClassState state;
  final bool submitted;
  final StudentQuiz? quiz;
  final int? points;
  final int? total;
  const StudentView(
    this.state,
    this.submitted,
    this.quiz,
    this.points,
    this.total,
  );

  factory StudentView.fromJson(Map<String, dynamic> m) => StudentView(
        ClassState.values.firstWhere(
          (s) => s.name == m['state'],
          orElse: () => ClassState.closed,
        ),
        m['submitted'] == true,
        m['quiz'] is Map ? StudentQuiz.fromJson(m['quiz'] as Map) : null,
        m['points'] as int?,
        m['total'] as int?,
      );
}

class ClassroomException implements Exception {
  final String message;
  const ClassroomException(this.message);
  @override
  String toString() => message;
}

/// Client élève : rejoint la session, récupère le QCM, envoie les réponses.
class ClassroomClient {
  final Uri base;
  http.Client? _http;
  List<InternetAddress> _addrs = const [];
  SessionCrypto? _crypto;
  SessionCrypto? _group;
  List<int>? _serverKey;
  String? _tid;
  String? _token;
  String? name;

  ClassroomClient(this.base, {http.Client? client}) : _http = client;

  bool get joined => _token != null;

  /// Analyse une adresse saisie : « 192.168.1.10 », « 192.168.1.10:5000 »,
  /// « [fe80::1]:5000 », « prof.local ». Port par défaut si absent.
  static Uri? parseAddress(
    String input, {
    int defaultPort = ClassProtocol.defaultPort,
  }) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) {
      // IPv6 nue (plusieurs « : » sans crochets) : on ajoute les crochets.
      if (':'.allMatches(s).length > 1 && !s.startsWith('[')) s = '[$s]';
      s = 'http://$s';
    }
    final u = Uri.tryParse(s);
    if (u == null || u.host.isEmpty || u.scheme != 'http') return null;
    // Uri masque le port 80 explicite (port par défaut de http) : on relit
    // le port écrit dans la saisie.
    final explicit = RegExp(
      r'^http://(?:\[[^\]]*\]|[^/:?#]+):(\d+)',
    ).firstMatch(s);
    final port =
        explicit != null ? (int.tryParse(explicit[1]!) ?? -1) : defaultPort;
    if (!ClassProtocol.validPort(port)) return null;
    return Uri(scheme: 'http', host: u.host, port: port);
  }

  /// [code] : code complet affiché au tableau (code + empreinte de
  /// l'enseignant, 20 caractères). L'empreinte authentifie le poste
  /// enseignant : un autre poste, même s'il connaît le code, est refusé (F3).
  Future<void> connect(String code) async {
    final full = SessionCrypto.normalizeFullCode(code);
    if (full == null) {
      throw const ClassroomException(
        'Code de session invalide (20 caractères, ex. ABCD-EFGH-JKMN-PQRS-TVWX).',
      );
    }
    final norm = full.substring(0, SessionCrypto.codeLength);
    final fp = full.substring(SessionCrypto.codeLength);
    final r = await _request('GET', ClassProtocol.hello);
    final Object? m;
    try {
      m = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw const ClassroomException('Réponse inattendue de l’enseignant.');
    }
    if (m is! Map || m['app'] != ClassProtocol.app || m['sid'] is! String) {
      throw const ClassroomException(
        'Cette adresse n’est pas un poste enseignant T2DECODE.',
      );
    }
    if (m['v'] != ClassProtocol.version) {
      throw const ClassroomException(
        'Versions différentes : mettez T2DECODE à jour des deux côtés.',
      );
    }
    final List<int> pk;
    try {
      pk = base64.decode(m['pk'] as String);
    } catch (_) {
      throw const ClassroomException('Réponse inattendue de l’enseignant.');
    }
    if (pk.length != 32 || await SessionCrypto.fingerprint(pk) != fp) {
      throw const ClassroomException(
        'Ce poste n’est pas celui du tableau (empreinte différente) : '
        'vérifiez l’adresse et le code complet.',
      );
    }
    _serverKey = pk;
    _group = await SessionCrypto.derive(norm, m['sid'] as String);
    _crypto = _group;
    _tid = null;
  }

  Future<String> join(String studentName) async {
    final group = _group;
    final serverKey = _serverKey;
    if (group == null || serverKey == null) {
      throw const ClassroomException('Pas connecté.');
    }
    // Clé éphémère de l'élève : après l'admission, tout est scellé avec une
    // clé que seuls l'élève et l'enseignant connaissent (F2, F4).
    _crypto = group;
    _tid = null;
    final SimpleKeyPair kp = await SessionCrypto.newKeyPair();
    final pub = await SessionCrypto.publicBytes(kp);
    final r = await _post(ClassProtocol.join, {
      'name': studentName,
      'ck': base64.encode(pub),
    });
    final tid = r['tid'];
    if (r['token'] is! String || tid is! String || r['name'] is! String) {
      throw const ClassroomException('Réponse invalide de l’enseignant.');
    }
    try {
      _crypto = await SessionCrypto.deriveStudent(
        sessionId: group.sessionId,
        mine: kp,
        peerPublic: serverKey,
        clientPublic: pub,
        serverPublic: serverKey,
      );
    } on SessionCryptoException {
      throw const ClassroomException('Réponse invalide de l’enseignant.');
    }
    _tid = tid;
    _token = r['token'] as String;
    name = r['name'] as String;
    return name!;
  }

  Future<StudentView> fetch() async =>
      StudentView.fromJson(await _post(ClassProtocol.quiz, {'token': _token}));

  Future<StudentView> submit(
    String quizId,
    Map<String, List<int>> answers,
  ) async {
    return StudentView.fromJson(
      await _post(ClassProtocol.submit, {
        'token': _token,
        'quizId': quizId,
        'answers': answers,
      }),
    );
  }

  void close() => _http?.close();

  /// Network settings (GHSA-hpf8-m9jq-89w4): Zero Network sends nothing,
  /// Offline mode reaches only a teacher on loopback or the local network.
  /// Requests go to the checked addresses ([_addrs]), so a name is not
  /// looked up a second time.
  Future<void> _allowed() async {
    try {
      _addrs = await NetworkPolicy.resolve(base.host);
      // created only once the policy allows it
      _http ??= http.IOClient(NetworkPolicy.httpClient(() => _addrs));
    } on NetworkBlockedException catch (e) {
      throw ClassroomException(e.decision.message);
    } on SocketException {
      throw const ClassroomException(
        'Poste enseignant injoignable (même réseau ? adresse et port ?).',
      );
    }
  }

  /// Sends a [method] request for [path] to the teacher's machine, with [body]
  /// as JSON if given. Redirects are not followed: a 3xx answer is an error.
  Future<http.Response> _request(
    String method,
    String path, {
    String? body,
  }) async {
    await _allowed();
    final req = http.Request(method, base.resolve(path))
      ..followRedirects = false;
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = body;
    }
    final r = await _send(
      () async => http.Response.fromStream(await _http!.send(req)),
    );
    if (r.statusCode >= 300 && r.statusCode < 400) {
      throw const ClassroomException('Réponse inattendue de l’enseignant.');
    }
    return r;
  }

  Future<http.Response> _send(Future<http.Response> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw const ClassroomException('L’enseignant ne répond pas.');
    } on SocketException {
      throw const ClassroomException(
        'Poste enseignant injoignable (même réseau ? adresse et port ?).',
      );
    } on http.ClientException {
      throw const ClassroomException('Connexion interrompue.');
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final c = _crypto;
    if (c == null) throw const ClassroomException('Pas connecté.');
    final env = await c.seal(
      payload,
      ClassProtocol.requestLabel(path),
      tid: _tid,
    );
    final r = await _request('POST', path, body: jsonEncode(env));
    if (r.bodyBytes.length > 2 * 1024 * 1024) {
      throw const ClassroomException('Réponse trop volumineuse.');
    }
    switch (r.statusCode) {
      case HttpStatus.unauthorized:
        throw const ClassroomException('Code de session incorrect.');
      case HttpStatus.tooManyRequests:
        throw const ClassroomException('Trop d’essais : patientez une minute.');
      case HttpStatus.serviceUnavailable:
        throw const ClassroomException('La session est terminée.');
    }
    Map<String, dynamic> out;
    try {
      out = await c.open(
        jsonDecode(utf8.decode(r.bodyBytes)),
        ClassProtocol.responseLabel(path),
        bind: SessionCrypto.nonceOf(env),
      );
    } catch (_) {
      throw ClassroomException('Réponse invalide (HTTP ${r.statusCode}).');
    }
    final err = out['error'];
    if (err is String) throw ClassroomException(_frenchError(err));
    return out;
  }

  static String _frenchError(String e) {
    const m = {
      'nom invalide': 'Nom invalide (1 à 60 caractères).',
      'classe complète': 'La classe est complète.',
      'trop d’inscriptions':
          'Trop d’inscriptions depuis ce poste : demandez à l’enseignant.',
      'clé invalide': 'Échange de clés refusé : rejoignez à nouveau.',
      'inconnu': 'Session inconnue : rejoignez à nouveau.',
      'épreuve fermée': 'L’épreuve n’est pas ouverte.',
      'déjà envoyée': 'Votre copie a déjà été envoyée.',
      'mauvais QCM': 'Le QCM a changé : rechargez.',
      'réponses invalides': 'Réponses invalides.',
    };
    return m[e] ?? e;
  }
}

/// Poste enseignant annoncé sur le réseau local.
class DiscoveredTeacher {
  final String host;
  final int port;
  final String name;
  final String quiz;
  DateTime lastSeen;
  DiscoveredTeacher(this.host, this.port, this.name, this.quiz, this.lastSeen);

  String get address => host.contains(':') ? '[$host]:$port' : '$host:$port';
}

/// Écoute les annonces UDP des postes enseignants.
class TeacherDiscovery {
  final int port;
  RawDatagramSocket? _sock;
  Timer? _prune;
  final Map<String, DiscoveredTeacher> _found = {};
  bool _internetAllowed = true;
  final _changes = StreamController<List<DiscoveredTeacher>>.broadcast();

  /// Annonces tolérées par source et par période de 3 s (F26).
  static const maxPerSourceRate = 20;
  static const maxPerHost = 3;
  static const maxEntries = 50;
  final Map<String, int> _rate = {};

  TeacherDiscovery({this.port = ClassProtocol.discoveryPort});

  Stream<List<DiscoveredTeacher>> get changes => _changes.stream;
  List<DiscoveredTeacher> get teachers => _found.values.toList();

  /// Renvoie false si l'écoute est impossible (port pris, plateforme).
  Future<bool> start() async {
    if (_sock != null) return true;
    if (!(await NetworkPolicy.check(NetKind.local)).allowed) return false;
    _internetAllowed = (await NetworkPolicy.check(NetKind.internet)).allowed;
    try {
      final s = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      _sock = s;
      s.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final d = s.receive();
        if (d != null) _onDatagram(d);
      });
      NetworkPolicy.changes.addListener(_enforcePolicy);
      _prune = Timer.periodic(const Duration(seconds: 3), (_) {
        _rate.clear();
        final limit = DateTime.now().subtract(const Duration(seconds: 10));
        final before = _found.length;
        _found.removeWhere((_, t) => t.lastSeen.isBefore(limit));
        if (_found.length != before) _emit();
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Zero Network / offline settings apply to a socket that is already open
  /// (F39): listening stops as soon as the local network is forbidden.
  Future<void> _enforcePolicy() async {
    if (_sock == null) return;
    if (!(await NetworkPolicy.check(NetKind.local)).allowed) {
      stop();
      _emit();
      return;
    }
    _internetAllowed = (await NetworkPolicy.check(NetKind.internet)).allowed;
  }

  void _onDatagram(Datagram d) {
    if (d.data.length > 2048) return;
    // Limite de débit par source, avant tout décodage.
    final src = d.address.address;
    final n = _rate[src] ?? 0;
    if (n >= maxPerSourceRate || (n == 0 && _rate.length >= 512)) return;
    _rate[src] = n + 1;
    try {
      final m = jsonDecode(utf8.decode(d.data));
      if (m is! Map ||
          m['t2d'] != ClassProtocol.app ||
          m['v'] != ClassProtocol.version) {
        return;
      }
      final p = m['port'];
      if (p is! int || !ClassProtocol.validPort(p)) return;
      String clip(Object? v) {
        final s = v is String ? v : '';
        return s.length > 80 ? s.substring(0, 80) : s;
      }

      // Offline mode: announces from public addresses are ignored.
      if (!_internetAllowed &&
          NetworkPolicy.kindForAddress(d.address) != NetKind.local) {
        return;
      }
      final host = d.address.address;
      final key = '$host:$p';
      final existing = _found[key];
      if (existing != null) {
        existing.lastSeen = DateTime.now();
        return;
      }
      // Un même hôte ne remplit pas la liste : au plus [maxPerHost] entrées.
      if (_found.values.where((t) => t.host == host).length >= maxPerHost) {
        return;
      }
      if (_found.length >= maxEntries) {
        // Pleine : on évince l'entrée la plus ancienne de l'hôte qui en
        // occupe le plus, au lieu de refuser la nouvelle annonce.
        final perHost = <String, int>{};
        for (final t in _found.values) {
          perHost[t.host] = (perHost[t.host] ?? 0) + 1;
        }
        final biggest = perHost.entries.reduce(
          (a, b) => b.value > a.value ? b : a,
        );
        if (biggest.value <= 1) return;
        final victim =
            _found.entries.where((e) => e.value.host == biggest.key).reduce(
                  (a, b) => b.value.lastSeen.isBefore(a.value.lastSeen) ? b : a,
                );
        _found.remove(victim.key);
      }
      _found[key] = DiscoveredTeacher(
        host,
        p,
        clip(m['name']),
        clip(m['quiz']),
        DateTime.now(),
      );
      _emit();
    } catch (_) {
      // Annonce malformée : ignorée.
    }
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(teachers);
  }

  void stop() {
    NetworkPolicy.changes.removeListener(_enforcePolicy);
    _rate.clear();
    _prune?.cancel();
    _sock?.close();
    _sock = null;
    _found.clear();
  }

  void dispose() {
    stop();
    _changes.close();
  }
}
