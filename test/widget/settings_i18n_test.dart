// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>

// EN-002: the settings screen and the security diagnostic screen follow the
// active locale. English expectations come from assets/translations/en.tdc,
// so that wording changes do not break the test; French expectations are
// today's French text, verbatim.

import 'dart:io';

// Localization/Translations are not exported publicly (see CODING_STANDARDS §4).
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/app_version.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/settings/screens/security_diagnostic_screen.dart';
import 'package:tutodecode/features/settings/screens/settings_screen.dart';

const _dir = 'assets/translations';
const _sources = [
  'lib/features/settings/screens/settings_screen.dart',
  'lib/features/settings/screens/security_diagnostic_screen.dart',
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

/// [override] is merged last, e.g. marker values that must reach the UI.
void _useLocale(String lang, {Map<String, dynamic>? override}) {
  final fr = _load('fr');
  var tree = lang == 'fr' ? fr : _merge(fr, _load(lang));
  if (override != null) tree = _merge(tree, override);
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

const _moduleTitle = 'Module Test';
const _moduleId = 'ext_module';

// Every French string of the EN-002 inventory that the tests can render.
// Strings reachable only through the file picker, a running Ollama or the
// slider value indicator are covered by the key check below instead.
final _frScreen = <String>[
  'Paramètres & Transparence',
  'Diagnostic de Sécurité',
  'Journaux locaux, état des hôtes et validation des modules',
  'Gestion de la Transparence Réseau',
  'Mode Zéro Réseau (Ultra Sécurité)',
  'Bloque toute requête HTTP (GitHub + Ollama inclus) sur toutes les plateformes',
  'Mode Hors-ligne Global',
  'Coupe toute tentative de connexion (màj incluses)',
  'Cours depuis T2C Phantom',
  'Au lancement, cherche une version plus récente de cours.tdc sur cours.t2c via T2C Phantom (réseau anonyme, sans GitHub). Signature TUTODECODE vérifiée ; redémarrage proposé.',
  'Mises à jour distantes désactivées : aucune synchronisation réseau.',
  'Réseau désactivé : aucune synchronisation et aucune IA distante/locale via HTTP ne pourra fonctionner.',
  'Modules Installés',
  'ID: $_moduleId',
  'Configuration de l\'IA Locale (Ghost AI)',
  'Adresse du serveur Ollama',
  'Sélecteur de modèle',
  'Ollama non détecté',
  'Personnalité du tuteur',
  'Direct (Donne la réponse)',
  'Socratique (Guide sans donner la solution)',
  'Données et Vie Privée (Le Nettoyeur)',
  'Nettoyage du Cache',
  'Effacer l\'historique des discussions locales',
  'Réinitialisation de la progression',
  'Repartir de zéro (21 cours)',
  'Importer un cours / module (.tdc, .json)',
  'Importer un cours créé avec TDC-SDK (.tdc) ou un module externe',
  'Export des données',
  'Exporter progression + réglages en fichier chiffré (AES) avec mot de passe',
  'Import des données',
  'Restaurer progression + réglages depuis une sauvegarde chiffrée',
  'Personnalisation de l\'Atelier',
  'Style du Terminal',
  'Thème de l\'application',
  'Clair',
  'Sombre',
  'Automatique',
  'Association & Mentions Légales',
  'Association TUTODECODE (Loi 1901)',
  'Structure à but non lucratif dédiée à l\'éducation numérique et à la liberté technologique.',
  'Fiche d\'Identité & Mentions Légales',
  'Signaler un bug / problème',
  'Devenir testeur',
  'LOGICIEL : ',
  'LICENCE : ',
  'Version : $kAppVersionName',
];

final _frBugDialog = <String>[
  'Signaler un Problème',
  'Pour garantir l\'anonymat et le respect de la vie privée (Zero Tracking), le signalement de bugs s\'effectue via nos canaux officiels :',
  '• Dépôt GitLab Officiel :\n  https://gitlab.com/tutodecode-org/T2DECODE/-/issues/new\n\n'
      '• Miroir GitHub :\n  https://github.com/TUTODECODE-FR/T2DECODE/issues/new\n\n'
      '• Support direct Association :\n  contact@tutodecode.org',
  'Fermer',
];

final _frTesterDialog = <String>[
  'Devenir testeur',
  'Aide-nous à améliorer T2DECODE : environ 20 minutes, sans compte ni inscription. '
      'Le guide explique quoi tester et comment nous faire un retour.',
  '• Guide du testeur :\n  https://github.com/TUTODECODE-FR/T2DECODE/blob/main/docs/TESTEURS.md\n\n'
      '• Formulaire de retour :\n  https://github.com/TUTODECODE-FR/T2DECODE/issues/new/choose\n\n'
      '• Par e-mail :\n  contact@tutodecode.org',
  'Objet du mail : [Test T2DECODE v$kAppVersionName]',
  'Fermer',
];

const _frPasswordDialog = <String>[
  'Mot de passe de sauvegarde',
  'Mot de passe',
  'Confirmer',
  'Annuler',
  'OK',
];

const _frConfirmDialog = <String>[
  'Réinitialiser la progression ?',
  'Annuler',
  'Confirmer',
];

const _frDeleteDialog = <String>[
  'Supprimer le module $_moduleTitle ?',
  'Annuler',
  'Confirmer',
];

const _frDiagnostic = <String>[
  'Diagnostic Sécurité',
  'JOURNAUX DE SÉCURITÉ (LOCAUX)',
  'Aucun événement suspect détecté.',
  'État du Réseau',
  'Strict (HTTPS Only)',
  'Hôtes Autorisés',
  'GitHub, Ollama (Local)',
  'Validation Modules',
  'Active (Structure + SHA)',
];

// Other French strings of the two files, never on screen in these tests.
const _frUnrendered = <String>[
  'Ollama détecté',
  'Historique effacé.',
  'Progression réinitialisée.',
  'Sauvegarde exportée (chiffrée).',
  'Fichiers TutoDeCode (.tdc, .json)',
  'Fichier invalide (taille vide ou supérieure à 10 Mo).',
  'Sauvegarde restaurée avec succès.',
  'Le module n\'a pas été ajouté à la liste des cours.',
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

// Rendered strings that are the same in both locales.
const _sameInEn = {'ID: $_moduleId'};

/// Asserts that none of [french] is shown. Strings whose English value is
/// identical (e.g. "OK") are skipped.
void _expectNoFrench(Iterable<String> french) {
  for (final s in french
      .where((s) => !_enLeaves.contains(s) && !_sameInEn.contains(s))) {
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

Course _externalCourse() => Course(
      id: _moduleId,
      title: _moduleTitle,
      description: 'Description',
      level: 'beginner',
      duration: '1h',
      category: 'LINUX',
      keywords: const ['EXTERNAL'],
      chapters: const [],
    );

Future<void> _pumpSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final prev = HttpOverrides.current;
  HttpOverrides.global = _RefusedHttpOverrides();
  addTearDown(() => HttpOverrides.global = prev);
  // Zero Network on: its warning is shown and Ollama is not contacted.
  SharedPreferences.setMockInitialValues({'zero_network_mode': true});

  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<ShellProvider>(create: (_) => ShellProvider()),
      ChangeNotifierProvider<CoursesProvider>.value(
          value: CoursesProvider.seeded([_externalCourse()])),
      ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
        theme: buildAppTheme(), home: const Scaffold(body: SettingsScreen())),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpDiagnostic(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(), home: const SecurityDiagnosticScreen()));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Le selecteur d icone affiche un squelette qui scintille en boucle tant que
/// les preferences ne repondent pas : pumpAndSettle ne rendrait jamais la main.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tapAndSettle(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await _settle(tester);
}

Future<void> _closeDialog(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Real glyph metrics (the theme resolves body text to Roboto), so that
    // layout and overflow match the app rather than the square test font.
    final root = Platform.environment['FLUTTER_ROOT'];
    final fonts = '$root/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
      final f = File('$fonts/Roboto-$w.ttf');
      if (f.existsSync()) {
        roboto.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
      }
    }
    await roboto.load();
    // Security logs live in secure storage; none are stored.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async => null,
    );
  });

  tearDown(() => _useLocale('fr'));

  group('keys', () {
    final used = <String>{};
    for (final path in _sources) {
      final src = File(path).readAsStringSync();
      used.addAll(RegExp(r"'(settings\.[a-z0-9_.]+)'\s*\.tr\(")
          .allMatches(src)
          .map((m) => m.group(1)!));
    }

    test('the two screens use settings.* keys', () {
      expect(used, isNotEmpty);
    });

    Set<String> placeholders(String v) =>
        RegExp(r'\{[a-z_]*\}').allMatches(v).map((m) => m.group(0)!).toSet();

    test('every used key exists in fr and en with the same placeholders', () {
      for (final key in used) {
        final fr = _at(_fr, key);
        final en = _at(_en, key);
        expect(fr, isA<String>(), reason: 'fr.tdc lacks $key');
        expect(en, isA<String>(), reason: 'en.tdc lacks $key');
        expect(placeholders(en as String), placeholders(fr as String),
            reason: 'placeholders differ for $key');
      }
    });

    test('en has every settings.* key of fr and nothing more', () {
      Set<String> flat(Object? node, String prefix) {
        if (node is! Map) return {prefix};
        return {
          for (final e in node.entries)
            ...flat(e.value, prefix.isEmpty ? e.key : '$prefix.${e.key}')
        };
      }

      expect(
          flat(_en['settings'], 'settings'), flat(_fr['settings'], 'settings'));
    });

    // The support and tester links live inside translation values. Every
    // bundled locale must keep exactly the French URLs and e-mail addresses.
    test('bundled locales keep the French support links', () {
      const linkKeys = [
        'settings.bug_report.channels',
        'settings.tester.links',
      ];
      final linkRe = RegExp(r'https?://\S+|[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
      Set<String> links(Object? v) =>
          linkRe.allMatches(v as String).map((m) => m.group(0)!).toSet();

      final files = Directory(_dir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tdc'))
          .toList();
      expect(files.length, greaterThan(1));
      for (final f in files) {
        final lang = f.uri.pathSegments.last.replaceAll('.tdc', '');
        // Same layering as HybridAssetLoader: the locale over fr.
        final tree = _merge(_fr, _load(lang));
        for (final key in linkKeys) {
          final expected = links(_at(_fr, key));
          expect(expected, isNotEmpty, reason: 'no links in fr $key');
          expect(_at(tree, key), isA<String>(), reason: '$lang lacks $key');
          expect(links(_at(tree, key)), expected,
              reason: 'links in $lang $key differ from fr');
        }
      }
    });
  });

  group('en', () {
    setUp(() => _useLocale('en'));

    testWidgets('settings screen', (tester) async {
      await _pumpSettings(tester);
      expect(find.text(_enValue('settings.title')), findsOneWidget);
      expect(
          find.text(_enValue('settings.network.zero_network')), findsOneWidget);
      expect(find.text(_enValue('settings.network.zero_network_warning')),
          findsOneWidget);
      expect(find.text(_enValue('settings.ai.offline')), findsOneWidget);
      expect(
          find.text(
              _enValue('settings.modules.id').replaceAll('{id}', _moduleId)),
          findsOneWidget);
      expect(
          find.text(_enValue('settings.about.version')
              .replaceAll('{version}', kAppVersionName)),
          findsOneWidget);
      _expectNoFrench([..._frScreen, ..._frUnrendered]);
      expect(find.textContaining('Version : '), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('dialogs and snackbar', (tester) async {
      await _pumpSettings(tester);

      await _tapAndSettle(
          tester, find.text(_enValue('settings.about.report_bug')));
      expect(find.text(_enValue('settings.bug_report.title')), findsOneWidget);
      _expectNoFrench(_frBugDialog);
      await _closeDialog(tester, _enValue('settings.dialog.close'));

      await _tapAndSettle(
          tester, find.text(_enValue('settings.about.become_tester')));
      expect(
          find.text(_enValue('settings.tester.mail_subject')
              .replaceAll('{version}', kAppVersionName)),
          findsOneWidget);
      _expectNoFrench(_frTesterDialog);
      expect(find.textContaining('Objet du mail'), findsNothing);
      await _closeDialog(tester, _enValue('settings.dialog.close'));

      await _tapAndSettle(
          tester, find.text(_enValue('settings.privacy.export')));
      expect(find.text(_enValue('settings.backup.password_title')),
          findsOneWidget);
      _expectNoFrench(_frPasswordDialog);
      await _closeDialog(tester, _enValue('settings.dialog.cancel'));

      await _tapAndSettle(
          tester, find.text(_enValue('settings.privacy.reset_progress')));
      expect(find.text(_enValue('settings.privacy.reset_progress_confirm')),
          findsOneWidget);
      _expectNoFrench(_frConfirmDialog);
      await _closeDialog(tester, _enValue('settings.dialog.cancel'));

      await _tapAndSettle(
          tester, find.byTooltip(_enValue('settings.modules.delete')));
      expect(
          find.text(_enValue('settings.modules.delete_confirm')
              .replaceAll('{title}', _moduleTitle)),
          findsOneWidget);
      _expectNoFrench(_frDeleteDialog);
      await _closeDialog(tester, _enValue('settings.dialog.cancel'));

      // TdcToast dismisses itself, so look at it before settling.
      await tester.tap(find.text(_enValue('settings.privacy.clear_chat')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.text(_enValue('settings.privacy.chat_cleared')), findsOneWidget);
      expect(find.text('Historique effacé.'), findsNothing);
      await _settle(tester);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('security diagnostic screen', (tester) async {
      await _pumpDiagnostic(tester);
      expect(find.text(_enValue('settings.diagnostic.title')), findsOneWidget);
      expect(
          find.text(_enValue('settings.diagnostic.no_events')), findsOneWidget);
      _expectNoFrench(_frDiagnostic);
    });
  });

  group('fr (today\'s text, verbatim)', () {
    setUp(() => _useLocale('fr'));

    testWidgets('settings screen', (tester) async {
      await _pumpSettings(tester);
      _expectFrench(_frScreen);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('dialogs and snackbar', (tester) async {
      await _pumpSettings(tester);

      await _tapAndSettle(tester, find.text('Signaler un bug / problème'));
      _expectFrench(_frBugDialog);
      await _closeDialog(tester, 'Fermer');

      await _tapAndSettle(tester, find.text('Devenir testeur'));
      _expectFrench(_frTesterDialog);
      await _closeDialog(tester, 'Fermer');

      await _tapAndSettle(tester, find.text('Export des données'));
      _expectFrench(_frPasswordDialog);
      await _closeDialog(tester, 'Annuler');

      await _tapAndSettle(
          tester, find.text('Réinitialisation de la progression'));
      _expectFrench(_frConfirmDialog);
      await _closeDialog(tester, 'Annuler');

      await _tapAndSettle(tester, find.byTooltip('Supprimer le module'));
      _expectFrench(_frDeleteDialog);
      await _closeDialog(tester, 'Annuler');

      await tester.tap(find.text('Nettoyage du Cache'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Historique effacé.'), findsOneWidget);
      await _settle(tester);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('security diagnostic screen', (tester) async {
      await _pumpDiagnostic(tester);
      _expectFrench(_frDiagnostic);
    });

    testWidgets('about: software name and licence id', (tester) async {
      await _pumpSettings(tester);
      _expectFrench(['T2DECODE', 'GPL-3.0-only']);
      await tester.pumpWidget(const SizedBox());
    });
  });

  // EN-011: texts spelled the same in FR and EN still go through a key, so
  // that other locales can translate them.
  group('same-spelled labels are keyed', () {
    // French value of each key = the text shown before the fix.
    const frOld = {
      'app.title': 'T2DECODE',
      'settings.about.license_id': 'GPL-3.0-only',
    };

    test('every key exists in fr and en; fr equals the old text', () {
      frOld.forEach((key, old) {
        expect(_at(_fr, key), old, reason: key);
        expect(_at(_en, key), isA<String>(), reason: 'en.tdc lacks $key');
      });
    });

    // The licence id and the product name are facts, not wording: every
    // bundled locale must keep them byte for byte.
    test('every bundled locale keeps the licence id and the product name', () {
      final langs = Directory(_dir)
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.tdc'))
          .map((n) => n.substring(0, n.length - 4));
      for (final lang in langs) {
        final merged = _merge(_fr, _load(lang));
        expect(_at(merged, 'settings.about.license_id'), 'GPL-3.0-only',
            reason: lang);
        expect(_at(merged, 'app.title'), 'T2DECODE', reason: lang);
      }
    });

    testWidgets('about: software name and licence id use the keys',
        (tester) async {
      _useLocale('en', override: {
        'app': {'title': 'mk-app'},
        'settings': {
          'about': {'license_id': 'mk-licence'}
        },
      });
      await _pumpSettings(tester);
      expect(find.text('mk-app'), findsOneWidget);
      expect(find.text('mk-licence'), findsOneWidget);
      expect(find.text('T2DECODE'), findsNothing);
      expect(find.text('GPL-3.0-only'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

class _RefusedHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _RefusedHttpClient();
}

class _RefusedHttpClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      Future<HttpClientRequest>.error(const SocketException('refused'));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Future<HttpClientRequest>.error(const SocketException('refused'));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
