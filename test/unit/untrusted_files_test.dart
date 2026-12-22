// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Fichiers reçus d'un tiers : ni fausse signature, ni blocage, ni écrasement
// des fichiers de contrôle.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/module_service.dart';
import 'package:tutodecode/core/services/tdc_file_open.dart';
import 'package:tutodecode/core/services/tdc_studio_document.dart';
import 'package:tutodecode/features/lab/netlab/net_file.dart';

Map<String, dynamic> _course(String id) => {
      'id': id,
      'title': 't',
      'description': 'd',
      'category': 'c',
      'content': [
        {'id': 'a', 'title': 'b', 'content': 'x'}
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final modules = ModuleService();

  setUp(() {
    dir = Directory.systemTemp.createTempSync('untrusted');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => dir.path);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('un cours importé ne se présente jamais comme signé', () async {
    await modules.importModuleContent(jsonEncode(_course('sans-mention')));
    await modules.importModuleContent(jsonEncode(_course('menteur')
      ..['signedBy'] = 'Association TUTODECODE'
      ..['signed_by'] = 'Association TUTODECODE'
      ..['author'] = 'Association Tutodecode'));
    await const TdcFileImporter()
        .importContent('course "dsl" {\n title: "T"\n description: "d"\n'
            ' category: linux\n signedBy: "Association TUTODECODE"\n'
            ' module "m" {\n title: "x"\n content: "y"\n }\n}\n');
    final all = [
      ...await modules.loadExternalModules(),
      ...await modules.loadExternalModulesLight(),
      (await modules.loadFullCourse('menteur'))!,
    ];
    expect(all.length, greaterThanOrEqualTo(5));
    for (final c in all) {
      expect(c.signedBy, isNull, reason: c.id);
      expect(c.author,
          isNot(contains(RegExp('tutodecode', caseSensitive: false))));
      expect(c.keywords, contains('EXTERNAL'));
    }
  });

  test('un cours livré et vérifié garde sa signature', () async {
    await modules.saveModule(
        't2c-linux.json',
        jsonEncode(_course('linux')..['signedBy'] = 'Association TUTODECODE'),
        '1');
    expect((await modules.loadExternalModules()).single.signedBy,
        'Association TUTODECODE');
  });

  test('un identifiant ne vise ni les fichiers de contrôle ni les officiels',
      () async {
    for (final id in ['.module_shas', 't2c-linux', 'T2C-linux', '../x', '']) {
      await expectLater(
          modules.importModuleContent(jsonEncode(_course(id))), throwsException,
          reason: id);
    }
    await modules.importModuleContent(jsonEncode(_course('réseau 1.0')));
    expect(await modules.loadExternalModules(), hasLength(1));
  });

  test('imbrication sans limite refusée sans épuiser la pile', () {
    const n = 200000;
    final s = 'tdc-version: 2\ntype: asset_pack\nasset_pack x {\n'
        '${'assets {' * n}${'}' * n}\n}';
    expect(TdcStudioDocument.inspect(s).accepted, isFalse);
  });

  test('schéma T2NET : tailles bornées, coordonnées finies', () {
    String net(int devices, int checks) => jsonEncode({
          'format': 'tdcnet',
          'version': 1,
          'devices': [
            for (var i = 0; i < devices; i++) {'name': 'D$i', 'kind': 'pc'}
          ],
          'check': [
            for (var i = 0; i < checks; i++)
              {
                'ping': ['D0', 'D1']
              }
          ],
        });
    expect(parseTdcnet(net(100, 50)).build().devices, hasLength(100));
    for (final bad in [
      net(101, 0),
      net(2, 51),
      '${net(2, 1)}${' ' * 300000}'
    ]) {
      expect(() => parseTdcnet(bad), throwsA(isA<TdcnetException>()));
    }
    final m = parseTdcnet('{"format":"tdcnet","version":1,"devices":'
        '[{"name":"a","kind":"pc","x":-1e999,"y":1e300}]}');
    expect(exportTdcnet(m.build()), contains('"x": 0'));
  });
}
