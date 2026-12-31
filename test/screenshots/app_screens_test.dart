// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Renders the main screens of the real app (TutoDeCodeApp) with the app fonts
// into docs/images/screenshots/ for docs/CAPTURES.md.
// Run: T2D_SCREENSHOTS=1 flutter test test/screenshots/
// Without T2D_SCREENSHOTS it only checks that each screen builds.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:tutodecode/core/localization/hybrid_asset_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/navigation/nav_keys.dart';
import 'package:tutodecode/main.dart';

import 'screenshot_fonts.dart';

const _size = Size(1440, 900);
final _root = GlobalKey();

const _screens = <String, String>{
  'accueil': '/',
  'outils': '/tools',
  'cheat-sheets': '/cheat-sheets',
  'lab': '/lab',
  'roadmap': '/roadmap',
  'chat-ia': '/ai',
  'parametres': '/settings',
  'ghost-link': '/ghost-link',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'security_updates': false});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final tmp = Directory.systemTemp.createTempSync('t2d-shots').path;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
    await EasyLocalization.ensureInitialized();
    await loadScreenshotFonts();
  });

  testWidgets('main screens', (tester) async {
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Real waits let asset and course loading (real async I/O) finish.
    Future<void> settle([int steps = 8]) async {
      for (var i = 0; i < steps; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: _root,
          child: EasyLocalization(
            supportedLocales: const [Locale('fr')],
            path: 'assets/translations',
            assetLoader: const HybridAssetLoader(),
            fallbackLocale: const Locale('fr'),
            useOnlyLangCode: true,
            child: const TutoDeCodeApp(),
          ),
        ),
      );
    });
    await settle(40);

    for (final e in _screens.entries) {
      unawaited(AppNavigator.state!.pushReplacementNamed(e.value));
      await settle();
      expect(tester.takeException(), isNull, reason: e.value);
      if (Platform.environment['T2D_SCREENSHOTS'] == '1') {
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(_root));
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('docs/images/screenshots/app-${e.key}.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    }
  });
}
