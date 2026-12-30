// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>

// The NOC dashboard, the admin screen and the tool explainer header follow the
// active locale. English expectations come from assets/translations/en.tdc,
// so that wording changes do not break the test; French expectations are
// today's French text, verbatim.

import 'dart:io';

// Localization/Translations are not exported publicly (see CODING_STANDARDS §4).
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/admin/screens/admin_screen.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';
import 'package:tutodecode/features/home/screens/dashboard_screen.dart';
import 'package:tutodecode/features/tools/screens/ip_calc_screen.dart';

const _dir = 'assets/translations';
const _sources = [
  'lib/features/home/screens/dashboard_screen.dart',
  'lib/features/admin/screens/admin_screen.dart',
  'lib/core/widgets/tdc_widgets.dart',
];
const _groups = ['dashboard', 'admin', 'widgets'];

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

// French text of the dashboard rendered by these tests (desktop layout,
// Ghost Link stopped, Ollama not reachable).
const _frDashboard = <String>[
  'Network Operations Center',
  'Diagnostic en Temps Réel',
  'CPU Load',
  'RAM Usage',
  'AI Models',
  '0 actifs',
  'États des Services',
  'Ollama API',
  'Ghost Link',
  'Inactif',
  'Local Storage',
  'OK',
  'ERR',
  'Sessions Récentes',
  'Connexion établie',
  '2m',
  'Ollama',
  'Génération Phi-3',
  '15m',
  'Outils Rapides',
  'Nettoyer /tmp',
  'Logs Système',
];

const _frSnack = 'Simulation: Nettoyage du répertoire /tmp effectué.';
const _frLogsDialog = <String>['Logs Système (Simulation)', 'Fermer'];

const _frAdmin = <String>[
  'Network Controller Plan',
  'Panneau d\'administration',
  'Broadcast control (simulation)',
  'Diffuser un message d\'urgence sur tous les nœuds',
];

const _frExplainer = 'COMMENT ÇA FONCTIONNE ?';

// Rendered strings that are the same in both locales: fake durations.
const _sameInEn = {'2m', '15m'};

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
/// identical (e.g. "CPU Load", "Ghost Link") are skipped.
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

Future<ShellProvider> _pump(WidgetTester tester, Widget screen,
    {List<ChangeNotifierProvider> extra = const []}) async {
  tester.view.physicalSize = const Size(1400, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final shell = ShellProvider();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<ShellProvider>.value(value: shell),
      ...extra,
    ],
    child: MaterialApp(theme: buildAppTheme(), home: Scaffold(body: screen)),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return shell;
}

Future<ShellProvider> _pumpDashboard(WidgetTester tester) => _pump(
      tester,
      const DashboardScreen(),
      extra: [
        ChangeNotifierProvider<GhostLinkService>.value(
            value: GhostLinkService()),
      ],
    );

/// Disposes the screen so that the dashboard's periodic timer stops.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
}

Future<void> _tap(WidgetTester tester, String label) async {
  final f = find.text(label);
  await tester.ensureVisible(f.first);
  await tester.tap(f.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Zero Network on: OllamaService.checkStatus stops before any HTTP call.
    SharedPreferences.setMockInitialValues({'zero_network_mode': true});
  });

  tearDown(() => _useLocale('fr'));

  group('keys', () {
    final used = <String>{};
    for (final path in _sources) {
      final src = File(path).readAsStringSync();
      used.addAll(RegExp(r"'((?:dashboard|admin|widgets|menu)\.[a-z0-9_.]+)'"
              r'\s*\.(?:tr|plural)\(')
          .allMatches(src)
          .map((m) => m.group(1)!));
    }

    test('the three files use dashboard/admin/widgets keys', () {
      for (final g in _groups) {
        expect(used.where((k) => k.startsWith('$g.')), isNotEmpty,
            reason: 'no $g.* key used');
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

    test('every used key exists in fr and en with the same placeholders', () {
      for (final key in used) {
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
    });

    test('en has every key of the new groups and nothing more', () {
      Set<String> flat(Object? node, String prefix) {
        if (node is! Map) return {prefix};
        return {
          for (final e in node.entries)
            ...flat(e.value, prefix.isEmpty ? e.key : '$prefix.${e.key}')
        };
      }

      for (final g in _groups) {
        expect(_fr[g], isA<Map>(), reason: 'fr.tdc lacks group $g');
        expect(flat(_en[g], g), flat(_fr[g], g), reason: 'group $g');
      }
    });

    test('counts go through plural forms', () {
      _useLocale('fr');
      expect('dashboard.stats.models_active'.plural(3), '3 actifs');
      expect('dashboard.services.peers'.plural(1), '1 pair(s)');
      expect('dashboard.services.peers'.plural(4), '4 pair(s)');
      _useLocale('en');
      expect('dashboard.services.peers'.plural(1), '1 peer');
      expect('dashboard.services.peers'.plural(4), '4 peers');
    });
  });

  group('en', () {
    setUp(() => _useLocale('en'));

    testWidgets('dashboard', (tester) async {
      final shell = await _pumpDashboard(tester);
      expect(shell.title, _enValue('dashboard.shell_title'));
      expect(find.text(_enValue('dashboard.title')), findsOneWidget);
      expect(
          find.text(_enValue('dashboard.services.inactive')), findsOneWidget);
      expect(find.text(_enValue('dashboard.tools.title')), findsOneWidget);
      _expectNoFrench(_frDashboard);

      await _tap(tester, _enValue('dashboard.tools.clean_tmp'));
      expect(find.text(_enValue('dashboard.tools.clean_tmp_done')),
          findsOneWidget);
      _expectNoFrench([_frSnack]);

      await _tap(tester, _enValue('dashboard.tools.system_logs'));
      expect(find.text(_enValue('dashboard.tools.logs_title')), findsOneWidget);
      _expectNoFrench(_frLogsDialog);
      await _tap(tester, _enValue('dashboard.tools.close'));
      expect(find.text(_enValue('dashboard.tools.logs_title')), findsNothing);
      await _unmount(tester);
    });

    testWidgets('admin', (tester) async {
      final shell = await _pump(tester, const AdminScreen());
      expect(shell.title, _enValue('admin.shell_title'));
      expect(find.text(_enValue('admin.title')), findsOneWidget);
      expect(find.text(_enValue('admin.broadcast.subtitle')), findsOneWidget);
      _expectNoFrench(_frAdmin);
    });

    testWidgets('tool explainer header', (tester) async {
      await _pump(tester, const IPCalcScreen());
      expect(find.text(_enValue('widgets.tool_header.how_it_works')),
          findsOneWidget);
      _expectNoFrench([_frExplainer]);
    });
  });

  group('fr', () {
    setUp(() => _useLocale('fr'));

    testWidgets('dashboard', (tester) async {
      final shell = await _pumpDashboard(tester);
      expect(shell.title, 'NOC Dashboard');
      _expectFrench(_frDashboard);

      await _tap(tester, 'Nettoyer /tmp');
      _expectFrench([_frSnack]);

      await _tap(tester, 'Logs Système');
      _expectFrench(_frLogsDialog);
      await _tap(tester, 'Fermer');
      expect(find.text('Logs Système (Simulation)'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('admin', (tester) async {
      final shell = await _pump(tester, const AdminScreen());
      expect(shell.title, 'Administration');
      _expectFrench(_frAdmin);
    });

    testWidgets('tool explainer header', (tester) async {
      await _pump(tester, const IPCalcScreen());
      _expectFrench([_frExplainer]);
    });
  });
}
