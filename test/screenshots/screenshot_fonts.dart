// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Loads the app font and Material icons so screenshots taken in
// `flutter test` show real text instead of the test box font.

import 'dart:io';

import 'package:flutter/services.dart';

Future<void> _load(String family, Iterable<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader
        .addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

Future<void> loadScreenshotFonts() async {
  final aileron = [
    for (final f in Directory('assets/fonts').listSync())
      if (f.path.contains('Aileron-') && !f.path.contains('Italic')) f.path,
  ];
  for (final family in ['Aileron', 'Roboto', 'monospace']) {
    await _load(family, aileron);
  }
  // flutter_tester lives in <sdk>/bin/cache/artifacts/engine/<platform>/.
  final cache = File(Platform.resolvedExecutable).parent.parent.parent.parent;
  await _load('MaterialIcons',
      ['${cache.path}/artifacts/material_fonts/MaterialIcons-Regular.otf']);
}
