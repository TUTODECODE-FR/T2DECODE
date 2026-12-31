// SPDX-License-Identifier: GPL-3.0-only
// Vérifie les traductions de l'interface livrées avec l'app
// (assets/translations/<code>.tdc) : lisibles, complètes, sans clé inconnue,
// mêmes variables ({}, {name}) que le français.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/localization/locale_discovery.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';

const _dir = 'assets/translations';
const _pluralForms = {'zero', 'one', 'two', 'few', 'many', 'other'};
final _variable = RegExp(r'\{[A-Za-z_]*\}');

bool _isPlural(Map<String, dynamic> m) =>
    m.isNotEmpty && m.keys.every(_pluralForms.contains);

Map<String, dynamic> _load(String code) =>
    TdcDslParser.parseTranslations(File('$_dir/$code.tdc').readAsStringSync());

Set<String> _vars(Object? v) => v is String
    ? _variable.allMatches(v).map((m) => m[0]!).toSet()
    : (v as Map).values.expand(_vars).toSet();

/// Compares [lang] with the French reference [ref]; returns the problems.
List<String> _compare(Map<String, dynamic> ref, Map<String, dynamic> lang,
    [String path = '']) {
  final problems = <String>[];
  for (final key in ref.keys) {
    final at = path.isEmpty ? key : '$path.$key';
    final r = ref[key];
    final l = lang[key];
    if (l == null) {
      problems.add('clé absente : $at');
    } else if (r is Map<String, dynamic> && _isPlural(r)) {
      if (l is! Map<String, dynamic> || !_isPlural(l) || l['other'] == null) {
        problems.add('pluriel attendu (au moins « other ») : $at');
      } else if (!_vars(l).containsAll(_vars(r))) {
        problems.add('variable perdue : $at');
      }
    } else if (r is Map<String, dynamic>) {
      if (l is! Map<String, dynamic>) {
        problems.add('bloc attendu : $at');
      } else {
        problems.addAll(_compare(r, l, at));
      }
    } else if (l is! String) {
      problems.add('texte attendu : $at');
    } else if (l.trim().isEmpty) {
      problems.add('texte vide : $at');
    } else if (!_vars(l).containsAll(_vars(r)) ||
        !_vars(r).containsAll(_vars(l))) {
      problems.add('variables différentes : $at (${_vars(r)} / ${_vars(l)})');
    }
  }
  for (final key in lang.keys) {
    if (!ref.containsKey(key)) {
      problems.add('clé inconnue : ${path.isEmpty ? key : '$path.$key'}');
    }
  }
  return problems;
}

void main() {
  final files = Directory(_dir).listSync().whereType<File>().toList();
  final codes = files
      .where((f) => f.path.endsWith('.tdc'))
      .map((f) => f.uri.pathSegments.last.replaceAll('.tdc', ''))
      .toList()
    ..sort();

  test('plus aucun fichier JSON : les traductions sont en .tdc', () {
    expect(files.where((f) => f.path.endsWith('.json')), isEmpty);
  });

  test('chaque langue livrée est proposée par l’app (kBuiltInLocales)', () {
    expect(kBuiltInLocales.map((l) => l.languageCode).toSet(), codes.toSet());
    expect(kBuiltInLocales.first.languageCode, 'fr');
  });

  final fr = _load('fr');
  for (final code in codes) {
    test('$code.tdc : en-tête, complet, mêmes variables que fr.tdc', () {
      final source = File('$_dir/$code.tdc').readAsStringSync();
      expect(source, contains('translations "$code" {'),
          reason: 'le bloc doit porter le code du fichier');
      expect(_compare(fr, _load(code)), isEmpty);
    });
  }

  group('parseTranslations', () {
    test('profondeur limitée à 16 groupes', () {
      String doc(int n) =>
          'translations "x" { ${'g { ' * (n - 1)}k: "v" ${'} ' * (n - 1)}}';
      expect(TdcDslParser.parseTranslations(doc(16)), isA<Map>());
      expect(
        () => TdcDslParser.parseTranslations(doc(17)),
        throwsFormatException,
      );
    });

    test('blocs imbriqués, échappements, clés entre guillemets', () {
      final t = TdcDslParser.parseTranslations('''
tdc-version: 2
type: translations
# commentaire
translations "xx" {
  app { title: "T2 \\"D\\"" }
  "clé libre": "a\\nb"
}
''');
      expect(t, {
        'app': {'title': 'T2 "D"'},
        'clé libre': 'a\nb',
      });
    });

    for (final bad in [
      'course "x" { }',
      'translations "x" { a: "1" ',
      'translations "x" { a: "1" a: "2" }',
      'translations "x" { a: [ "1" ] }',
      'translations "x" { a: "1" } reste',
    ]) {
      test('document mal formé refusé : $bad', () {
        expect(() => TdcDslParser.parseTranslations(bad),
            throwsA(isA<FormatException>()));
      });
    }
  });
}
