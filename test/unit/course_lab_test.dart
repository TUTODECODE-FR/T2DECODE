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
  'bash-scripting': [
    'mkdir ~/sauvegardes',
    "echo '#!/bin/bash' > ~/scripts/sauvegarde.sh",
    "echo 'tar czf /home/admin/sauvegardes/documents.tar.gz /home/admin/documents' >> ~/scripts/sauvegarde.sh",
    'chmod +x ~/scripts/sauvegarde.sh',
    '~/scripts/sauvegarde.sh',
    "echo '0 2 * * * /home/admin/scripts/sauvegarde.sh' > ~/crontab.txt",
  ],
  'regex': [
    "grep ' 404 ' /var/log/nginx/access.log > ~/rapport/404.txt",
    r"grep -oE '^[0-9]{1,3}(\.[0-9]{1,3}){3}' /var/log/nginx/access.log | sort | uniq > ~/rapport/ips.txt",
    r"grep -oE '[a-z0-9._-]+@[a-z0-9.-]+\.[a-z]{2,}' ~/fuite.txt > ~/rapport/emails.txt",
  ],
  'dns-dhcp': [
    'cat /etc/resolv.conf',
    "echo '10.0.0.5 intranet.local' >> /etc/hosts",
    'ping -c 2 intranet.local',
    'dig +short intranet.local',
  ],
  'hygiene-informatique-anssi': [
    'find ~/projet -type f -perm -002',
    'chmod 600 ~/projet/config/db.conf',
    'chmod 750 ~/projet/scripts/deploy.sh',
    'cd ~ && tar czf sauvegarde-projet.tar.gz projet',
    'mkdir ~/restauration && tar xzf ~/sauvegarde-projet.tar.gz -C ~/restauration',
  ],
  'reseaux-modeles-osi-tcpip': [
    'ip a',
    'ss -tlnp',
    "ss -tlnp | grep LISTEN > ~/inventaire.txt ; ip a | grep 'inet 192' >> ~/inventaire.txt",
    'echo 3306 > ~/local.txt',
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
