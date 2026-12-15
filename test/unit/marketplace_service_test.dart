// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/features/marketplace/marketplace_service.dart';

const _tdc = 'course "demo" {\n  title: "Démo"\n}\n';

Map<String, dynamic> _entry(
        {String? hash, String file = 'communaute/demo.tdc', int? size}) =>
    {
      'id': 'demo',
      'title': 'Démo',
      'author': 'Alice',
      'official': false,
      'sha256': hash ?? sha256.convert(utf8.encode(_tdc)).toString(),
      'size': size ?? utf8.encode(_tdc).length,
      'file': file,
    };

/// Faux proxy T2C Phantom : sert cours.t2c depuis une table chemin -> corps.
Future<HttpServer> _fakePhantom(
    Map<String, Object> routes, List<String> hosts) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    hosts.add(req.headers.host ?? '');
    final body = routes[req.uri.path];
    if (body == null) {
      req.response.statusCode = 404;
    } else {
      req.response.add(body is String ? utf8.encode(body) : body as List<int>);
    }
    await req.response.close();
  });
  return server;
}

void main() {
  late HttpServer server;
  late List<String> hosts;
  late Map<String, Object> routes;
  MarketplaceService svc() => MarketplaceService(proxyPort: server.port);

  TestWidgetsFlutterBinding.ensureInitialized();
  // La liaison de test bloque le réseau (réponses 400) : ici on parle à un
  // vrai faux-proxy local sur 127.0.0.1, on rétablit donc le client normal.
  HttpOverrides.global = null;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    hosts = [];
    routes = {};
    server = await _fakePhantom(routes, hosts);
  });
  tearDown(() => server.close(force: true));

  test('catalogue lu via le proxy, entrées dangereuses écartées', () async {
    routes['/communaute/index.json'] = jsonEncode({
      'courses': [
        _entry(),
        _entry(file: '../../etc/passwd.tdc'),
        _entry(file: '/abs/x.tdc'),
        _entry(hash: 'pas-un-hash'),
        _entry(size: 999999999),
        'pas un objet',
      ],
    });
    final list = await svc().fetchIndex();
    expect(list.map((e) => e.id), ['demo']);
    expect(hosts.single, 'cours.t2c');
  });

  test('téléchargement vérifié par SHA-256', () async {
    routes['/communaute/demo.tdc'] = _tdc;
    final ok = MarketplaceEntry.tryFromMap(_entry())!;
    expect(await svc().download(ok), _tdc);

    final bad = MarketplaceEntry.tryFromMap(_entry(hash: 'a' * 64))!;
    expect(() => svc().download(bad), throwsA(isA<MarketplaceException>()));
  });

  test('fichier non .tdc refusé même avec le bon hash', () async {
    const html = '<html>pas un cours</html>';
    routes['/communaute/demo.tdc'] = html;
    final e = MarketplaceEntry.tryFromMap(_entry(
        hash: sha256.convert(utf8.encode(html)).toString(),
        size: html.length))!;
    expect(() => svc().download(e), throwsA(isA<MarketplaceException>()));
  });

  test('réponse plus grosse que la limite coupée', () async {
    routes['/communaute/index.json'] =
        List<int>.filled(MarketplaceService.maxIndexBytes + 10, 32);
    expect(() => svc().fetchIndex(), throwsA(isA<MarketplaceException>()));
  });

  test('catalogue illisible ou absent : erreur claire', () async {
    routes['/communaute/index.json'] = '{pas du json';
    expect(() => svc().fetchIndex(), throwsA(isA<MarketplaceException>()));
    routes.remove('/communaute/index.json');
    expect(() => svc().fetchIndex(), throwsA(isA<MarketplaceException>()));
  });

  test('mode hors-ligne : aucune requête envoyée', () async {
    SharedPreferences.setMockInitialValues({'offline_mode': true});
    routes['/communaute/index.json'] = '{"courses": []}';
    await expectLater(svc().fetchIndex(), throwsA(isA<MarketplaceException>()));
    expect(hosts, isEmpty);
  });

  test('Phantom absent : échec local, aucun repli direct', () async {
    final port = server.port;
    await server.close(force: true);
    final svcDown = MarketplaceService(proxyPort: port);
    await expectLater(
      svcDown.fetchIndex(),
      throwsA(isA<MarketplaceException>()
          .having((e) => e.message, 'message', contains('Phantom'))),
    );
    server = await _fakePhantom(routes, hosts);
  });
}
