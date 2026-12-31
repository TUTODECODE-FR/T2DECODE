// SPDX-License-Identifier: GPL-3.0-only
//
// Ghost Link room password: the key button works in the bar of the app, which
// main.dart puts above the Navigator (MaterialApp.builder).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/search_provider.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/ghost_link/screens/ghost_link_screen.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';
import 'package:tutodecode/widgets/app_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async => null,
    );
  });

  testWidgets('the key button opens the room password', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gl = GhostLinkService();
    // The TCP port is fixed: another test file may hold it for a while.
    await tester.runAsync(() async {
      for (var i = 0; i < 120 && !await gl.start(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    });
    addTearDown(() => tester.runAsync(() => gl.stop()));
    expect(gl.isRunning, isTrue);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SearchProvider()),
          ChangeNotifierProvider(create: (_) => CoursesProvider()),
          ChangeNotifierProvider(create: (_) => ShellProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider.value(value: gl),
        ],
        child: MaterialApp(
          // As in main.dart: the bar is not below the Navigator.
          builder: (context, child) => Overlay(
            initialEntries: [
              OverlayEntry(builder: (_) => AppShell(child: child!)),
            ],
          ),
          home: const GhostLinkScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byIcon(Icons.key));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('Mot de passe du salon'), findsOneWidget);
    expect(find.text(gl.roomPassword), findsOneWidget);
  });
}
