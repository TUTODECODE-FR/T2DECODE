// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// L'App Store refuse l'app si un cours ressemble à un programme : il classe les
// fichiers comme file(1), qui lit le début et cherche « def nom(...): » seul
// sur sa ligne. Un commentaire en fin de ligne suffit à l'éviter.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('aucun cours ne ressemble à un script Python ou à un exécutable', () {
    final pythonDef =
        RegExp(r'^[ \t]*def +[a-zA-Z_]\w*\([^)\n]*\):[ \t]*$', multiLine: true);
    final suspects = <String>[];
    for (final f in Directory('assets/courses')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.tdc'))) {
      final debut = f.readAsBytesSync().take(12288).toList();
      final texte = utf8.decode(debut, allowMalformed: true);
      if (texte.startsWith('#!') || pythonDef.hasMatch(texte)) {
        suspects.add(f.path);
      }
    }
    expect(suspects, isEmpty);
  });
}
