// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// Feature: marketplace — Data layer
// Catalogue communautaire de cours .tdc servi par cours.t2c, joint UNIQUEMENT
// via le proxy local de T2C Phantom. Sans Phantom, aucune requête ne sort :
// le client n'a pas de repli direct (pas de DNS, pas de clearnet).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:tutodecode/core/security/network_policy.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';

/// Site .t2c du catalogue (résolu uniquement par le proxy Phantom local).
const String marketplaceHost = 'http://cours.t2c';
const String marketplaceIndexPath = '/communaute/index.json';

class MarketplaceException implements Exception {
  final String message;
  const MarketplaceException(this.message);
  @override
  String toString() => message;
}

class MarketplaceEntry {
  final String id;
  final String title;
  final String description;
  final String author;
  final String level;
  final String category;
  final bool official;
  final String sha256;
  final int size;
  final String file;

  const MarketplaceEntry({
    required this.id,
    required this.title,
    required this.description,
    required this.author,
    required this.level,
    required this.category,
    required this.official,
    required this.sha256,
    required this.size,
    required this.file,
  });

  static final _safeFile =
      RegExp(r'^[A-Za-z0-9_\-]+(/[A-Za-z0-9_\-.]+)*\.tdc$');
  static final _hex64 = RegExp(r'^[0-9a-f]{64}$');

  /// Entrée inexploitable ou dangereuse (chemin, hash, taille) : `null`.
  static MarketplaceEntry? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    String s(String k) => raw[k] is String ? (raw[k] as String).trim() : '';
    final file = s('file');
    final hash = s('sha256').toLowerCase();
    final size = raw['size'];
    if (s('id').isEmpty || s('title').isEmpty) return null;
    if (!_safeFile.hasMatch(file) || file.contains('..')) return null;
    if (!_hex64.hasMatch(hash)) return null;
    if (size is! int || size <= 0 || size > MarketplaceService.maxTdcBytes) {
      return null;
    }
    return MarketplaceEntry(
      id: s('id'),
      title: s('title'),
      description: s('description'),
      author: s('author').isEmpty ? 'Communauté' : s('author'),
      level: s('level'),
      category: s('category'),
      // Le catalogue n'est pas authentifié : son champ « official » est ignoré,
      // aucun badge officiel n'est jamais accordé d'après lui.
      official: false,
      sha256: hash,
      size: size,
      file: file,
    );
  }
}

class MarketplaceService {
  static const int defaultProxyPort = 8080;
  static const int maxTdcBytes = 5 * 1024 * 1024;
  static const int maxIndexBytes = 1024 * 1024;
  static const int maxEntries = 500;
  static const Duration timeout = Duration(seconds: 20);

  final int proxyPort;
  MarketplaceService({this.proxyPort = defaultProxyPort});

  HttpClient _client() {
    final c = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'T2DECODE';
    // Proxy Phantom obligatoire, jamais « DIRECT » : sans Phantom, échec local.
    c.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
    return c;
  }

  Future<List<int>> _get(String path, int maxBytes) async {
    // Même règle que les cours officiels (PhantomCoursesService) : zéro réseau
    // et hors-ligne bloquent toute requête.
    try {
      await NetworkPolicy.ensure(NetKind.internet);
    } on NetworkBlockedException catch (e) {
      throw MarketplaceException(e.toString());
    }
    final client = _client();
    try {
      final req = await client
          .getUrl(Uri.parse('$marketplaceHost$path'))
          .timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        throw MarketplaceException(
            'cours.t2c a répondu ${res.statusCode} pour $path');
      }
      if (res.contentLength > maxBytes) {
        throw const MarketplaceException('Fichier trop volumineux');
      }
      final out = <int>[];
      await for (final chunk in res.timeout(timeout)) {
        out.addAll(chunk);
        if (out.length > maxBytes) {
          throw const MarketplaceException('Fichier trop volumineux');
        }
      }
      return out;
    } on SocketException {
      throw const MarketplaceException(
          'T2C Phantom injoignable : lance T2C Phantom puis réessaie.');
    } on TimeoutException {
      throw const MarketplaceException('Délai dépassé en joignant cours.t2c');
    } on HttpException catch (e) {
      throw MarketplaceException('Erreur réseau Phantom : ${e.message}');
    } finally {
      client.close(force: true);
    }
  }

  /// Catalogue : entrées invalides ignorées, index illisible = exception claire.
  Future<List<MarketplaceEntry>> fetchIndex() async {
    final bytes = await _get(marketplaceIndexPath, maxIndexBytes);
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const MarketplaceException('Catalogue cours.t2c illisible');
    }
    final raw = decoded is Map ? decoded['courses'] : null;
    if (raw is! List) {
      throw const MarketplaceException('Catalogue cours.t2c illisible');
    }
    return raw
        .take(maxEntries)
        .map(MarketplaceEntry.tryFromMap)
        .whereType<MarketplaceEntry>()
        .toList();
  }

  /// Id du cours intégré que [tdc] écraserait, sinon `null`. Un cours de la
  /// marketplace (non signé) ne doit jamais remplacer un cours livré avec
  /// l'application : [loaded] est la liste courante des cours.
  static String? builtinCollision(String tdc, Iterable<Course> loaded) {
    final data = TdcDslParser.parse(tdc);
    final id = '${data['id']}';
    for (final c in loaded) {
      if (c.id == id && !c.keywords.contains('EXTERNAL')) return id;
    }
    return null;
  }

  /// Télécharge le .tdc et vérifie empreinte + format avant tout import.
  Future<String> download(MarketplaceEntry entry) async {
    final bytes = await _get('/${entry.file}', maxTdcBytes);
    if (sha256.convert(bytes).toString() != entry.sha256) {
      throw const MarketplaceException(
          'Empreinte SHA-256 différente du catalogue : fichier refusé.');
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    if (!TdcDslParser.isTdcDsl(text)) {
      throw const MarketplaceException("Ce fichier n'est pas un cours .tdc");
    }
    return text;
  }
}
