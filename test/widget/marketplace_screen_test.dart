// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/features/marketplace/marketplace_screen.dart';
import 'package:tutodecode/features/marketplace/marketplace_service.dart';

const _tdc = 'course "demo" { title: "Démo" }';

class _FakeService extends MarketplaceService {
  _FakeService() : super(proxyPort: 1);
  @override
  Future<List<MarketplaceEntry>> fetchIndex() async => [
        MarketplaceEntry.tryFromMap({
          'id': 'demo',
          'title': 'Cours démo',
          'author': 'Alice',
          'official': false,
          'sha256': sha256.convert(utf8.encode(_tdc)).toString(),
          'size': _tdc.length,
          'file': 'communaute/demo.tdc',
        })!,
      ];
  @override
  Future<String> download(MarketplaceEntry entry) async => _tdc;
}

void main() {
  testWidgets('désactivée par défaut, puis catalogue et installation',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    final installed = <String>[];
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: settings,
      child: MaterialApp(
        home: Scaffold(
          body: MarketplaceScreen(
            serviceFactory: (_) => _FakeService(),
            installer: (tdc) async => installed.add(tdc),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Marketplace désactivée'), findsOneWidget);

    await tester.tap(find.byKey(const Key('marketplace-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Cours démo'), findsOneWidget);
    expect(find.text('Communauté · non vérifié'), findsOneWidget);

    await tester.tap(find.byKey(const Key('install-demo')));
    await tester.pumpAndSettle();
    expect(installed, [_tdc]);
    expect(find.text('Installé'), findsOneWidget);
  });
}
