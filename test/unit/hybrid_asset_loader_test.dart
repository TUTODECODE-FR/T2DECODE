import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
// Transitive test-only dependencies, as in tdc_module_import_test.dart.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:tutodecode/core/localization/hybrid_asset_loader.dart';

class FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  FakePathProviderPlatform(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const loader = HybridAssetLoader();

  test('charge le fichier groupé en.tdc pour la locale anglaise', () async {
    final result = await loader.load('assets/translations', const Locale('en'));

    expect(result['home']['sections']['tools_services'], 'Tools & Services');
  });

  test('renvoie le français pour la locale fr (comportement inchangé)',
      () async {
    final result = await loader.load('assets/translations', const Locale('fr'));

    expect(result['home']['sections']['tools_services'], 'Outils & Services');
  });

  group('fallback and override', () {
    late Directory tempDir;
    late PathProviderPlatform originalPlatform;

    setUp(() async {
      originalPlatform = PathProviderPlatform.instance;
      tempDir = await Directory.systemTemp.createTemp('tdc_loader_test');
      PathProviderPlatform.instance = FakePathProviderPlatform(tempDir.path);
    });

    tearDown(() async {
      PathProviderPlatform.instance = originalPlatform;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<void> writeOverride(
      String code,
      String content, {
      String ext = 'json',
    }) async {
      final file = File(
        p.join(tempDir.path, 'T2DECODE', 'translations', '$code.$ext'),
      );
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
    }

    test('falls back to French for a locale without a bundled file', () async {
      final result =
          await loader.load('assets/translations', const Locale('qu'));

      expect(result['home']['sections']['tools_services'], 'Outils & Services');
      expect(result['home']['title'], 'Accueil');
    });

    test('fills keys missing from a partial translation with French values',
        () async {
      await writeOverride(
        'qu',
        'translations "qu" {\n  menu {\n    home: "Wasi"\n  }\n}\n',
        ext: 'tdc',
      );

      final result =
          await loader.load('assets/translations', const Locale('qu'));

      // The partial file has no `home` object: it comes from fr.tdc.
      expect(result['home']['title'], 'Accueil');
      // It defines `menu.home`: that value wins.
      expect(result['menu']['home'], 'Wasi');
    });

    test('a bundled translation is complete (no French leak)', () async {
      final result =
          await loader.load('assets/translations', const Locale('es'));

      expect(result['menu']['home'], 'Inicio');
      expect(result['home']['title'], isNot('Accueil'));
    });

    test('a .tdc override is read and preferred over a .json one', () async {
      await writeOverride(
        'en',
        'tdc-version: 2\ntype: translations\n\n'
            'translations "en" {\n  home {\n    sections {\n'
            '      tools_services: "From TDC"\n    }\n  }\n}\n',
        ext: 'tdc',
      );
      await writeOverride(
        'en',
        '{"home": {"sections": {"tools_services": "From JSON"}}}',
      );

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'From TDC');
      expect(result['home']['sections']['courses'], 'IT Pathways');
    });

    test('malformed .tdc override is ignored without throwing', () async {
      await writeOverride('en', 'translations "en" { home {', ext: 'tdc');

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'Tools & Services');
    });

    test('Documents override wins and is deep-merged with the bundle',
        () async {
      await writeOverride(
        'en',
        '{"home": {"sections": {"tools_services": "Custom Tools"}}}',
      );

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'Custom Tools');
      // Sibling key in the same nested map keeps the bundled English value.
      expect(result['home']['sections']['courses'], 'IT Pathways');
    });

    test('malformed override is ignored without throwing', () async {
      await writeOverride('en', '{not json');

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'Tools & Services');
    });

    test('oversized override is ignored', () async {
      final pad = 'x' * (HybridAssetLoader.maxUserFileBytes + 1);
      await writeOverride(
        'en',
        'translations "en" { home { sections { tools_services: "Big" } } }\n'
            '# $pad',
        ext: 'tdc',
      );

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'Tools & Services');
    });

    test('deeply nested .tdc override is ignored without crashing', () async {
      await writeOverride(
        'en',
        'translations "en" { ${'a { ' * 5000}${'} ' * 5000}}',
        ext: 'tdc',
      );

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'Tools & Services');
    });

    test('top-level array override is ignored without throwing', () async {
      await writeOverride('en', '[1,2]');

      final result =
          await loader.load('assets/translations', const Locale('en'));

      expect(result['home']['sections']['tools_services'], 'Tools & Services');
    });
  });
}
