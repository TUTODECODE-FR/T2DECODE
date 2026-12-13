// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';

// Un fichier .tdc peut venir de l'extérieur (cours importés, TDC Studio) :
// une entrée malformée doit être refusée par une Exception, jamais faire
// planter l'app (RangeError, StackOverflowError, boucle infinie…).
void main() {
  const valide = '''
course "c" {
  title: "T"
  module "m" {
    title: """Texte
    sur deux lignes"""
  }
}
''';
  const morceaux = [
    'course',
    'module',
    'quiz',
    '"',
    '"""',
    "'''",
    '{',
    '}',
    ':',
    '\n',
    ' ',
    'title',
    'x',
    '#',
    '\\',
    '[',
    ']',
    ',',
    '1h',
    'é',
  ];

  void essaie(String src) {
    try {
      TdcDslParser.parse(src);
    } on Exception {
      // refus propre
    } on Error catch (e) {
      fail(
          'Plantage ${e.runtimeType} sur ${src.length} car. : ${src.length > 80 ? src.substring(0, 80) : src}');
    }
  }

  test('« [ » dans une clé : refus au lieu d\'une boucle infinie', () {
    expect(() => TdcDslParser.parse('course "c" {\n  ti[le: "T"\n}\n'),
        throwsA(isA<FormatException>()));
  });

  test('fuzz : troncatures du fichier valide', () {
    for (var i = 0; i <= valide.length; i++) {
      essaie(valide.substring(0, i));
    }
  });

  test('fuzz : 3000 fichiers aléatoires faits de mots du langage', () {
    final r = Random(42); // graine fixe : un échec se rejoue à l'identique
    for (var n = 0; n < 3000; n++) {
      final b = StringBuffer();
      for (var k = r.nextInt(40); k > 0; k--) {
        b.write(morceaux[r.nextInt(morceaux.length)]);
      }
      essaie(b.toString());
    }
  });

  test('fuzz : un octet changé dans le fichier valide', () {
    final r = Random(7);
    for (var n = 0; n < 2000; n++) {
      final i = r.nextInt(valide.length);
      essaie(
          valide.replaceRange(i, i + 1, morceaux[r.nextInt(morceaux.length)]));
    }
  });
}
