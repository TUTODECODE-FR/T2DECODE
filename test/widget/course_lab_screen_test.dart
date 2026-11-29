// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/courses/data/course_lab.dart';
import 'package:tutodecode/features/courses/screens/course_lab_screen.dart';

void main() {
  testWidgets('les étapes se cochent et le bilan apparaît', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const lab = CourseLab(
      id: 't',
      title: 'Test',
      scenario: 'Crée un dossier.',
      steps: [
        LabStep(task: 'Crée ~/x', checks: [LabCheck('dir', '~/x')]),
      ],
      debrief: 'Bravo.',
    );
    await tester.pumpWidget(const MaterialApp(home: CourseLabScreen(lab: lab)));
    expect(find.byKey(const Key('lab-debrief')), findsNothing);
    expect(find.text('ÉTAPES (0/1)'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lab-input')), 'mkdir x');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.text('ÉTAPES (1/1)'), findsOneWidget);
    expect(find.byKey(const Key('lab-debrief')), findsOneWidget);
  });
}
