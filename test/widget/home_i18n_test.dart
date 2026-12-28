// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Home screen in English: no French interface text is left, and the category
// chips, whose ids are French, still filter.

import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/search_provider.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/ghost_link/service/ghost_link_service.dart';
import 'package:tutodecode/features/home/screens/home_screen.dart';

Map<String, dynamic> _load(String lang) =>
    jsonDecode(File('assets/translations/$lang.json').readAsStringSync())
        as Map<String, dynamic>;

void _use(String lang) => Localization.load(Locale(lang),
    translations: Translations(_load(lang)), ignorePluralRules: true);

/// Every text below [node], with its dotted key.
Map<String, String> _flatten(Object? node, [String prefix = '']) => {
      if (node is Map)
        for (final e in node.entries)
          ..._flatten(e.value, prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}')
      else if (node is String)
        prefix: node,
    };

Course _course(String id, String category, {int chapters = 2}) => Course(
      id: id,
      title: 'Course $id',
      description: '',
      level: 'beginner',
      duration: '1h',
      category: category,
      keywords: const [],
      chapters: [
        for (var i = 1; i <= chapters; i++)
          CourseChapter(
              id: 'c$i', title: 'Part $i', content: '', duration: '5min'),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({'security_updates': false});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async => null,
    );
  });
  tearDown(() => _use('fr'));

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => CoursesProvider.seeded([
              _course('a', 'network'),
              _course('b', 'linux', chapters: 1),
            ]),
          ),
          ChangeNotifierProvider(create: (_) => ShellProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => SearchProvider()),
          ChangeNotifierProvider.value(value: GhostLinkService()),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
  }

  Set<String> shown(WidgetTester tester) => {
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if (t.data != null) t.data!,
        for (final t in tester.widgetList<Tooltip>(find.byType(Tooltip)))
          if (t.message != null) t.message!,
      };

  testWidgets('no French text is left', (tester) async {
    _use('en');
    await pumpHome(tester);
    final texts = shown(tester);
    expect(texts, contains('Offline'));

    final en = _flatten(_load('en')).values.toSet();
    final frenchOnly = _flatten(_load('fr')).values.toSet().difference(en);
    expect(texts.intersection(frenchOnly), isEmpty);
    final french = RegExp(r'[À-ÿ]|\b(chapitre|parcours|cours|votre)s?\b',
        caseSensitive: false);
    expect(texts.where(french.hasMatch), isEmpty);
    expect(texts.where((t) => t.startsWith('home.')), isEmpty,
        reason: 'a key without a translation is shown as it is');
  });

  testWidgets('the NETWORK chip lists the network course', (tester) async {
    _use('en');
    await pumpHome(tester);
    final chip = find.widgetWithText(ChoiceChip, 'NETWORK');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump(const Duration(seconds: 2));
    final grid = find.byWidgetPredicate((w) =>
        w is GridView && w.childrenDelegate is SliverChildBuilderDelegate);
    expect(find.descendant(of: grid, matching: find.text('Course a')),
        findsOneWidget);
    expect(find.descendant(of: grid, matching: find.text('Course b')),
        findsNothing);
  });

  testWidgets('an empty category names the chip and leads back to all courses',
      (tester) async {
    _use('en');
    await pumpHome(tester);
    final chip = find.widgetWithText(ChoiceChip, 'INCIDENT MODE');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('No courses in the INCIDENT MODE category yet'),
        findsOneWidget);
    await tester.tap(find.text('Show all courses'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Course b'), findsWidgets);
  });
}
