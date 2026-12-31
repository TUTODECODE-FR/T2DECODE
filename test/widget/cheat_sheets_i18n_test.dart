// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>

// EN-003a: the cheat sheet list and detail screens follow the active locale
// (screen chrome only; the cheat sheet content stays as it is). English
// expectations come from assets/translations/en.tdc, so that wording changes
// do not break the test; French expectations are today's French text,
// verbatim.

import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart' show plural;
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
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/widgets/skeleton.dart';
import 'package:tutodecode/features/courses/screens/cheat_sheet_detail_screen.dart';
import 'package:tutodecode/features/courses/screens/cheat_sheet_screen.dart';

const _dir = 'assets/translations';
const _sources = [
  'lib/features/courses/screens/cheat_sheet_screen.dart',
  'lib/features/courses/screens/cheat_sheet_detail_screen.dart',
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

/// Mirrors ignorePluralRules: true (0 -> zero, 1 -> one, else other).
String _enPlural(String path, int n) {
  final form = n == 0 ? 'zero' : (n == 1 ? 'one' : 'other');
  return _enValue('$path.$form').replaceAll('{}', '$n');
}

// French chrome of the list screen (category ids that are also labels are
// listed separately below).
const _frList = <String>[
  'Normal',
  'Prudence',
  'Critique',
  'Rechercher une commande...',
];

// Chip labels that must change in English; the other chips (Red Team, Blue
// Team, Cloud, LINUX, WINDOWS, DOCKER, GIT) read the same in both locales.
const _frChips = <String>['TOUT', 'SÉCURITÉ', 'RÉSEAU', 'Admin Sys'];

const _frDetail = <String>[
  'DESCRIPTION',
  'OPTIONS COMMUNES',
  "EXEMPLES D'USAGE",
  'RÉFÉRENCE TECHNIQUE',
  'terminal — bash',
  'Argument',
  'Description',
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

/// Asserts that none of [french] is shown as text or tooltip. Strings whose
/// English value is identical (e.g. "Normal") are skipped.
void _expectNoFrench(Iterable<String> french) {
  for (final s in french.where((s) => !_enLeaves.contains(s))) {
    expect(find.text(s, skipOffstage: false), findsNothing,
        reason: 'French text "$s" in en UI');
    expect(find.byTooltip(s), findsNothing,
        reason: 'French tooltip "$s" in en UI');
  }
}

void _expectFrench(Iterable<String> french) {
  for (final s in french) {
    expect(find.text(s, skipOffstage: false), findsWidgets,
        reason: 'missing French text "$s"');
  }
}

CheatSheetEntry _entry({int danger = 1}) => CheatSheetEntry(
      command: 'ls -la',
      description: 'Lister les fichiers',
      category: 'Admin Sys',
      detailedExplanation: 'Explication détaillée.',
      options: const ['-l : format long'],
      examples: const ['ls -la /tmp'],
      tableData: const [
        ['-a', 'tout']
      ],
      dangerLevel: danger,
    );

Future<void> _pumpList(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  // A string cached by an earlier test belongs to that test's fake-async
  // zone and never completes here.
  rootBundle.clear();
  await tester.pumpWidget(ChangeNotifierProvider<ShellProvider>(
    create: (_) => ShellProvider(),
    child: MaterialApp(
        theme: buildAppTheme(), home: const Scaffold(body: CheatSheetScreen())),
  ));
  // The repository reads the bundled cheat sheet assets (real async I/O).
  for (var i = 0;
      i < 50 && find.byType(SkeletonList).evaluate().isNotEmpty;
      i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  await tester.pump(const Duration(seconds: 1));
}

Future<ShellProvider> _pumpDetail(
    WidgetTester tester, CheatSheetEntry e) async {
  tester.view.physicalSize = const Size(1280, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final shell = ShellProvider();
  await tester.pumpWidget(ChangeNotifierProvider<ShellProvider>.value(
    value: shell,
    child: MaterialApp(
        theme: buildAppTheme(), home: CheatSheetDetailScreen(entry: e)),
  ));
  await tester.pump();
  return shell;
}

int _criticalCount() {
  var n = 0;
  for (final f in [
    'assets/cheat_sheets.json',
    'assets/netkit_cheat_sheets.json'
  ]) {
    for (final e in jsonDecode(File(f).readAsStringSync()) as List) {
      if ((e as Map)['dangerLevel'] == 3) n++;
    }
  }
  return n;
}

/// Entries of both bundled cheat sheet assets.
List<Map<String, dynamic>> _assetEntries() => [
      for (final f in [
        'assets/cheat_sheets.json',
        'assets/netkit_cheat_sheets.json'
      ])
        ...(jsonDecode(File(f).readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
    ];

int _totalCount() {
  var n = 0;
  for (final f in [
    'assets/cheat_sheets.json',
    'assets/netkit_cheat_sheets.json'
  ]) {
    n += (jsonDecode(File(f).readAsStringSync()) as List).length;
  }
  return n;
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
  });

  tearDown(() => _useLocale('fr'));

  group('keys', () {
    final used = <String>{};
    for (final path in _sources) {
      final src = File(path).readAsStringSync();
      used.addAll(RegExp(r"'(cheat_sheets\.[a-z0-9_.]+)'\s*\.(?:tr|plural)\(")
          .allMatches(src)
          .map((m) => m.group(1)!));
    }

    test('the two screens use cheat_sheets.* keys', () {
      expect(used, isNotEmpty);
    });

    Set<String> placeholders(Object? v) {
      final values = v is Map ? v.values.cast<String>() : [v as String];
      return {
        for (final s in values)
          ...RegExp(r'\{[a-z_]*\}').allMatches(s).map((m) => m.group(0)!)
      };
    }

    test('every used key exists in fr and en with the same placeholders', () {
      for (final key in used) {
        final fr = _at(_fr, key);
        final en = _at(_en, key);
        expect(fr, isNotNull, reason: 'fr.tdc lacks $key');
        expect(en, isNotNull, reason: 'en.tdc lacks $key');
        expect(en.runtimeType == String, fr.runtimeType == String,
            reason: 'plural/plain mismatch for $key');
        expect(placeholders(en), placeholders(fr),
            reason: 'placeholders differ for $key');
      }
    });

    test('en has every cheat_sheets.* key of fr and nothing more', () {
      Set<String> flat(Object? node, String prefix) {
        if (node is! Map) return {prefix};
        return {
          for (final e in node.entries)
            ...flat(e.value, prefix.isEmpty ? e.key : '$prefix.${e.key}')
        };
      }

      expect(flat(_en['cheat_sheets'], 'cheat_sheets'),
          flat(_fr['cheat_sheets'], 'cheat_sheets'));
    });

    test('counts: French text unchanged for 0, 1, 2 and 11', () {
      _useLocale('fr');
      for (final n in [0, 1, 2, 11]) {
        expect(
            plural('cheat_sheets.critical_banner', n),
            '$n commandes à bien comprendre avant de les lancer '
            '(repérées « Critique »).');
        expect(plural('cheat_sheets.total', n), ' / $n commandes');
      }
    });

    test('counts: English singular and plural', () {
      _useLocale('en');
      for (final n in [0, 1, 2]) {
        expect(plural('cheat_sheets.critical_banner', n),
            _enPlural('cheat_sheets.critical_banner', n));
        expect(plural('cheat_sheets.total', n),
            _enPlural('cheat_sheets.total', n));
      }
      expect(plural('cheat_sheets.total', 1),
          isNot(plural('cheat_sheets.total', 2).replaceAll('2', '1')));
    });
  });

  group('en', () {
    setUp(() => _useLocale('en'));

    testWidgets('list screen: stats, legend, banner, search, chips, cards',
        (tester) async {
      await _pumpList(tester);
      final total = _totalCount();
      expect(find.text(_enPlural('cheat_sheets.total', total)), findsOneWidget);
      expect(
          find.text(
              _enPlural('cheat_sheets.critical_banner', _criticalCount())),
          findsOneWidget);
      expect(find.text(_enValue('cheat_sheets.danger.caution')), findsWidgets);
      expect(find.text(_enValue('cheat_sheets.danger.critical')), findsWidgets);
      expect(find.text(_enValue('cheat_sheets.search_hint')), findsOneWidget);
      expect(find.text(_enValue('cheat_sheets.category.all')), findsOneWidget);
      expect(find.text(_enValue('cheat_sheets.category.security')),
          findsOneWidget);
      expect(
          find.text(_enValue('cheat_sheets.category.network')), findsOneWidget);
      expect(find.byTooltip(_enValue('cheat_sheets.copy')), findsWidgets);
      _expectNoFrench([..._frList, ..._frChips, 'Copier la commande']);
      expect(find.textContaining('commandes'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('chips keep filtering on ids', (tester) async {
      await _pumpList(tester);
      // "ALL" is the TOUT id: selecting it shows every entry again.
      await tester.tap(find.text(_enValue('cheat_sheets.category.network')));
      await tester.pump();
      await tester.tap(find.text(_enValue('cheat_sheets.category.all')));
      await tester.pump();
      expect(find.text(_enPlural('cheat_sheets.total', _totalCount())),
          findsOneWidget);
      expect(find.text('${_totalCount()}'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('empty search result', (tester) async {
      await _pumpList(tester);
      await tester.enterText(find.byType(TextField), 'zzqxw');
      // The empty state animates in.
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(_enValue('cheat_sheets.empty')), findsOneWidget);
      expect(find.text('Aucune commande trouvée'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    for (final level in [1, 2, 3]) {
      testWidgets('detail screen, danger level $level', (tester) async {
        final shell = await _pumpDetail(tester, _entry(danger: level));
        expect(shell.title, _enValue('cheat_sheets.detail.title'));
        expect(find.text(_enValue('cheat_sheets.detail.common_options')),
            findsOneWidget);
        final badge = {
          1: 'cheat_sheets.detail.level_safe',
          2: 'cheat_sheets.detail.level_caution',
          3: 'cheat_sheets.detail.level_critical',
        }[level]!;
        expect(find.text(_enValue(badge)), findsOneWidget);
        _expectNoFrench([..._frDetail, 'SÉCURISÉ', 'PRUDENCE', 'CRITIQUE']);
        expect(shell.title, isNot('Détails Commande'));
      });
    }
  });

  group('fr (today\'s text, verbatim)', () {
    setUp(() => _useLocale('fr'));

    testWidgets('list screen', (tester) async {
      await _pumpList(tester);
      _expectFrench([..._frList, ..._frChips]);
      expect(find.text(' / ${_totalCount()} commandes'), findsOneWidget);
      expect(
          find.text(
              '${_criticalCount()} commandes à bien comprendre avant de les '
              'lancer (repérées « Critique »).'),
          findsOneWidget);
      expect(find.byTooltip('Copier la commande'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('empty search result', (tester) async {
      await _pumpList(tester);
      await tester.enterText(find.byType(TextField), 'zzqxw');
      // The empty state animates in.
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Aucune commande trouvée'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    for (final entry in {1: 'SÉCURISÉ', 2: 'PRUDENCE', 3: 'CRITIQUE'}.entries) {
      testWidgets('detail screen, danger level ${entry.key}', (tester) async {
        final shell = await _pumpDetail(tester, _entry(danger: entry.key));
        expect(shell.title, 'Détails Commande');
        _expectFrench([..._frDetail, entry.value]);
      });
    }
  });

  // EN-011: texts spelled the same in FR and EN still go through a key, so
  // that other locales can translate them.
  group('same-spelled labels are keyed', () {
    // Chip ids that were shown as is -> key under cheat_sheets.category.
    const chipKeys = {
      'LINUX': 'linux',
      'WINDOWS': 'windows',
      'DOCKER': 'docker',
      'GIT': 'git',
    };
    // Category values of the bundled assets, shown raw in the card and
    // detail pills before the fix -> key under cheat_sheets.category.
    const assetKeys = {
      'Admin Sys': 'sysadmin',
      'Red Team': 'red_team',
      'Blue Team': 'blue_team',
      'Cloud': 'cloud',
      'Securite': 'security_entry',
      'Reseau': 'network_entry',
      'Git': 'git_entry',
      'Texte': 'text',
      'Diagnostic': 'diagnostic',
      'DIAGNOSTIC': 'diagnostic_caps',
      'DNS': 'dns',
      'Web': 'web',
      'Wireless': 'wireless',
      'WIRELESS': 'wireless_caps',
      'INTERFACE': 'interface',
      'ROUTING': 'routing',
      'PORTS': 'ports',
      'SCAN': 'scan',
    };
    final allKeys = {...chipKeys.values, ...assetKeys.values};
    // Lower-case markers: they replace the label and cannot be confused
    // with any category value.
    final markers = <String, dynamic>{
      'cheat_sheets': {
        'category': {for (final k in allKeys) k: 'mk-$k'}
      }
    };

    CheatSheetEntry withCategory(String category) => CheatSheetEntry(
          command: 'ls -la',
          description: 'Lister les fichiers',
          category: category,
        );

    test('every asset category value is mapped', () {
      expect(_assetEntries().map((e) => e['category'] as String).toSet(),
          assetKeys.keys.toSet());
    });

    test('every key exists in fr and en; fr equals the old text', () {
      for (final m in [chipKeys, assetKeys]) {
        m.forEach((old, k) {
          final key = 'cheat_sheets.category.$k';
          expect(_at(_fr, key), old, reason: key);
          expect(_at(_en, key), isA<String>(), reason: 'en.tdc lacks $key');
        });
      }
    });

    testWidgets('chips use the keys', (tester) async {
      _useLocale('en', override: markers);
      await _pumpList(tester);
      chipKeys.forEach((id, k) {
        expect(find.text('mk-$k'), findsOneWidget, reason: id);
        expect(find.text(id), findsNothing, reason: id);
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('card pill uses the key', (tester) async {
      _useLocale('en', override: markers);
      await _pumpList(tester);
      final command = _assetEntries()
          .firstWhere((e) => e['category'] == 'Texte')['command'] as String;
      await tester.enterText(find.byType(TextField), command);
      await tester.pump();
      expect(find.text('mk-text'), findsWidgets);
      expect(find.text('Texte'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    assetKeys.forEach((value, k) {
      testWidgets('detail pill "$value" uses the key', (tester) async {
        _useLocale('en', override: markers);
        await _pumpDetail(tester, withCategory(value));
        expect(find.text('mk-$k'), findsOneWidget);
        expect(find.text(value), findsNothing);
      });

      testWidgets('fr: detail pill "$value" is unchanged', (tester) async {
        _useLocale('fr');
        await _pumpDetail(tester, withCategory(value));
        expect(find.text(value), findsOneWidget);
      });
    });

    testWidgets('an unknown category is shown raw', (tester) async {
      _useLocale('en', override: markers);
      await _pumpDetail(tester, withCategory('Scénario perso'));
      expect(find.text('Scénario perso'), findsOneWidget);
    });

    testWidgets('fr: chips and card pills are unchanged', (tester) async {
      _useLocale('fr');
      await _pumpList(tester);
      for (final id in chipKeys.keys) {
        expect(find.text(id), findsOneWidget, reason: id);
      }
      final command = _assetEntries()
          .firstWhere((e) => e['category'] == 'Texte')['command'] as String;
      await tester.enterText(find.byType(TextField), command);
      await tester.pump();
      expect(find.text('Texte'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
