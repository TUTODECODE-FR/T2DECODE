// SPDX-License-Identifier: GPL-3.0-or-later
//
// Contrôle des défauts d'affichage : ouvre chaque écran de l'application à
// plusieurs tailles de fenêtre (téléphone, tablette, bureau ; portrait et
// paysage) et échoue sur tout débordement (« RenderFlex overflowed », bandes
// jaunes et noires) ou erreur de rendu.
//
//   flutter test test/affichage                       # toutes les tailles
//   flutter test test/affichage --dart-define=PLATEFORME=windows
//
// PLATEFORME (android, iOS, macOS, linux, windows) force la plateforme simulée
// (barres de défilement, polices, comportements) ; par défaut : celle de l'hôte.
// Lancé et résumé par scripts/test-affichage.py.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/localization/hybrid_asset_loader.dart';
import 'package:tutodecode/core/navigation/nav_keys.dart';
import 'package:tutodecode/main.dart';

/// Tailles logiques testées (largeur × hauteur, en points).
const tailles = <String, Size>{
  'telephone_etroit': Size(320, 568),
  'telephone': Size(390, 844),
  'telephone_paysage': Size(844, 390),
  'tablette_portrait': Size(768, 1024),
  'tablette_paysage': Size(1024, 768),
  'bureau_reduit': Size(800, 500),
  'petit_bureau': Size(1280, 720),
  'grand_bureau': Size(1920, 1080),
};

/// Écrans ouverts par le test (routes de lib/main.dart).
/// Routes non testées : elles exigent un argument (fiche, pair Ghost Link).
const routesAvecArgument = {'/cheat-sheets/details', '/ghost-link/chat'};
const routes = [
  '/',
  '/chapter',
  '/ai',
  '/ai-tutor',
  '/ai-config',
  '/netkit',
  '/roadmap',
  '/education',
  '/lab',
  '/cheat-sheets',
  '/tools',
  '/tools/safe-tools',
  '/tools/ip-calc',
  '/tools/scripts',
  '/tools/hardware',
  '/tools/survival',
  '/tools/glossary',
  '/tools/password-gen',
  '/tools/data-converter',
  '/tools/base64',
  '/tools/hash',
  '/tools/chmod',
  '/tools/json',
  '/tools/ascii',
  '/tools/raid',
  '/tools/http-status',
  '/tools/ports',
  '/tools/bandwidth',
  '/tools/cron',
  '/tools/syslog',
  '/tools/archive',
  '/tools/ssh',
  '/tools/dns',
  '/tools/anonymity',
  '/tools/regex',
  '/tools/cyber-converter',
  '/dashboard',
  '/admin',
  '/legal',
  '/legal/build-verification',
  '/mentions-legales',
  '/settings',
  '/phantom',
  '/ghost-link',
];

TargetPlatform? _plateformeForcee() {
  const nom = String.fromEnvironment('PLATEFORME');
  for (final p in TargetPlatform.values) {
    if (p.name == nom) return p;
  }
  return null;
}

TargetPlatform _plateformeHote() {
  if (Platform.isWindows) return TargetPlatform.windows;
  if (Platform.isLinux) return TargetPlatform.linux;
  return TargetPlatform.macOS;
}

/// Police à chasse fixe du système (à défaut, Roboto), enregistrée sous
/// « monospace » et « Courier » : sans elle, la police de test (glyphes
/// carrés) élargit le texte et crée de faux débordements.
const _policesMono = [
  '/System/Library/Fonts/Supplemental/Andale Mono.ttf',
  '/System/Library/Fonts/Supplemental/Courier New.ttf',
  '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
  '/usr/share/fonts/dejavu/DejaVuSansMono.ttf',
  '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
  r'C:\Windows\Fonts\consola.ttf',
  r'C:\Windows\Fonts\cour.ttf',
];

Future<void> _chargerPolice(String famille, List<String> fichiers) async {
  final loader = FontLoader(famille);
  var n = 0;
  for (final f in fichiers) {
    final fichier = File(f);
    if (fichier.existsSync()) {
      final octets = fichier.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(octets)));
      n++;
    }
  }
  if (n > 0) await loader.load();
}

Future<void> _chargerPolices() async {
  final aileron = Directory('assets/fonts')
      .listSync()
      .whereType<File>()
      .map((f) => f.path)
      .where((p) => p.endsWith('.otf') && !p.contains('Italic'))
      .toList();
  await _chargerPolice('Aileron', aileron);

  final racine = Platform.environment['FLUTTER_ROOT'] ?? '';
  final materiel = '$racine/bin/cache/artifacts/material_fonts';
  final roboto = Directory(materiel).existsSync()
      ? Directory(materiel)
          .listSync()
          .whereType<File>()
          .map((f) => f.path)
          .where((p) => p.contains('Roboto-') && !p.contains('Italic'))
          .toList()
      : <String>[];
  await _chargerPolice('Roboto', roboto);
  await _chargerPolice(
      'MaterialIcons', ['$materiel/MaterialIcons-Regular.otf']);

  final mono = _policesMono.where((p) => File(p).existsSync()).take(1).toList();
  final policeMono = mono.isNotEmpty ? mono : roboto.take(1).toList();
  await _chargerPolice('monospace', policeMono);
  await _chargerPolice('Courier', policeMono);
}

/// Laisse s'exécuter les chargements réels (traductions, cours) jusqu'à ce
/// que l'application soit affichée et qu'aucun « Chargement… » ne reste.
Future<void> _attendreChargement(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 50));
    // le Navigator n'existe qu'une fois les traductions chargées
    final pret = AppNavigator.state != null &&
        find.textContaining('Chargement').evaluate().isEmpty;
    if (pret && i >= 2) return;
  }
}

/// Résumé lisible d'une erreur : première ligne + widget en cause (fichier:ligne).
String _resume(FlutterErrorDetails d) {
  final premiere = d
      .exceptionAsString()
      .split('\n')
      .first
      .trim()
      .replaceAll(RegExp(r'#[0-9a-f]{5}.*'), '')
      .trim();
  final texte = d.toString();
  final lieu =
      RegExp(r'package:tutodecode/([^\s:]+:\d+)').firstMatch(texte)?.group(1) ??
          RegExp(r'/lib/([^\s:]+\.dart:\d+)').firstMatch(texte)?.group(1);
  return lieu == null ? premiere : '$premiere [$lieu]';
}

/// Largeur de « abcdefghij » en 10 pt (100 avec la police de test).
double _largeur(String famille) => (TextPainter(
      text: TextSpan(
          text: 'abcdefghij',
          style: TextStyle(fontFamily: famille, fontSize: 10)),
      textDirection: ui.TextDirection.ltr,
    )..layout())
        .width;

bool _secondaire(FlutterErrorDetails d) {
  final m = d.exceptionAsString();
  return m.contains('was not laid out') ||
      m.contains('semantics.parentDataDirty') ||
      m.contains('childSemantics.renderObject._needsLayout') ||
      m.contains('Cannot hit test a render box') ||
      m.contains('_debugDoingThisLayout') ||
      m.contains('size: MISSING');
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStoragePlatformMock.installer();
    await EasyLocalization.ensureInitialized();
    await _chargerPolices();
  });

  test('toutes les routes de main.dart sont couvertes', () {
    final source = File('lib/main.dart').readAsStringSync();
    final declarees = RegExp(r"case '(/[^']*)':")
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toSet();
    final manquantes =
        declarees.difference(routes.toSet()).difference(routesAvecArgument);
    expect(manquantes, isEmpty,
        reason: 'routes à ajouter dans test/affichage/debordements_test.dart');
  });

  // Un seul test : l'application reste ouverte et la fenêtre est
  // redimensionnée (les chargements asynchrones ne se refont pas d'un test à
  // l'autre). Chaque défaut est écrit sur une ligne « DEFAUT_AFFICHAGE » lue
  // par scripts/test-affichage.py.
  testWidgets('affichage de tous les écrans à toutes les tailles',
      (tester) async {
    // sans les vraies polices, la police de test (glyphes carrés) élargit le
    // texte et crée de faux débordements
    for (final famille in ['Aileron', 'monospace']) {
      expect(_largeur(famille), lessThan(80),
          reason: 'police $famille non chargée');
    }
    final plateforme = _plateformeForcee() ?? _plateformeHote();
    debugDefaultTargetPlatformOverride = plateforme;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final erreurs = <FlutterErrorDetails>[];
    final ancien = FlutterError.onError;
    FlutterError.onError = erreurs.add;
    final defauts = <String>[];
    var nbEcrans = 0;

    void releve(String route, String taille) {
      final vus = <String>{};
      // erreurs en cascade (arbre de rendu déjà cassé) : gardées seulement
      // si elles sont seules
      final primaires = erreurs.where((e) => !_secondaire(e)).toList();
      for (final e in primaires.isEmpty ? erreurs : primaires) {
        final r = _resume(e);
        if (vus.add(r)) {
          defauts.add('$route\t$taille\t$r');
          // ignore: avoid_print
          print('DEFAUT_AFFICHAGE\t${plateforme.name}\t$route\t$taille\t$r');
        }
      }
      erreurs.clear();
    }

    try {
      tester.view.physicalSize = tailles.values.first;
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('fr'), Locale('en')],
          path: 'assets/translations',
          assetLoader: const HybridAssetLoader(),
          fallbackLocale: const Locale('fr'),
          startLocale: const Locale('fr'),
          useOnlyLangCode: true,
          saveLocale: false,
          child: const TutoDeCodeApp(),
        ),
      );
      await _attendreChargement(tester);
      expect(AppNavigator.state, isNotNull,
          reason: 'application non affichée (traductions non chargées ?)');

      for (final entree in tailles.entries) {
        final taille = entree.value;
        final nomTaille =
            '${entree.key} ${taille.width.toInt()}x${taille.height.toInt()}';
        tester.view.physicalSize = taille;
        for (final route in routes) {
          AppNavigator.state!.popUntil((r) => r.isFirst);
          await tester.pump(const Duration(milliseconds: 400));
          erreurs.clear(); // défauts de l'écran précédent déjà relevés
          if (route != '/') unawaited(AppNavigator.state!.pushNamed(route));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          await _attendreChargement(tester);
          await tester.pump(const Duration(milliseconds: 300));
          releve(route, nomTaille);
          nbEcrans++;
        }
      }
      AppNavigator.state!.popUntil((r) => r.isFirst);
      // démonte l'app pour arrêter minuteries et animations
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      erreurs.clear();
    } finally {
      FlutterError.onError = ancien;
      debugDefaultTargetPlatformOverride = null;
    }

    // ignore: avoid_print
    print('ECRANS_TESTES\t${plateforme.name}\t$nbEcrans');
    if (defauts.isNotEmpty) {
      fail('${defauts.length} défaut(s) d\'affichage (${plateforme.name}) :\n'
          '${defauts.map((l) => '  - $l').join('\n')}');
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}

/// flutter_secure_storage passe par un canal de plateforme absent en test :
/// réponses vides pour que les écrans s'ouvrent.
class FlutterSecureStoragePlatformMock {
  static void installer() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final canal in [
      'plugins.it_nomads.com/flutter_secure_storage',
      'plugins.flutter.io/path_provider',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(canal), (call) async {
        switch (call.method) {
          case 'readAll':
            return <String, String>{};
          case 'containsKey':
            return false;
          case 'getApplicationDocumentsDirectory':
          case 'getApplicationSupportDirectory':
          case 'getTemporaryDirectory':
          case 'getApplicationCacheDirectory':
            return Directory.systemTemp.createTempSync('t2d_affichage').path;
          default:
            return null;
        }
      });
    }
  }
}
