// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/lab/netlab/net_lab_screen.dart';

void main() {
  testWidgets('mission 1 : configurer deux postes valide l\'objectif',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => CoursesProvider.seeded(const []),
        child: const MaterialApp(home: Scaffold(body: NetLabScreen())),
      ),
    );

    Future<void> type(String node, String cmd) async {
      await tester.tap(find.byKey(Key('netlab-node-$node')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('netlab-input')), cmd);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    expect(find.text('Objectif'), findsOneWidget);
    await type('PC1', 'ip addr add 192.168.1.10/24 dev eth0');
    await type('PC2', 'ip addr add 192.168.1.20/24 dev eth0');
    await type('PC2', 'ping -c 1 192.168.1.10');
    expect(find.textContaining('1 received, 0% packet loss'), findsOneWidget);
    expect(find.text('Objectif atteint'), findsOneWidget);
  });

  testWidgets('écran étroit (téléphone) : pas de débordement', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => CoursesProvider.seeded(const []),
        child: const MaterialApp(home: Scaffold(body: NetLabScreen())),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('netlab-open')), findsOneWidget);
  });
}
