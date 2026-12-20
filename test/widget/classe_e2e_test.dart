// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

// Essai de bout en bout du mode classe, avec les vrais écrans et de vrais
// sockets (serveur HTTP, diffusion UDP, chiffrement) sur la machine de test.
// L'enseignant crée un QCM et lance la session ; l'élève trouve le poste par
// la découverte réseau, saisit le code, répond ; l'enseignant voit la note.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/features/education/providers/education_provider.dart';
import 'package:tutodecode/features/education/screens/education_screen.dart';
import 'package:tutodecode/features/education/screens/quiz_editor_screen.dart';

Future<void> waitFor(WidgetTester t, Finder f, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    // Laisse avancer les vraies E/S réseau, puis le temps simulé (minuteries).
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await t.pump(const Duration(milliseconds: 300));
    if (f.evaluate().isNotEmpty) return;
  }
  final shown = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .whereType<String>()
      .join(' | ');
  throw TestFailure('Introuvable après ${seconds}s : $f\nÀ l’écran : $shown');
}

/// Le fond animé des pages tourne en continu : pas de pumpAndSettle.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapVisible(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await settle(t);
  await t.tap(f);
  await settle(t);
}

Finder editorField(int i) => find
    .descendant(
        of: find.byType(QuizEditorScreen), matching: find.byType(TextField))
    .at(i);

Finder field(String label) => find.widgetWithText(TextField, label);

void main() {
  // The class server and client read the network settings (no setting on).
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('mode classe de bout en bout', (t) async {
    // Le harnais de test remplace HttpClient par un faux (réponses 400) :
    // on rétablit le vrai client pour un échange réseau réel.
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    final dir = (await t
        .runAsync(() => Directory.systemTemp.createTemp('classe_e2e')))!;
    final edu = EducationProvider(storageDir: dir);
    // Port éphémère choisi par le système : le port par défaut (47801) peut
    // être pris par l'app ou par un autre `flutter test` en parallèle.
    final freePort = (await t.runAsync(() async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final p = s.port;
      await s.close();
      return p;
    }))!;
    await t
        .runAsync(() => edu.saveSettings(port: freePort, className: 'Classe'));
    t.view.physicalSize = const Size(1000, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: edu,
      child: const MaterialApp(home: Scaffold(body: EducationScreen())),
    ));
    await waitFor(t, find.text('Nouveau QCM'));

    // 1. L'enseignant crée un QCM de 2 questions.
    await t.tap(find.text('Nouveau QCM'));
    await settle(t);
    await t.enterText(editorField(0), 'Essai réel');
    await t.enterText(editorField(1), 'Port HTTPS ?');
    await t.enterText(editorField(2), '443');
    await t.enterText(editorField(3), '80');
    await tapVisible(t, find.text('Ajouter une question'));
    await t.enterText(editorField(4), 'Protocole chiffré ?');
    await t.enterText(editorField(5), 'SSH');
    await t.enterText(editorField(6), 'Telnet');
    await t.tap(find.descendant(
        of: find.byType(AppBar), matching: find.text('Enregistrer')));
    await settle(t);
    expect(edu.quizzes.where((q) => q.title == 'Essai réel'), hasLength(1));
    debugPrint(
        'ESSAI QCM enregistré : ${edu.quizzes.length} QCM en bibliothèque');

    // 2. Lancement de la session.
    await waitFor(t, find.text('Essai réel'));
    final launch = find.descendant(
        of: find.widgetWithText(ListTile, 'Essai réel'),
        matching: find.byTooltip('Lancer la session'));
    await tapVisible(t, launch);
    await waitFor(t, find.text('Code de session à afficher au tableau'));
    final code = edu.session!.code;
    debugPrint('ESSAI session lancée port=${edu.boundPort} code=$code');

    // 3. L'élève trouve le poste enseignant par la découverte réseau.
    await t.tap(find.text('Élève'));
    await settle(t);
    var how = 'découverte réseau (UDP)';
    try {
      await waitFor(t, find.textContaining('Essai réel ·'), seconds: 8);
      await t.tap(find.textContaining('Essai réel ·'));
    } on TestFailure {
      // Réseau sans diffusion (certains runners de CI) : saisie manuelle.
      how = 'saisie manuelle (pas de diffusion UDP sur ce réseau)';
      await t.enterText(
          field('Adresse du poste enseignant'), '127.0.0.1:${edu.boundPort}');
    }
    await settle(t);
    final addr = t
        .widget<TextField>(field('Adresse du poste enseignant'))
        .controller!
        .text;
    debugPrint('ESSAI poste trouvé par $how : $addr');
    await t.enterText(
        field('Code de session (au tableau)'), code.toLowerCase());
    await t.enterText(field('Nom et prénom'), 'Léa Martin');
    await tapVisible(t, find.text('Rejoindre la classe'));
    await waitFor(t, find.textContaining('En attente du lancement'));
    debugPrint('ESSAI élève connecté, en attente');

    // 4. L'enseignant voit l'élève et lance l'épreuve.
    await t.tap(find.text('Enseignant'));
    await settle(t);
    await waitFor(t, find.text('Léa Martin'));
    await tapVisible(t, find.text('Lancer l’épreuve'));
    await settle(t);

    // 5. L'élève reçoit le QCM, répond (1 juste, 1 fausse) et envoie.
    await t.tap(find.text('Élève'));
    await settle(t);
    await waitFor(t, find.text('Envoyer ma copie'));
    await t.tap(find.text('443'));
    await t.tap(find.text('Telnet'));
    await settle(t);
    await tapVisible(t, find.text('Envoyer ma copie'));
    await t.tap(find.widgetWithText(FilledButton, 'Envoyer'));
    await waitFor(t, find.text('Copie envoyée.'));
    debugPrint('ESSAI copie envoyée par l’élève');

    // 6. L'enseignant voit la note recalculée chez lui.
    await t.tap(find.text('Enseignant'));
    await settle(t);
    await waitFor(t, find.textContaining('10.0 / 20'));
    final st = edu.students.single;
    expect(st.score!.points, 1);
    expect(st.score!.total, 2);
    debugPrint('ESSAI note vue par l’enseignant : ${st.name} '
        '${st.score!.outOf20} / 20 (${st.score!.perQuestion})');
    debugPrint('ESSAI CSV :\n${edu.exportCsv()}');

    var stopped = false;
    unawaited(edu.stopSession().then((_) => stopped = true));
    for (var i = 0; i < 50 && !stopped; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(stopped, isTrue, reason: 'arrêt de la session');
    await t.runAsync(() => dir.delete(recursive: true));
    await t.pumpWidget(const SizedBox());
  });
}
