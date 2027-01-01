// SPDX-License-Identifier: GPL-3.0-only
// First-run : le lab starter d'accueil, son routage et la complétion.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/onboarding/starter_lab.dart';

Course _course() => Course(
      id: 'intro',
      title: 'Premier parcours',
      description: '',
      level: 'beginner',
      duration: '1h',
      category: 'linux',
      keywords: const ['linux'],
      chapters: const [
        CourseChapter(
          id: 'ch1',
          title: 'Chapitre un',
          content: 'Contenu.',
          duration: '10min',
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('completeOnboarding lève needsOnboarding et amorce la reprise',
      () async {
    final prov = CoursesProvider.seeded([_course()], onboardingSeen: false);
    expect(prov.needsOnboarding, isTrue);
    expect(prov.resumeCourse, isNull);

    await prov.completeOnboarding();

    expect(prov.needsOnboarding, isFalse);
    expect(prov.resumeCourse?.id, 'intro');
    expect(prov.resumeChapter?.id, 'ch1');
  });

  testWidgets('StartupGate ouvre le lab starter et expose le CTA une fois fait',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final prov = CoursesProvider.seeded([_course()], onboardingSeen: false);
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<CoursesProvider>.value(
          value: prov,
          child: const StartupGate(),
        ),
      ),
    );

    // On entre direct dans le lab, pas sur l'accueil.
    expect(find.text('Lab : Premiers pas'), findsOneWidget);
    expect(find.text('ÉTAPES (0/3)'), findsOneWidget);
    expect(find.byKey(const Key('lab-finish-cta')), findsNothing);

    for (final cmd in ['whoami', 'ls', 'pwd']) {
      await tester.enterText(find.byKey(const Key('lab-input')), cmd);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    expect(find.text('ÉTAPES (3/3)'), findsOneWidget);
    expect(find.byKey(const Key('lab-finish-cta')), findsOneWidget);
  });
}
