// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';

CourseLab _lab(String file) {
  final src = File('assets/courses/fr/$file.tdc').readAsStringSync();
  final course = Course.fromMap(TdcDslParser.parse(src));
  expect(course.chapters, isNotEmpty);
  expect(course.labs, hasLength(1));
  return course.labs.single;
}

/// Joue [commands] et renvoie l'état de chaque étape.
List<bool> _play(CourseLab lab, List<String> commands) {
  final shell = lab.createShell();
  final ran = <String>[];
  for (final c in commands) {
    ran.add(c);
    shell.execute(c);
  }
  return [for (final s in lab.steps) s.done(shell, ran)];
}

const Map<String, List<String>> _solutions = {
  'linux-bases': [
    'cd ~/stage',
    'mkdir images documents',
    'mv *.jpg images/',
    'mv rapport.txt notes.txt documents/',
    'rm brouillon.tmp',
    'echo "Rangement terminé" > documents/journal.txt',
  ],
  'linux-administration': [
    'grep "Failed password" /var/log/auth.log',
    'grep "Failed password" /var/log/auth.log | wc -l',
    'grep "Failed password" /var/log/auth.log | awk \'{print \$(NF-3)}\' '
        '| sort | uniq > ~/enquete/suspects.txt',
    'chmod 600 ~/enquete/suspects.txt',
  ],
  'cybersecurite-fondamentaux': [
    'chmod 600 ~/.ssh/id_ed25519',
    'grep -r password ~/app',
    "sed -i 's/Soleil2024/\${DB_PASSWORD}/' ~/app/app.conf",
    'rm ~/partage/identifiants.txt',
  ],
};

void main() {
  for (final entry in _solutions.entries) {
    test('lab ${entry.key} : rien de fait au départ', () {
      expect(_play(_lab(entry.key), const []), everyElement(isFalse));
    });

    test('lab ${entry.key} : la solution coche toutes les étapes', () {
      expect(_play(_lab(entry.key), entry.value), everyElement(isTrue));
    });
  }

  test('contrôles : mode, cwd, ran', () {
    const lab = CourseLab(
      id: 'x',
      title: 'x',
      dirs: ['~/a'],
      files: [LabFile('~/a/f', 'secret', 0x1B6)],
      steps: [
        LabStep(task: 'mode', checks: [LabCheck('mode', '~/a/f', '600')]),
        LabStep(task: 'cwd', checks: [LabCheck('cwd', '~/a')]),
        LabStep(task: 'ran', checks: [LabCheck('ran', 'ls')]),
      ],
    );
    expect(_play(lab, ['lsblk']), [false, false, false]);
    expect(_play(lab, ['chmod 600 ~/a/f', 'cd a', 'ls -l | wc -l']),
        [true, true, true]);
  });

  test('ancien format : un cours sans lab reste valide', () {
    final c = Course.fromMap(TdcDslParser.parse(
        'course c { title: "T" module m { title: "M" content: "x" } }'));
    expect(c.labs, isEmpty);
  });
}
