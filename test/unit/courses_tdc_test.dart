// SPDX-License-Identifier: GPL-3.0-only
// Vérifie chaque cours .tdc livré avec l'application (assets/courses/<langue>/).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';

/// Anciens cours JSON convertis tels quels (une seule leçon) : à réécrire en
/// cours complets. Ne pas allonger cette liste.
const _anciensCoursCourts = {
  'git-github',
  'sql-basics',
  'api-rest',
  'devops-cicd',
  'algorithms-thinking',
  'rust-intro',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loadAll : tous les cours viennent des .tdc, plus aucun JSON', () async {
    final cours = await Course.loadAll('fr');
    final ids = cours.map((c) => c.id).toList();
    expect(ids.toSet().length, ids.length, reason: 'aucun cours en double');
    // anciens cours JSON convertis par scripts/cours_json_vers_tdc.py
    for (final id in [
      'ipv6',
      'linux-basics',
      'git-github',
      'sql-basics',
      'api-rest',
      'devops-cicd',
      'algorithms-thinking',
      'rust-intro',
    ]) {
      expect(ids, contains(id));
    }
    expect(
      Directory('assets/courses')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json')),
      isEmpty,
      reason: 'les cours sont en .tdc',
    );
  });

  test('un autre locale garde tous les cours (repli sur le français)',
      () async {
    final fr = await Course.loadAll('fr');
    final en = await Course.loadAll('en');
    expect(en.map((c) => c.id).toSet(), fr.map((c) => c.id).toSet());
  });

  test('cours livrés avec l’app : officiels, pas « importés »', () async {
    final cours = await Course.loadAll('fr');
    for (final c in cours) {
      expect(c.keywords, isNot(contains('EXTERNAL')), reason: c.id);
      expect(c.author, 'Association TUTODECODE', reason: c.id);
    }
  });

  final fichiers = <File>[
    for (final langue in ['fr', 'en'])
      if (Directory('assets/courses/$langue').existsSync())
        ...Directory('assets/courses/$langue')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.tdc')),
  ]..sort((a, b) => a.path.compareTo(b.path));

  test('au moins un cours .tdc en français', () {
    expect(fichiers.where((f) => f.path.contains('/fr/')), isNotEmpty);
  });

  test('archives embarquées à jour (scripts/compresser_cours.py)', () {
    for (final f in fichiers) {
      final archive = File(
          f.path.replaceFirst('assets/courses/', 'assets/cours-compresses/') +
              '.gz');
      expect(archive.existsSync(), isTrue,
          reason: '${archive.path} manque : lancer '
              'python3 scripts/compresser_cours.py');
      expect(gzip.decode(archive.readAsBytesSync()), f.readAsBytesSync(),
          reason: '${archive.path} ne correspond plus à ${f.path}');
    }
  });

  for (final f in fichiers) {
    test('cours valide : ${f.path}', () {
      final course = Course.fromMap(TdcDslParser.parse(f.readAsStringSync()));
      expect(course.title, isNotEmpty);
      if (!_anciensCoursCourts.contains(course.id)) {
        expect(course.chapters.length, greaterThanOrEqualTo(6),
            reason: 'un cours complet a au moins 6 chapitres');
      }
      for (final ch in course.chapters) {
        expect(ch.content.trim(), isNotEmpty, reason: 'chapitre ${ch.id} vide');
        final quiz = ch.quiz ?? const <QuizQuestion>[];
        expect(quiz, isNotEmpty,
            reason: 'chapitre ${ch.id} sans questionnaire');
        if (ch.quizPick != null) {
          expect(quiz.length, greaterThanOrEqualTo(ch.quizPick!),
              reason: 'chapitre ${ch.id} : banque plus petite que pick');
        }
        for (final q in quiz) {
          expect(q.choices.length, greaterThanOrEqualTo(2),
              reason: '${ch.id} : « ${q.question} »');
          expect(q.correctIndex, inInclusiveRange(0, q.choices.length - 1),
              reason: '${ch.id} : « ${q.question} »');
          expect(q.choices.toSet().length, q.choices.length,
              reason: '${ch.id} : réponses en double dans « ${q.question} »');
        }
      }
    });
  }

  test('un cours anglais a son équivalent français (même nom de fichier)', () {
    final fr = fichiers
        .where((f) => f.path.contains('/fr/'))
        .map((f) => f.uri.pathSegments.last)
        .toSet();
    for (final f in fichiers.where((f) => f.path.contains('/en/'))) {
      expect(fr, contains(f.uri.pathSegments.last));
    }
  });
}
