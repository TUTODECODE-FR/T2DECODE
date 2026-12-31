// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>

// The tool catalog, the toolbox and the safe tools screens follow the active
// locale. English expectations come from assets/translations/en.tdc, so that
// wording changes do not break the test; French expectations are today's
// French text, verbatim.

import 'dart:io';

// Localization/Translations are not exported publicly (see CODING_STANDARDS §4).
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// Transitive test dependencies, as in test/unit/tdc_module_import_test.dart.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/lab/lab_catalog.dart';
import 'package:tutodecode/features/tools/screens/safe_tools_screen_io.dart'
    as io;
import 'package:tutodecode/features/tools/screens/safe_tools_screen_web.dart'
    as web;
import 'package:tutodecode/features/tools/screens/toolbox_screen.dart';
import 'package:tutodecode/features/tools/tool_catalog.dart';

const _dir = 'assets/translations';
const _sources = [
  'lib/features/tools/tool_catalog.dart',
  'lib/features/tools/screens/toolbox_screen.dart',
  'lib/features/tools/screens/safe_tools_screen_io.dart',
  'lib/features/tools/screens/safe_tools_screen_web.dart',
];

Map<String, dynamic> _load(String lang) =>
    TdcDslParser.parseTranslations(File('$_dir/$lang.tdc').readAsStringSync());

/// Same layering as HybridAssetLoader: `fr` first, `<lang>` merged over it.
Map<String, dynamic> _merge(Map<String, dynamic> base, Map<String, dynamic> o) {
  final out = Map<String, dynamic>.from(base);
  o.forEach((k, v) {
    final b = out[k];
    out[k] = (b is Map<String, dynamic> && v is Map<String, dynamic>)
        ? _merge(b, v)
        : v;
  });
  return out;
}

void _useLocale(String lang) {
  final fr = _load('fr');
  final tree = lang == 'fr' ? fr : _merge(fr, _load(lang));
  Localization.load(Locale(lang), translations: Translations(tree));
}

final Map<String, dynamic> _en = _load('en');
final Map<String, dynamic> _fr = _load('fr');

Object? _at(Map<String, dynamic> root, String path) {
  Object? cur = root;
  for (final part in path.split('.')) {
    if (cur is Map && cur.containsKey(part)) {
      cur = cur[part];
    } else {
      return null;
    }
  }
  return cur;
}

/// Reads an English value from en.tdc; fails clearly if the key is missing.
String _enValue(String path) {
  final v = _at(_en, path);
  if (v is! String) fail('en.tdc has no string "$path"');
  return v;
}

/// English plural form, `{}` replaced by [n] (easy_localization rules with
/// ignorePluralRules: 0 → zero, 1 → one, else other).
String _enPlural(String path, int n) {
  final v = _at(_en, path);
  if (v is! Map) fail('en.tdc has no plural "$path"');
  final form = n == 0 ? 'zero' : (n == 1 ? 'one' : 'other');
  final s = (v[form] ?? v['other']) as String;
  return s.replaceAll('{}', '$n');
}

/// Translation id of a catalog entry, derived from its route.
String _toolId(String route) => route.split('/').last.replaceAll('-', '_');

// French catalog text by route: title, description, breadcrumb.
const _catalogFr = <String, List<String>>{
  '/tools/ip-calc': [
    'Calculateur IP / CIDR',
    'Calculez vos sous-réseaux, masques et plages d\'adresses IPv4 rapidement.',
    'IP Calc',
  ],
  '/tools/ports': [
    'Annuaire des Ports',
    'Référence rapide des ports TCP/UDP les plus courants par service.',
    'Ports',
  ],
  '/tools/dns': [
    'Référence DNS',
    'Types d\'enregistrements DNS (A, MX, TXT, CNAME, PTR…) et leur utilité concrète.',
    'DNS',
  ],
  '/tools/bandwidth': [
    'Débit & Téléchargement',
    'Calculez le temps de transfert selon la vitesse réseau et la taille de fichier.',
    'Débit',
  ],
  '/tools/http-status': [
    'Codes HTTP',
    'Référentiel complet des codes d\'état HTTP avec conseils de dépannage.',
    'HTTP',
  ],
  '/tools/raid': [
    'Calculateur RAID',
    'Capacité utile et tolérance aux pannes pour RAID 0, 1, 5, 6, 10.',
    'RAID',
  ],
  '/tools/password-gen': [
    'Générateur de Mot de Passe',
    'Créez des mots de passe forts avec entropie calculée. 100% local, rien n\'est transmis.',
    'MDP',
  ],
  '/tools/hash': [
    'Générateur de Hash',
    'Calculez MD5, SHA-1 et SHA-256 d\'un texte. Comprendre les empreintes cryptographiques.',
    'Hash',
  ],
  '/tools/anonymity': [
    'Identité Réseau & Confidentialité',
    'Informations réseau locales : hostname, MAC, utilisateur, IPv6/mDNS/TTL.',
    'Identité réseau',
  ],
  '/tools/ssh': [
    'Assistant SSH',
    'Guide complet ~/.ssh/config, clés Ed25519, bastion, bonnes pratiques de sécurité.',
    'SSH',
  ],
  '/tools/safe-tools': [
    'Multi-Tools Sécurisés',
    'Diagnostic réseau/système/stockage en sandbox — sans exécuter de commandes arbitraires.',
    'Safe Tools',
  ],
  '/tools/chmod': [
    'Calculateur Chmod',
    'Calculez et visualisez les permissions Unix (755 ↔ rwxr-xr-x) avec explication.',
    'Chmod',
  ],
  '/tools/cron': [
    'Expression Cron',
    'Décryptez et testez vos expressions de planification système (crontab).',
    'Cron',
  ],
  '/tools/syslog': [
    'Niveaux Syslog',
    'Référence des 8 sévérités RFC 5424 pour le filtrage et la compréhension des logs.',
    'Syslog',
  ],
  '/tools/archive': [
    'Aide-mémoire Archivage',
    'Commandes tar, rsync et zip avec exemples commentés pour la sauvegarde et le transfert.',
    'Archivage',
  ],
  '/tools/survival': [
    'Guides de Survie',
    'Fiches d\'urgence pour résoudre les pannes critiques (Windows, Mac, Linux).',
    'Survie',
  ],
  '/tools/hardware': [
    'Référence Matérielle',
    'Codes de bips BIOS, ports communs, connectique et références hardware.',
    'Matériel',
  ],
  '/tools/json': [
    'Formateur JSON',
    'Validez, formatez et minifiez votre code JSON. Détection d\'erreurs de syntaxe.',
    'JSON',
  ],
  '/tools/regex': [
    'Testeur Regex',
    'Testez vos expressions régulières avec coloration syntaxique et explication des groupes.',
    'Regex',
  ],
  '/tools/base64': [
    'Encodeur Base64',
    'Encodez et décodez vos textes/données en Base64. Comprendre l\'encodage binaire-texte.',
    'Base64',
  ],
  '/tools/ascii': [
    'ASCII / Hex / Binaire',
    'Convertisseur entre texte, hexadécimal, binaire et décimal. Base de la représentation machine.',
    'ASCII',
  ],
  '/tools/cyber-converter': [
    'Cyber Convertisseur',
    'Conversion rapide entre ASCII, Hex, Base64, Binaire et URL-encoding.',
    'Cyber Conv',
  ],
  '/tools/scripts': [
    'Scripts Utiles',
    'Bibliothèque de scripts Batch, PowerShell et Bash commentés pour l\'automatisation.',
    'Scripts',
  ],
  '/tools/glossary': [
    'Glossaire Tech',
    'Définitions claires du jargon informatique pour tous les niveaux.',
    'Glossaire',
  ],
  '/tools/data-converter': [
    'Convertisseur de Données',
    'Convertissez vos unités de stockage (Octets, Ko, Mo, Go, To) sans erreur.',
    'Convertisseur',
  ],
};

const _categoriesFr = <String>[
  'Réseau & IP',
  'Sécurité & Crypto',
  'Système & OS',
  'Dev & Code',
  'Référence',
];

// French chrome of the toolbox in its default view (all categories, no query).
const _toolboxFr = <String>[
  'Boîte à Outils',
  'Tous vos utilitaires IT, 100% hors-ligne. Aucune donnée ne quitte votre machine.',
  'outils',
  'simulateurs',
  'Rechercher un outil, une fonction...',
  'Tous',
  'Simulateurs',
  'Simulateurs Interactifs',
  '100% hors-ligne · Aucune donnée ne quitte votre appareil · Zéro tracking · Open Source GPL-3.0',
  'SIM',
];

// French chrome of the safe tools screen (io), Zero Network mode on.
const _safeIoFr = <String>[
  'Multi-Tools Sécurisés',
  'Réseau désactivé',
  'Outils whitelistés, sans exécution de commandes arbitraires. Tout fonctionne hors-ligne.',
  'Permissions (Sandbox)',
  'Réseau (lecture seule)',
  'Affiche l’état radio et l’IP locale',
  'Système (lecture seule)',
  'Affiche les informations de l’appareil',
  'Stockage (lecture seule)',
  'Mesure l’espace utilisé par l’app',
  'Effacer les logs',
  'Outils',
  'Diagnostic Réseau',
  'Connectivité + IP/SSID (si dispo)',
  'Infos Système',
  'Modèle, OS, version, etc.',
  'Stockage App',
  'Modules, backups, snapshots',
  'Lancer',
];

// French chrome of the safe tools screen (web), Zero Network mode on.
const _safeWebFr = <String>[
  'Multi-Tools Sécurisés',
  'Réseau désactivé',
  'Web: certaines fonctions de stockage local sont limitées par le navigateur.',
  'Permissions (Sandbox)',
  'Réseau (lecture seule)',
  'Affiche l’état radio et l’IP locale',
  'Système (lecture seule)',
  'Affiche les informations du navigateur',
  'Effacer les logs',
  'Outils',
  'Diagnostic Réseau',
  'Connectivité + IP/SSID (si dispo)',
  'Infos Système',
  'Navigateur, plateforme',
  'Lancer',
];

final Set<String> _enLeaves = () {
  final out = <String>{};
  void collect(Object? node) {
    if (node is Map) {
      node.values.forEach(collect);
    } else if (node is String) {
      out.add(node);
    }
  }

  collect(_en);
  return out;
}();

/// Asserts that none of [french] is shown. Strings whose English value is
/// identical (e.g. "SIM") are skipped.
void _expectNoFrench(Iterable<String> french) {
  for (final s in french.where((s) => !_enLeaves.contains(s))) {
    expect(find.text(s, skipOffstage: false), findsNothing,
        reason: 'French text "$s" in en UI');
  }
}

void _expectFrench(Iterable<String> french) {
  for (final s in french) {
    expect(find.text(s, skipOffstage: false), findsWidgets,
        reason: 'missing French text "$s"');
  }
}

Iterable<String> get _catalogTexts =>
    _catalogFr.values.expand((v) => [v[0], v[1]]);

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

Future<ShellProvider> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1400, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final shell = ShellProvider();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<ShellProvider>.value(value: shell),
      ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: screen)),
  ));
  // Favourites, permissions and settings load asynchronously; the cards fade in.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  return shell;
}

/// The safe tools screens put ListTiles in a coloured Container, which trips a
/// debug-only Material assertion (upstream layout, not part of this test).
/// Runs [body] with that one message ignored.
Future<void> _withoutListTileInkWarning(Future<void> Function() body) async {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains(
        'ListTile background color or ink splashes may be invisible')) {
      return;
    }
    original?.call(details);
  };
  try {
    await body();
  } finally {
    FlutterError.onError = original;
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Taps a filter chip; the chip row scrolls horizontally.
Future<void> _tapChip(WidgetTester tester, String label) async {
  final chip = find.text(label).first;
  await tester.ensureVisible(chip);
  await tester.pump();
  await tester.tap(chip);
  await _settle(tester);
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await _settle(tester);
}

/// Taps the [index]-th "run" button; the tool does real file I/O (logs).
Future<void> _run(WidgetTester tester, String label, int index) async {
  await tester.runAsync(() async {
    await tester.tap(find.text(label).at(index));
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await _settle(tester);
}

Future<void> _close(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs;

  setUp(() async {
    // Zero Network on, so that the "network disabled" badge is shown.
    SharedPreferences.setMockInitialValues({
      'zero_network_mode': true,
      'tool_favorites_v1': ['/tools/hash'],
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (call) async => call.method == 'check' ? <String>['wifi'] : null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/network_info'),
        (call) async => const {
              'wifiName': 'lab-net',
              'wifiIPAddress': '10.0.0.2',
            }[call.method]);
    docs = Directory.systemTemp.createTempSync('tools_i18n');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
  });

  tearDown(() {
    _useLocale('fr');
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  group('keys', () {
    final used = <String>{};
    final perFile = <String, Set<String>>{};
    for (final path in _sources) {
      final src = File(path).readAsStringSync();
      final keys = RegExp(r"'((?:tools|menu)\.[a-z0-9_.]+)'")
          .allMatches(src)
          .map((m) => m.group(1)!)
          .toSet();
      perFile[path] = keys;
      used.addAll(keys);
    }

    test('each of the four files uses tools.* keys', () {
      for (final path in _sources) {
        expect(perFile[path]!.where((k) => k.startsWith('tools.')), isNotEmpty,
            reason: 'no tools.* key in $path');
      }
    });

    Set<String> placeholders(String v) =>
        RegExp(r'\{[a-z_]*\}').allMatches(v).map((m) => m.group(0)!).toSet();

    Map<String, String> forms(Object? v) => v is String
        ? {'': v}
        : {
            for (final e in (v as Map).entries)
              e.key as String: e.value as String
          };

    void checkKey(String key) {
      final fr = _at(_fr, key);
      final en = _at(_en, key);
      expect(fr, isNotNull, reason: 'fr.tdc lacks $key');
      expect(en, isNotNull, reason: 'en.tdc lacks $key');
      final frForms = forms(fr);
      final enForms = forms(en);
      expect(enForms.keys.toSet(), frForms.keys.toSet(),
          reason: 'plural forms differ for $key');
      for (final f in frForms.keys) {
        expect(placeholders(enForms[f]!), placeholders(frForms[f]!),
            reason: 'placeholders differ for $key $f');
      }
    }

    test('every used key exists in fr and en with the same placeholders', () {
      used.forEach(checkKey);
    });

    test('every catalog entry has title, description and breadcrumb keys', () {
      expect(toolCatalog.map((t) => t.route).toSet(), _catalogFr.keys.toSet());
      for (final tool in toolCatalog) {
        final id = _toolId(tool.route);
        for (final field in ['title', 'description', 'breadcrumb']) {
          checkKey('tools.$id.$field');
        }
      }
    });

    test('en has every key of the tools group and nothing more', () {
      Set<String> flat(Object? node, String prefix) {
        if (node is! Map) return {prefix};
        return {
          for (final e in node.entries)
            ...flat(e.value, prefix.isEmpty ? e.key : '$prefix.${e.key}')
        };
      }

      expect(_fr['tools'], isA<Map>(), reason: 'fr.tdc lacks group tools');
      expect(flat(_en['tools'], 'tools'), flat(_fr['tools'], 'tools'));
    });

    test('the tools group exists and common stays last', () {
      // Other branches add their own groups next to tools, so only the
      // relation that matters is checked: common closes the file.
      for (final tree in [_fr, _en]) {
        final groups = tree.keys.toList();
        expect(groups, contains('tools'));
        expect(groups.last, 'common');
      }
    });

    test('counts go through plural forms', () {
      _useLocale('fr');
      expect('tools.toolbox.category_count'.plural(1), '1 outil(s)');
      expect('tools.toolbox.category_count'.plural(6), '6 outil(s)');
      expect('tools.toolbox.found_count'.plural(0), '0 outil(s) trouvé(s)');
      expect(
          'tools.toolbox.favorites_count'.plural(2), 'Vos 2 outil(s) épinglés');
      expect('tools.toolbox.simulators_count'.plural(15),
          '15 simulation(s) disponible(s)');
      expect('tools.toolbox.stat_tools'.plural(25), 'outils');
      _useLocale('en');
      expect('tools.toolbox.category_count'.plural(1),
          _enPlural('tools.toolbox.category_count', 1));
      expect('tools.toolbox.category_count'.plural(6),
          _enPlural('tools.toolbox.category_count', 6));
    });
  });

  group('catalog', () {
    test('fr: titles, descriptions and breadcrumbs are verbatim', () {
      _useLocale('fr');
      for (final tool in toolCatalog) {
        final fr = _catalogFr[tool.route]!;
        expect(tool.title, fr[0]);
        expect(tool.description, fr[1]);
        expect(tool.breadcrumb, fr[2]);
      }
      expect(toolCategories, _categoriesFr);
    });

    test('en: titles, descriptions and breadcrumbs come from en.tdc', () {
      _useLocale('en');
      for (final tool in toolCatalog) {
        final id = _toolId(tool.route);
        expect(tool.title, _enValue('tools.$id.title'));
        expect(tool.description, _enValue('tools.$id.description'));
        expect(tool.breadcrumb, _enValue('tools.$id.breadcrumb'));
      }
      // Category ids are data and stay French.
      expect(toolCategories, _categoriesFr);
    });

    test('a breadcrumb map built once follows the active locale', () {
      _useLocale('fr');
      final map = buildToolBreadcrumbMap();
      expect(map.keys.toList(), toolCatalog.map((t) => t.route).toList());
      expect(map['/tools/ip-calc'], 'IP Calc');
      expect({...map}['/tools/password-gen'], 'MDP');
      _useLocale('en');
      expect(map['/tools/ip-calc'], _enValue('tools.ip_calc.breadcrumb'));
      expect({...map}['/tools/password-gen'],
          _enValue('tools.password_gen.breadcrumb'));
    });
  });

  group('toolbox', () {
    int inCategory(String cat) =>
        toolCatalog.where((t) => t.category == cat).length;

    testWidgets('en', (tester) async {
      _useLocale('en');
      final shell = await _pump(tester, const ToolboxScreen());
      expect(shell.title, _enValue('tools.toolbox.title'));
      expect(find.text(_enValue('tools.toolbox.title')), findsOneWidget);
      expect(find.text(_enValue('tools.toolbox.subtitle')), findsOneWidget);
      expect(
          find.text(_enPlural('tools.toolbox.stat_tools', 25)), findsOneWidget);
      expect(find.text(_enValue('tools.toolbox.search_hint')), findsOneWidget);
      expect(find.text(_enValue('tools.toolbox.filter_all')), findsOneWidget);
      expect(
          find.text(_enValue('tools.toolbox.favorites_title')), findsOneWidget);
      expect(find.text(_enPlural('tools.toolbox.favorites_count', 1)),
          findsOneWidget);
      expect(find.text(_enValue('tools.category.network')), findsWidgets);
      expect(
          find.text(_enPlural(
              'tools.toolbox.category_count', inCategory('Réseau & IP'))),
          findsWidgets);
      expect(
          find.text(
              _enPlural('tools.toolbox.simulators_count', labCatalog.length)),
          findsOneWidget);
      expect(find.text(_enValue('tools.toolbox.footer')), findsOneWidget);
      for (final tool in toolCatalog) {
        final id = _toolId(tool.route);
        expect(find.text(_enValue('tools.$id.title')), findsWidgets);
        expect(find.text(_enValue('tools.$id.description')), findsWidgets);
      }
      // The favourite appears in Favorites and in its category.
      expect(find.byTooltip(_enValue('tools.toolbox.unfavorite')),
          findsNWidgets(2));
      expect(find.byTooltip(_enValue('tools.toolbox.favorite')), findsWidgets);
      _expectNoFrench([..._catalogTexts, ..._categoriesFr, ..._toolboxFr]);
      _expectNoFrench(['Favoris', 'Vos 1 outil(s) épinglés', '6 outil(s)']);
      expect(find.byTooltip('Épingler en favori'), findsNothing);
      expect(find.byTooltip('Retirer des favoris'), findsNothing);

      // A category chip filters by id but shows the label.
      await _tapChip(tester, _enValue('tools.category.security'));
      expect(find.text(_enValue('tools.category.security')), findsNWidgets(2));
      expect(
          find.text(_enPlural(
              'tools.toolbox.found_count', inCategory('Sécurité & Crypto'))),
          findsOneWidget);
      _expectNoFrench(['Sécurité & Crypto', '4 outil(s) trouvé(s)']);
    });

    testWidgets('fr', (tester) async {
      _useLocale('fr');
      final shell = await _pump(tester, const ToolboxScreen());
      expect(shell.title, 'Boîte à Outils');
      _expectFrench(_toolboxFr);
      _expectFrench(_categoriesFr);
      _expectFrench(_catalogTexts);
      _expectFrench([
        'Favoris',
        'Vos 1 outil(s) épinglés',
        '${inCategory('Réseau & IP')} outil(s)',
        '${labCatalog.length} simulation(s) disponible(s)',
      ]);
      expect(find.byTooltip('Retirer des favoris'), findsNWidgets(2));
      expect(find.byTooltip('Épingler en favori'), findsWidgets);

      await _tapChip(tester, 'Sécurité & Crypto');
      expect(find.text('Sécurité & Crypto'), findsNWidgets(2));
      _expectFrench(['${inCategory('Sécurité & Crypto')} outil(s) trouvé(s)']);
    });
  });

  group('search', () {
    testWidgets('en: English titles match, French titles do not',
        (tester) async {
      _useLocale('en');
      await _pump(tester, const ToolboxScreen());
      final enTitle = _enValue('tools.raid.title');
      await _search(tester, enTitle.toLowerCase());
      expect(find.text(enTitle), findsOneWidget);
      expect(
          find.text(_enValue('tools.toolbox.search_results')), findsOneWidget);
      _expectNoFrench(['Résultats de recherche']);

      // An English category label matches its tools.
      await _search(tester, _enValue('tools.category.reference'));
      expect(find.text(_enValue('tools.glossary.title')), findsOneWidget);
      expect(find.text(_enValue('tools.data_converter.title')), findsOneWidget);

      await _search(tester, 'Calculateur RAID');
      expect(find.text(enTitle), findsNothing);
      expect(find.text(_enValue('tools.toolbox.no_results_title')),
          findsOneWidget);
      expect(
          find.text(_enValue('tools.toolbox.no_results_body')
              .replaceAll('{query}', 'Calculateur RAID')),
          findsOneWidget);
      _expectNoFrench([
        'Aucun résultat',
        'Aucun outil ou simulateur ne correspond à "Calculateur RAID".',
      ]);
    });

    testWidgets('fr: French titles match', (tester) async {
      _useLocale('fr');
      await _pump(tester, const ToolboxScreen());
      await _search(tester, 'calculateur raid');
      expect(find.text('Calculateur RAID'), findsOneWidget);
      _expectFrench(['Résultats de recherche', '1 outil(s) trouvé(s)']);

      await _search(tester, 'Référence');
      expect(find.text('Glossaire Tech'), findsOneWidget);
      expect(find.text('Convertisseur de Données'), findsOneWidget);

      await _search(tester, 'zzzz');
      _expectFrench([
        'Aucun résultat',
        'Aucun outil ou simulateur ne correspond à "zzzz".',
      ]);
    });
  });

  group('safe tools (io)', () {
    testWidgets(
        'en',
        (tester) => _withoutListTileInkWarning(() async {
              _useLocale('en');
              await _pump(tester, const io.SafeToolsScreen());
              for (final key in [
                'tools.safe_tools.title',
                'tools.safe_tools.network_off',
                'tools.safe_tools.intro',
                'tools.safe_tools.permissions',
                'tools.safe_tools.perm_network',
                'tools.safe_tools.perm_storage_desc',
                'tools.safe_tools.clear_logs',
                'menu.tools',
                'tools.safe_tools.net_diag',
                'tools.safe_tools.device_info_desc',
                'tools.safe_tools.storage_desc',
              ]) {
                expect(find.text(_enValue(key)), findsWidgets, reason: key);
              }
              final run = _enValue('tools.safe_tools.run');
              expect(find.text(run), findsNWidgets(3));
              _expectNoFrench(_safeIoFr);

              final close = _enValue('tools.safe_tools.close');
              await _run(tester, run, 2);
              expect(find.byType(AlertDialog), findsOneWidget);
              final zero = '0.0 ${_enValue('tools.safe_tools.unit_b')}';
              for (final key in ['modules', 'backups', 'snapshots']) {
                expect(
                    find.text(_enValue('tools.safe_tools.size_$key')
                        .replaceAll('{size}', zero)),
                    findsOneWidget,
                    reason: key);
              }
              _expectNoFrench(['Fermer']);
              await _close(tester, close);

              await _run(tester, run, 0);
              expect(
                  find.text(_enValue('tools.safe_tools.connectivity')
                      .replaceAll(
                          '{types}', _enValue('tools.safe_tools.conn_wifi'))),
                  findsOneWidget);
              expect(
                  find.text(_enValue('tools.safe_tools.wifi')
                      .replaceAll('{name}', 'lab-net')),
                  findsOneWidget);
              expect(
                  find.text(_enValue('tools.safe_tools.ip')
                      .replaceAll('{ip}', '10.0.0.2')),
                  findsOneWidget);
              _expectNoFrench(['Connectivité: wifi', 'Fermer']);
              await _close(tester, close);

              await _run(tester, run, 1);
              expect(find.text(_enValue('tools.safe_tools.device_info')),
                  findsNWidgets(2));
              await _close(tester, close);

              await tester.runAsync(() async {
                await tester
                    .tap(find.text(_enValue('tools.safe_tools.clear_logs')));
                await Future<void>.delayed(const Duration(milliseconds: 200));
              });
              await tester.pump();
              expect(find.text(_enValue('tools.safe_tools.logs_cleared')),
                  findsOneWidget);
              _expectNoFrench(['Logs outils effacés.']);
            }));

    testWidgets(
        'fr',
        (tester) => _withoutListTileInkWarning(() async {
              _useLocale('fr');
              await _pump(tester, const io.SafeToolsScreen());
              _expectFrench(_safeIoFr);
              expect(find.text('Lancer'), findsNWidgets(3));

              await _run(tester, 'Lancer', 2);
              _expectFrench([
                'Modules: 0.0 B',
                'Backups: 0.0 B',
                'Snapshots: 0.0 B',
                'Fermer',
              ]);
              await _close(tester, 'Fermer');

              await _run(tester, 'Lancer', 0);
              _expectFrench(
                  ['Connectivité: wifi', 'Wi‑Fi: lab-net', 'IP: 10.0.0.2']);
              await _close(tester, 'Fermer');

              await _run(tester, 'Lancer', 1);
              expect(find.text('Infos Système'), findsNWidgets(2));
              await _close(tester, 'Fermer');

              await tester.runAsync(() async {
                await tester.tap(find.text('Effacer les logs'));
                await Future<void>.delayed(const Duration(milliseconds: 200));
              });
              await tester.pump();
              _expectFrench(['Logs outils effacés.']);
            }));
  });

  group('safe tools (web)', () {
    testWidgets(
        'en',
        (tester) => _withoutListTileInkWarning(() async {
              _useLocale('en');
              await _pump(tester, const web.SafeToolsScreen());
              for (final key in [
                'tools.safe_tools.title',
                'tools.safe_tools.network_off',
                'tools.safe_tools.intro_web',
                'tools.safe_tools.permissions',
                'tools.safe_tools.perm_system_desc_web',
                'menu.tools',
                'tools.safe_tools.device_info_desc_web',
              ]) {
                expect(find.text(_enValue(key)), findsWidgets, reason: key);
              }
              final run = _enValue('tools.safe_tools.run');
              expect(find.text(run), findsNWidgets(2));
              _expectNoFrench(_safeWebFr);

              await _run(tester, run, 0);
              expect(
                  find.text(_enValue('tools.safe_tools.connectivity')
                      .replaceAll(
                          '{types}', _enValue('tools.safe_tools.conn_wifi'))),
                  findsOneWidget);
              _expectNoFrench(['Connectivité: wifi', 'Fermer']);
              await _close(tester, _enValue('tools.safe_tools.close'));
            }));

    testWidgets(
        'fr',
        (tester) => _withoutListTileInkWarning(() async {
              _useLocale('fr');
              await _pump(tester, const web.SafeToolsScreen());
              _expectFrench(_safeWebFr);
              await _run(tester, 'Lancer', 0);
              _expectFrench(
                  ['Diagnostic Réseau', 'Connectivité: wifi', 'Fermer']);
              await _close(tester, 'Fermer');
            }));
  });
}
