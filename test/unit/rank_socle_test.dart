// SPDX-License-Identifier: GPL-3.0-only
// Vérifie que CoursesProvider consomme le socle partagé tdc_profile :
// le rang et l'avancement sont dérivés de l'XP (50/chapitre validé).
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';

CoursesProvider _with(int chaptersDone) => CoursesProvider.seeded(
      const [],
      completed: List.generate(chaptersDone, (i) => 'ch$i'),
    );

void main() {
  test('rang dérivé de l\'XP via l\'échelle partagée', () {
    expect(_with(0).rank.id, 'novice'); // 0 XP
    expect(_with(4).rank.id, 'initie'); // 200 XP
    expect(_with(10).rank.id, 'apprenti'); // 500 XP
  });

  test('nextRank et rankProgress', () {
    final p = _with(4); // 200 XP, entre initie (200) et apprenti (500)
    expect(p.nextRank?.id, 'apprenti');
    expect(p.rankProgress, closeTo(0.0, 1e-9)); // pile au seuil initie
    expect(_with(7).rankProgress, closeTo((350 - 200) / 300, 1e-9)); // 350 XP
  });
}
