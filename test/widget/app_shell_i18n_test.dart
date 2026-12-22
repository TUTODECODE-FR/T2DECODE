// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>

// EN-001: the app shell (sidebar, header, drawer, search dialog, shell
// titles) follows the active locale. English expectations are read from
// assets/translations/en.json so that wording changes do not break the test;
// French expectations are today's French text, verbatim.

import 'dart:convert';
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
import 'package:tutodecode/core/navigation/nav_keys.dart';
import 'package:tutodecode/core/providers/search_provider.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/courses/screens/cheat_sheet_screen.dart';
import 'package:tutodecode/features/ghost_ai/providers/ai_tutor_provider.dart';
import 'package:tutodecode/features/roadmap/screens/roadmap_screen.dart';
import 'package:tutodecode/features/settings/screens/settings_screen.dart';
import 'package:tutodecode/features/tools/providers/phantom_provider.dart';
import 'package:tutodecode/widgets/app_shell.dart';

const _dir = 'assets/translations';

Map<String, dynamic> _load(String lang) =>
    jsonDecode(File('$_dir/$lang.json').readAsStringSync())
        as Map<String, dynamic>;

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

/// [override] is merged last, e.g. sentinel values that must reach the UI.
void _useLocale(String lang, {Map<String, dynamic>? override}) {
  final fr = _load('fr');
  var tree = lang == 'fr' ? fr : _merge(fr, _load(lang));
  if (override != null) tree = _merge(tree, override);
  Localization.load(Locale(lang), translations: Translations(tree));
}

final Map<String, dynamic> _en = _load('en');

/// Reads an English value from en.json; fails clearly if the key is missing.
String _enValue(String path) {
  Object? cur = _en;
  for (final part in path.split('.')) {
    if (cur is Map && cur.containsKey(part)) {
      cur = cur[part];
    } else {
      fail('en.json has no key "$path"');
    }
  }
  if (cur is! String) fail('en.json "$path" is not a string');
  return cur;
}

/// Reads a French value from fr.json; fails clearly if the key is missing.
String _frValue(String path) {
  Object? cur = _load('fr');
  for (final part in path.split('.')) {
    if (cur is Map && cur.containsKey(part)) {
      cur = cur[part];
    } else {
      fail('fr.json has no key "$path"');
    }
  }
  if (cur is! String) fail('fr.json "$path" is not a string');
  return cur;
}

/// Mirrors ignorePluralRules: true (0 -> zero, 1 -> one, else other).
String _enPlural(String path, int n) {
  final form = n == 0 ? 'zero' : (n == 1 ? 'one' : 'other');
  return _enValue('$path.$form');
}

// Every French string in the EN-001 inventory (app_shell.dart).
const _frInventory = <String>[
  'Accueil & Parcours',
  'Utilitaires & Réseau',
  'Fiches mémo synthétiques',
  'Calculs IP & CIDR',
  'Tuteur local (Ollama)',
  'Préférences & Modules',
  'Arborescence du cursus',
  'Simulateurs & Sandbox',
  'Chat & Messagerie P2P LAN',
  'Mises à jour de cours auto',
  'Ghost AI : Connecté à Ollama local',
  'Ghost AI : Hors-ligne (T2DECODE fonctionne 100% sans IA)',
  'T2C-Phantom : Terminal actif',
  'T2C-Phantom : Terminal local prêt',
  'Config IA',
  'Diagnostic',
  'Cours',
  'Retour',
  'Menu',
  'Rechercher',
  'Rechercher à nouveau',
  'Rechercher...',
  'Hors-ligne',
  'Hors-ligne : mode Zéro Réseau activé',
  'SOUVERAIN & AIR-GAPPED',
  'PROGRESSION',
  'Vérification…',
  'IA locale prête',
  'IA locale optionnelle',
  'Cliquer pour configurer Ollama',
  'Pages, cours ou commandes...',
  'FAVORIS',
  'HISTORIQUE',
  'PAGES',
  'RÉSULTATS',
  'Que cherchez-vous ?',
  'Pages, cours et commandes, hors-ligne.',
  'Essayez un mot plus court ou une de ces pistes.',
  'Ajouté aux favoris',
  'Retiré des favoris',
  'Retirer des favoris',
  'Ajouter aux favoris',
  'Accueil',
];

/// Asserts that no inventoried French string is shown as text or tooltip.
/// Strings whose English value is identical (e.g. "PAGES") are skipped.
void _expectNoFrench() {
  final enLeaves = <String>{};
  void collect(Object? node) {
    if (node is Map) {
      node.values.forEach(collect);
    } else if (node is String) {
      enLeaves.add(node);
    }
  }

  collect(_en);
  for (final s in _frInventory.where((s) => !enLeaves.contains(s))) {
    expect(find.text(s), findsNothing, reason: 'French text "$s" in en UI');
    expect(find.byTooltip(s), findsNothing,
        reason: 'French tooltip "$s" in en UI');
  }
  expect(find.textContaining(RegExp(r'\d+ sur \d+ chapitre')), findsNothing);
  expect(find.textContaining('modèle(s)'), findsNothing);
}

class _FakeAi extends ChangeNotifier implements AiTutorProvider {
  _FakeAi({this.checked = true, this.connected = false, this.models = 0});

  final bool checked;
  final bool connected;
  final int models;

  @override
  bool get hasCheckedOllama => checked;
  @override
  bool get isConnected => connected;
  @override
  List<String> get availableModels =>
      List<String>.generate(models, (i) => 'model$i');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePhantom extends ChangeNotifier implements PhantomProvider {
  _FakePhantom({this.running = false});

  final bool running;

  @override
  bool get hasChecked => true;
  @override
  bool get isRunning => running;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Course _course({int chapters = 2, String title = 'Linux 101'}) => Course(
      id: 'c1',
      title: title,
      description: 'Description',
      level: 'beginner',
      duration: '1h',
      category: 'LINUX',
      keywords: const [],
      chapters: List.generate(
        chapters,
        (i) => CourseChapter(
          id: 'ch$i',
          title: 'Chapitre $i',
          content: 'Contenu $i',
          duration: '5 min',
        ),
      ),
    );

class _Harness {
  _Harness({
    required this.shell,
    required this.courses,
    required this.search,
    required this.settings,
  });

  final ShellProvider shell;
  final CoursesProvider courses;
  final SearchProvider search;
  final SettingsProvider settings;
}

Future<_Harness> _pumpShell(
  WidgetTester tester, {
  required Size size,
  _FakeAi? ai,
  _FakePhantom? phantom,
  int chapters = 2,
  int done = 0,
  String courseTitle = 'Linux 101',
  bool zeroNetwork = true,
  String activeRoute = '/',
  bool showBackButton = false,
  bool initSearch = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({
    'zero_network_mode': zeroNetwork,
    'search_favorites': <String>['course:c1'],
    'search_history': <String>['ssh'],
  });

  final courses =
      CoursesProvider.seeded([_course(chapters: chapters, title: courseTitle)]);
  // Public provider API; seeded providers start with nothing completed.
  for (var i = 0; i < done; i++) {
    courses.toggleCompleted('c1', 'ch$i');
  }
  final search = SearchProvider();
  if (initSearch) {
    await tester.runAsync(() => search.init(courses));
  }
  final shell = ShellProvider()
    ..updateShell(showBackButton: showBackButton, activeRoute: activeRoute);
  final settings = SettingsProvider();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SearchProvider>.value(value: search),
        ChangeNotifierProvider<CoursesProvider>.value(value: courses),
        ChangeNotifierProvider<ShellProvider>.value(value: shell),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider<AiTutorProvider>.value(value: ai ?? _FakeAi()),
        ChangeNotifierProvider<PhantomProvider>.value(
            value: phantom ?? _FakePhantom()),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: AppShell(child: Container()),
      ),
    ),
  );
  // Let SettingsProvider read the mocked preferences.
  await tester.pump();
  await tester.pump();
  return _Harness(
      shell: shell, courses: courses, search: search, settings: settings);
}

const _wide = Size(1280, 900);
const _narrow = Size(420, 900);

/// The search dialog's ListTiles sit in a decorated Container without a
/// Material of their own, which Flutter reports in debug builds. That layout
/// predates EN-001 and is unrelated to i18n; only this report is tolerated.
Future<void> _tolerateListTileInkReport(Future<void> Function() body) async {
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

Future<void> _openDrawer(WidgetTester tester, String menuTooltip) async {
  await tester.tap(find.byTooltip(menuTooltip));
  await tester.pumpAndSettle();
}

Future<void> _query(WidgetTester tester, String q) async {
  await tester.enterText(find.byType(TextField), q);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      // Search history lives in secure storage.
      (MethodCall call) async => call.method == 'read' &&
              (call.arguments as Map)['key'] == 'search_history'
          ? jsonEncode(['ssh'])
          : null,
    );
  });

  tearDown(() => _useLocale('fr'));

  group('en', () {
    setUp(() => _useLocale('en'));

    testWidgets('wide sidebar: subtitles, status tooltips, badge, AI ready',
        (tester) async {
      await _pumpShell(tester,
          size: _wide,
          ai: _FakeAi(connected: true, models: 3),
          phantom: _FakePhantom(running: true));

      for (final id in [
        'home',
        'tools',
        'cheat_sheets',
        'netkit',
        'ai_chat',
        'settings',
        'roadmap',
        'lab',
        'ghost_link',
        'phantom',
      ]) {
        expect(find.text(_enValue('shell.nav.$id')), findsOneWidget,
            reason: 'shell.nav.$id');
      }
      expect(
          find.byTooltip(
              '${_enValue('menu.home')} — ${_enValue('shell.nav.home')}'),
          findsOneWidget);
      expect(find.byTooltip(_enValue('shell.status.ai_connected')),
          findsOneWidget);
      expect(find.byTooltip(_enValue('shell.status.phantom_running')),
          findsOneWidget);
      expect(find.text(_enValue('shell.sidebar.badge')), findsOneWidget);
      expect(find.text(_enValue('shell.sidebar.progress')), findsOneWidget);
      expect(find.text(_enValue('shell.ai.ready')), findsOneWidget);
      expect(find.text(_enPlural('shell.ai.models', 3).replaceAll('{}', '3')),
          findsOneWidget);
      expect(find.text(_enValue('shell.search.trigger')), findsOneWidget);
      expect(find.text(_enValue('shell.status.network_off')), findsOneWidget);
      _expectNoFrench();
      expect(tester.takeException(), isNull);
    });

    testWidgets('wide sidebar: AI offline, phantom ready, AI models 0/1/2',
        (tester) async {
      await _pumpShell(tester, size: _wide);
      expect(
          find.byTooltip(_enValue('shell.status.ai_offline')), findsOneWidget);
      expect(find.byTooltip(_enValue('shell.status.phantom_ready')),
          findsOneWidget);
      expect(find.text(_enValue('shell.ai.optional')), findsOneWidget);
      expect(find.text(_enValue('shell.ai.configure')), findsOneWidget);
      _expectNoFrench();

      for (final n in [0, 1, 2]) {
        await _pumpShell(tester,
            size: _wide, ai: _FakeAi(connected: true, models: n));
        expect(
            find.text(_enPlural('shell.ai.models', n).replaceAll('{}', '$n')),
            findsOneWidget,
            reason: 'shell.ai.models, $n');
        _expectNoFrench();
      }
    });

    testWidgets('wide sidebar: AI check pending', (tester) async {
      await _pumpShell(tester, size: _wide, ai: _FakeAi(checked: false));
      expect(find.text(_enValue('shell.ai.checking')), findsOneWidget);
      _expectNoFrench();
    });

    testWidgets('wide header: back tooltip and breadcrumbs', (tester) async {
      final h = await _pumpShell(tester,
          size: _wide, showBackButton: true, activeRoute: '/ai-config');
      expect(find.byTooltip(_enValue('shell.action.back')), findsOneWidget);
      // Breadcrumb root is the sidebar label (app_shell.dart `_menuHome`).
      expect(find.text(_enValue('menu.home')), findsOneWidget);
      expect(find.text(_enValue('shell.breadcrumb.ai_config')), findsOneWidget);

      h.shell.updateShell(showBackButton: true, activeRoute: '/dashboard');
      await tester.pump();
      expect(find.text(_enValue('shell.breadcrumb.dashboard')), findsOneWidget);

      h.shell.updateShell(showBackButton: true, activeRoute: '/chapter');
      await tester.pump();
      expect(find.text(_enValue('shell.breadcrumb.course')), findsOneWidget);
      _expectNoFrench();
    });

    for (final n in [0, 1, 2]) {
      testWidgets('sidebar progress plural, total $n', (tester) async {
        await _pumpShell(tester, size: _wide, chapters: n);
        final expected = _enPlural('shell.sidebar.chapters', n)
            .replaceAll('{done}', '0')
            .replaceAll('{total}', '$n');
        expect(find.text(expected), findsOneWidget);
        _expectNoFrench();
      });
    }

    for (final c in const [
      [1, 1],
      [1, 2],
      [2, 2],
    ]) {
      final done = c[0], total = c[1];
      testWidgets('sidebar progress plural, $done done of $total',
          (tester) async {
        await _pumpShell(tester, size: _wide, chapters: total, done: done);
        final expected = _enPlural('shell.sidebar.chapters', total)
            .replaceAll('{done}', '$done')
            .replaceAll('{total}', '$total');
        expect(find.text(expected), findsOneWidget);
        _expectNoFrench();
      });
    }

    testWidgets('narrow: app bar tooltips, drawer sidebar, home title',
        (tester) async {
      final h = await _pumpShell(tester, size: _narrow, activeRoute: '/tools');
      expect(find.byTooltip(_enValue('shell.action.menu')), findsOneWidget);
      expect(find.byTooltip(_enValue('shell.action.search')), findsOneWidget);
      expect(find.byTooltip(_enValue('shell.status.zero_network_on')),
          findsOneWidget);
      _expectNoFrench();

      // Bottom navigation "Home" resets the shell title (app_shell.dart).
      await tester.tap(find.text(_enValue('menu.home')).last);
      await tester.pump();
      expect(h.shell.title, _enValue('home.title'));

      await _openDrawer(tester, _enValue('shell.action.menu'));
      expect(find.text(_enValue('shell.nav.home')), findsOneWidget);
      expect(find.text(_enValue('shell.nav.phantom')), findsOneWidget);
      expect(find.text(_enValue('shell.sidebar.badge')), findsOneWidget);
      expect(find.text(_enValue('shell.ai.optional')), findsOneWidget);
      _expectNoFrench();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'search dialog: sections, history, favorites, no results',
        (tester) => _tolerateListTileInkReport(() async {
              await _pumpShell(tester,
                  size: _wide,
                  initSearch: true,
                  courseTitle: '${_enValue('menu.tools')} 101');
              await tester.tap(find.text(_enValue('shell.search.trigger')));
              await tester.pumpAndSettle();

              expect(find.text(_enValue('shell.search.hint')), findsOneWidget);
              expect(find.text(_enValue('shell.search.favorites')),
                  findsOneWidget);
              expect(
                  find.text(_enValue('shell.search.history')), findsOneWidget);
              expect(find.text(_enValue('shell.search.run')), findsOneWidget);
              expect(find.byTooltip(_enValue('shell.search.unfavorite')),
                  findsOneWidget);
              _expectNoFrench();

              await _query(tester, _enValue('menu.tools').toLowerCase());
              expect(find.text(_enValue('shell.search.pages')), findsOneWidget);
              expect(
                  find.text(_enValue('shell.search.results')), findsOneWidget);
              expect(find.byTooltip(_enValue('shell.search.favorite')),
                  findsWidgets);
              _expectNoFrench();

              await _query(tester, 'zzqxw');
              expect(
                  find.text(_enValue('shell.search.no_results')
                      .replaceAll('{query}', 'zzqxw')),
                  findsOneWidget);
              _expectNoFrench();
            }));

    test('ShellProvider.setActiveRoute("/") uses the home title', () {
      final shell = ShellProvider()
        ..setActiveRoute('/tools')
        ..setActiveRoute('/');
      expect(shell.title, _enValue('home.title'));
    });

    testWidgets('route observer sets the home title for "/"', (tester) async {
      final shell = ShellProvider();
      await tester.pumpWidget(ChangeNotifierProvider<ShellProvider>.value(
        value: shell,
        child: MaterialApp(
          navigatorKey: AppNavigator.key,
          navigatorObservers: [AppNavigator.observer],
          home: const SizedBox(),
        ),
      ));
      await tester.pump();
      expect(shell.title, _enValue('home.title'));
    });

    group('top-level screen titles match the sidebar labels', () {
      // Sentinels: the en values equal the old hard-coded text for two of
      // these titles, so only a sentinel proves the key is used.
      const sentinels = {
        'cheat_sheets': 'CS',
        'roadmap': 'RM',
        'settings': 'ST'
      };
      setUp(() => _useLocale('en', override: {'menu': sentinels}));

      Future<ShellProvider> pumpScreen(WidgetTester tester, Widget screen,
          {required bool withSettings}) async {
        tester.view.physicalSize = _wide;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final shell = ShellProvider();
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<ShellProvider>.value(value: shell),
            ChangeNotifierProvider<CoursesProvider>.value(
                value: CoursesProvider.seeded([_course()])),
            if (withSettings)
              ChangeNotifierProvider<SettingsProvider>(
                  create: (_) => SettingsProvider()),
          ],
          child:
              MaterialApp(theme: buildAppTheme(), home: Scaffold(body: screen)),
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        return shell;
      }

      testWidgets('Cheat Sheets', (tester) async {
        final shell = await pumpScreen(tester, const CheatSheetScreen(),
            withSettings: false);
        expect(shell.title, sentinels['cheat_sheets']);
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('Roadmap', (tester) async {
        final shell = await pumpScreen(tester, const RoadmapScreen(),
            withSettings: false);
        expect(shell.title, sentinels['roadmap']);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('Settings', (tester) async {
        final prev = HttpOverrides.current;
        HttpOverrides.global = _RefusedHttpOverrides();
        addTearDown(() => HttpOverrides.global = prev);
        final shell = await pumpScreen(tester, const SettingsScreen(),
            withSettings: true);
        expect(shell.title, sentinels['settings']);
        await tester.pumpWidget(const SizedBox());
      });
    });
  });

  group('fr (today\'s text, verbatim)', () {
    setUp(() => _useLocale('fr'));

    testWidgets('wide sidebar, header and status texts', (tester) async {
      await _pumpShell(tester,
          size: _wide,
          ai: _FakeAi(connected: true, models: 3),
          phantom: _FakePhantom(running: true),
          showBackButton: true,
          activeRoute: '/ai-config');
      for (final s in [
        'Accueil & Parcours',
        'Utilitaires & Réseau',
        'Fiches mémo synthétiques',
        'Calculs IP & CIDR',
        'Tuteur local (Ollama)',
        'Préférences & Modules',
        'Arborescence du cursus',
        'Simulateurs & Sandbox',
        'Chat & Messagerie P2P LAN',
        'Mises à jour de cours auto',
        'SOUVERAIN & AIR-GAPPED',
        'PROGRESSION',
        'IA locale prête',
        '3 modèle(s)',
        'Rechercher...',
        'Hors-ligne',
        'Accueil',
        'Config IA',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.byTooltip('Accueil — Accueil & Parcours'), findsOneWidget);
      expect(
          find.byTooltip('Ghost AI : Connecté à Ollama local'), findsOneWidget);
      expect(find.byTooltip('T2C-Phantom : Terminal actif'), findsOneWidget);
      expect(find.byTooltip('Retour'), findsOneWidget);
    });

    testWidgets('wide: offline / ready / pending / models 0/1/2 / breadcrumbs',
        (tester) async {
      final h = await _pumpShell(tester,
          size: _wide, showBackButton: true, activeRoute: '/dashboard');
      expect(
          find.byTooltip(
              'Ghost AI : Hors-ligne (T2DECODE fonctionne 100% sans IA)'),
          findsOneWidget);
      expect(
          find.byTooltip('T2C-Phantom : Terminal local prêt'), findsOneWidget);
      expect(find.text('IA locale optionnelle'), findsOneWidget);
      expect(find.text('Cliquer pour configurer Ollama'), findsOneWidget);
      expect(find.text('Diagnostic'), findsOneWidget);
      h.shell.updateShell(showBackButton: true, activeRoute: '/chapter');
      await tester.pump();
      expect(find.text('Cours'), findsOneWidget);

      await _pumpShell(tester, size: _wide, ai: _FakeAi(checked: false));
      expect(find.text('Vérification…'), findsOneWidget);

      for (final n in [0, 1, 2]) {
        await _pumpShell(tester,
            size: _wide, ai: _FakeAi(connected: true, models: n));
        expect(find.text('$n modèle(s)'), findsOneWidget);
      }
    });

    for (final entry in {
      0: '0 sur 0 chapitre',
      1: '0 sur 1 chapitre',
      2: '0 sur 2 chapitres',
    }.entries) {
      testWidgets('sidebar progress, total ${entry.key}', (tester) async {
        await _pumpShell(tester, size: _wide, chapters: entry.key);
        expect(find.text(entry.value), findsOneWidget);
      });
    }

    for (final c in const [
      [1, 1, '1 sur 1 chapitre'],
      [1, 2, '1 sur 2 chapitres'],
      [2, 2, '2 sur 2 chapitres'],
    ]) {
      final done = c[0] as int, total = c[1] as int, text = c[2] as String;
      testWidgets('sidebar progress, $done done of $total', (tester) async {
        await _pumpShell(tester, size: _wide, chapters: total, done: done);
        expect(find.text(text), findsOneWidget);
      });
    }

    testWidgets('narrow: app bar tooltips, drawer, home title', (tester) async {
      final h = await _pumpShell(tester, size: _narrow, activeRoute: '/tools');
      expect(find.byTooltip('Menu'), findsOneWidget);
      expect(find.byTooltip('Rechercher'), findsOneWidget);
      expect(find.byTooltip('Hors-ligne : mode Zéro Réseau activé'),
          findsOneWidget);

      await tester.tap(find.text('Accueil').last);
      await tester.pump();
      expect(h.shell.title, 'Accueil');

      await _openDrawer(tester, 'Menu');
      expect(find.text('Accueil & Parcours'), findsOneWidget);
      expect(find.text('SOUVERAIN & AIR-GAPPED'), findsOneWidget);
      expect(find.text('0 sur 2 chapitres'), findsOneWidget);
    });

    testWidgets(
        'search dialog',
        (tester) => _tolerateListTileInkReport(() async {
              await _pumpShell(tester,
                  size: _wide, initSearch: true, courseTitle: 'Outils 101');
              await tester.tap(find.text('Rechercher...'));
              await tester.pumpAndSettle();
              expect(find.text('Pages, cours ou commandes...'), findsOneWidget);
              expect(find.text('FAVORIS'), findsOneWidget);
              expect(find.text('HISTORIQUE'), findsOneWidget);
              expect(find.text('Rechercher à nouveau'), findsOneWidget);
              expect(find.byTooltip('Retirer des favoris'), findsOneWidget);

              await _query(tester, 'outils');
              expect(find.text('PAGES'), findsOneWidget);
              expect(find.text('RÉSULTATS'), findsOneWidget);
              expect(find.byTooltip('Ajouter aux favoris'), findsWidgets);

              await _query(tester, 'zzqxw');
              expect(find.text('Rien trouvé pour « zzqxw »'), findsOneWidget);
            }));

    test('ShellProvider.setActiveRoute("/") title', () {
      final shell = ShellProvider()
        ..setActiveRoute('/tools')
        ..setActiveRoute('/');
      expect(shell.title, 'Accueil');
    });

    testWidgets('same-spelled labels: sidebar caps, header, shortcut',
        (tester) async {
      await _pumpShell(tester, size: _wide);
      for (final s in [
        'ACCUEIL',
        'OUTILS',
        'CHEAT SHEETS',
        'NETKIT',
        'GHOST AI',
        'PARAMÈTRES',
        'ROADMAP',
        'T2C LAB',
        'GHOST LINK',
        'T2C-PHANTOM',
        'TUTODECODE / T2DECODE',
        '⌘K',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.byTooltip('T2C-Phantom — Mises à jour de cours auto'),
          findsOneWidget);
      expect(ShellProvider().title, 'T2DECODE');
    });

    testWidgets(
        'search dialog: result kinds',
        (tester) => _tolerateListTileInkReport(() async {
              await _pumpShell(tester,
                  size: _wide, initSearch: true, courseTitle: 'Outils 101');
              await tester.tap(find.text('Rechercher...'));
              await tester.pumpAndSettle();
              await _query(tester, 'outils');
              expect(find.text('COURSE'), findsOneWidget);
              expect(find.text('CHAPTER'), findsWidgets);
            }));
  });

  // EN-011: texts spelled the same in FR and EN still go through a key, so
  // that other locales can translate them.
  group('same-spelled labels are keyed', () {
    const navIds = [
      'home',
      'tools',
      'cheat_sheets',
      'netkit',
      'ai_chat',
      'settings',
      'roadmap',
      'lab',
      't2net',
      'ghost_link',
      'phantom',
    ];
    // French value of each new key = the text shown before the fix.
    const frOld = {
      'menu.phantom': 'T2C-Phantom',
      'app.title': 'T2DECODE',
      'shell.search.shortcut': '⌘K',
      'shell.search.kind_course': 'COURSE',
      'shell.search.kind_chapter': 'CHAPTER',
      'shell.search.kind_cheat': 'CHEAT',
      'shell.sidebar_label.home': 'ACCUEIL',
      'shell.sidebar_label.tools': 'OUTILS',
      'shell.sidebar_label.cheat_sheets': 'CHEAT SHEETS',
      'shell.sidebar_label.netkit': 'NETKIT',
      'shell.sidebar_label.ai_chat': 'GHOST AI',
      'shell.sidebar_label.settings': 'PARAMÈTRES',
      'shell.sidebar_label.roadmap': 'ROADMAP',
      'shell.sidebar_label.lab': 'T2C LAB',
      'shell.sidebar_label.ghost_link': 'GHOST LINK',
      'shell.sidebar_label.phantom': 'T2C-PHANTOM',
    };

    test('every key exists in fr and en; fr equals the old text', () {
      frOld.forEach((key, old) {
        expect(_frValue(key), old, reason: key);
        expect(_enValue(key), isNotEmpty, reason: key);
      });
    });

    // Lower-case markers also prove that no .toUpperCase() is applied.
    final override = <String, dynamic>{
      'app': {'title': 'mk-app'},
      'menu': {'phantom': 'mk-phantom'},
      'shell': {
        'search': {
          'shortcut': 'mk-shortcut',
          'kind_course': 'mk-course',
          'kind_chapter': 'mk-chapter',
        },
        'sidebar_label': {for (final id in navIds) id: 'mk-$id'},
      },
    };

    setUp(() => _useLocale('en', override: override));

    testWidgets('sidebar labels, header and shortcut use the keys',
        (tester) async {
      await _pumpShell(tester, size: _wide);
      for (final id in navIds) {
        expect(find.text('mk-$id'), findsOneWidget, reason: id);
      }
      expect(find.byTooltip('mk-phantom — ${_enValue('shell.nav.phantom')}'),
          findsOneWidget);
      expect(find.text('TUTODECODE / mk-app'), findsOneWidget);
      expect(find.text('mk-shortcut'), findsOneWidget);
      for (final raw in ['T2C-Phantom', 'T2DECODE', '⌘K', 'T2C-PHANTOM']) {
        expect(find.text(raw), findsNothing, reason: raw);
      }
    });

    testWidgets(
        'search results show the kind label, not the raw id',
        (tester) => _tolerateListTileInkReport(() async {
              await _pumpShell(tester,
                  size: _wide,
                  initSearch: true,
                  courseTitle: '${_enValue('menu.tools')} 101');
              await tester.tap(find.text(_enValue('shell.search.trigger')));
              await tester.pumpAndSettle();
              await _query(tester, _enValue('menu.tools').toLowerCase());
              expect(find.text('mk-course'), findsOneWidget);
              expect(find.text('mk-chapter'), findsWidgets);
              expect(find.text('COURSE'), findsNothing);
              expect(find.text('CHAPTER'), findsNothing);
            }));

    test('ShellProvider default title resolves lazily from app.title', () {
      _useLocale('fr');
      final shell = ShellProvider();
      // Built under fr, read under the override: not frozen at construction.
      _useLocale('en', override: override);
      expect(shell.title, 'mk-app');
      shell.updateShell(title: 'Custom');
      expect(shell.title, 'Custom');
      shell
        ..setActiveRoute('/tools')
        ..setActiveRoute('/');
      expect(shell.title, _enValue('home.title'));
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
