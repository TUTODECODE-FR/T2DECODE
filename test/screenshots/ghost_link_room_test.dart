// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Ghost Link room password (#182): the key button opens a dialog that shows
// the room password as QR + text, and joining a room changes the password.
// Also renders docs/images/screenshots/ghost-link-salon.png with the app fonts.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/ghost_link/screens/ghost_link_screen.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';

import 'screenshot_fonts.dart';

const _size = Size(1280, 800);
final _root = GlobalKey();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async => null,
    );
    await loadScreenshotFonts();
  });

  testWidgets('room password: show QR, join a room', (tester) async {
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gl = GhostLinkService();
    // Le port TCP de Ghost Link est fixe : un autre fichier de test lancé en
    // parallèle peut l'occuper quelques secondes. On réessaie au lieu d'échouer.
    await tester.runAsync(() async {
      for (var i = 0; i < 120 && !await gl.start(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    });
    addTearDown(() => tester.runAsync(() => gl.stop()));
    expect(gl.isRunning, isTrue);
    final before = gl.roomPassword;

    final shell = ShellProvider();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: shell),
          ChangeNotifierProvider.value(value: gl),
        ],
        child: RepaintBoundary(
          key: _root,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            home: Consumer<ShellProvider>(
              builder: (context, s, _) => Scaffold(
                appBar: AppBar(actions: s.actions),
                body: const GhostLinkScreen(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byIcon(Icons.key));
    await tester.pump(); // starts the dialog route animation
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Mot de passe du salon'), findsOneWidget);
    expect(find.text(before), findsOneWidget);

    if (Platform.environment['T2D_SCREENSHOTS'] == '1') {
      // Boundary above MaterialApp: includes the dialog overlay.
      final boundary =
          tester.renderObject<RenderRepaintBoundary>(find.byKey(_root));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('docs/images/screenshots/ghost-link-salon.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await tester.enterText(find.byType(TextField), 'salle-partagee-42');
    await tester.runAsync(() async {
      await tester.tap(find.text('Rejoindre'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(gl.roomPassword, 'salle-partagee-42');
  });
}
