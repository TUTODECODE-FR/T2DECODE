// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/screens/quiz_editor_screen.dart';
import 'package:tutodecode/features/education/screens/student_classroom_view.dart';

void main() {
  testWidgets('éditeur : refuse un QCM incomplet, renvoie un QCM valide',
      (tester) async {
    ClassQuiz? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.of(context).push<ClassQuiz>(
                MaterialPageRoute(builder: (_) => const QuizEditorScreen()));
          },
          child: const Text('ouvrir'),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enregistrer'));
    await tester.pump();
    expect(find.text('Titre vide'), findsOneWidget);
    expect(result, isNull);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ports');
    await tester.enterText(fields.at(1), 'Port HTTPS ?');
    await tester.enterText(fields.at(2), '443');
    await tester.enterText(fields.at(3), '80');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.title, 'Ports');
    expect(result!.questions.single.choices, ['443', '80']);
    expect(result!.questions.single.correct, [0]);
  });

  testWidgets('élève : formulaire et contrôle de l’adresse', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StudentClassroomView()),
    ));
    await tester.pump();
    expect(find.text('Rejoindre la classe'), findsOneWidget);
    await tester.tap(find.text('Rejoindre la classe'));
    await tester.pump();
    expect(find.textContaining('Adresse invalide'), findsOneWidget);
  });
}
