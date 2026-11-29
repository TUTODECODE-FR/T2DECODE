// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Lab de fin de cours : un scénario, un système de fichiers préparé et des
// étapes vérifiées automatiquement sur l'état du terminal virtuel.
//
// Syntaxe .tdc (au niveau du cours ; les anciennes versions de l'app ignorent
// le bloc entier) :
//
//   lab {
//     id: "lab-logs"
//     title: "Enquête dans les journaux"
//     scenario: """Markdown"""
//     dirs: ["/home/admin/projet"]
//     file: ["/home/admin/notes.txt", """contenu""", "644"]
//     step {
//       task: "Crée le dossier archives"
//       hint: "mkdir"
//       dir: "/home/admin/archives"
//     }
//     debrief: """Markdown"""
//   }
//
// Vérifications d'une étape (toutes doivent être vraies) :
//   exists, dir, missing : chemin
//   contains, notcontains : [chemin, texte]
//   mode : [chemin, "640"]
//   cwd : chemin
//   ran : commande (un mot tapé au moins une fois, ex. "grep")
import 'package:tutodecode/features/lab/services/virtual_shell.dart';

const String kLabHome = '/home/admin';

String _abs(String path) {
  final p = path.trim();
  if (p == '~') return kLabHome;
  if (p.startsWith('~/')) return '$kLabHome${p.substring(1)}';
  return p.startsWith('/') ? p : '$kLabHome/$p';
}

class LabCheck {
  const LabCheck(this.kind, this.path, [this.arg = '']);

  /// exists, dir, missing, contains, notcontains, mode, cwd, ran.
  final String kind;
  final String path;
  final String arg;

  static const kinds = {
    'exists',
    'dir',
    'missing',
    'contains',
    'notcontains',
    'mode',
    'cwd',
    'ran',
  };

  bool holds(VirtualShell shell, List<String> commands) {
    final p = kind == 'ran' ? path : _abs(path);
    switch (kind) {
      case 'exists':
        return shell.fs.exists(p);
      case 'dir':
        return shell.fs.isDir(p);
      case 'missing':
        return !shell.fs.exists(p);
      case 'contains':
        return shell.fs.isFile(p) && (shell.fs.readFile(p) ?? '').contains(arg);
      case 'notcontains':
        return shell.fs.isFile(p) &&
            !(shell.fs.readFile(p) ?? '').contains(arg);
      case 'mode':
        final want = int.tryParse(arg, radix: 8);
        return want != null && shell.fs.permissions(p) == want;
      case 'cwd':
        return shell.cwd == p;
      case 'ran':
        final word = RegExp('(^|[\\s|;&])${RegExp.escape(p)}(\\s|\$)');
        return commands.any(word.hasMatch);
    }
    return false;
  }

  Map<String, dynamic> toMap() =>
      {'kind': kind, 'path': path, if (arg.isNotEmpty) 'arg': arg};

  factory LabCheck.fromMap(Map<String, dynamic> m) => LabCheck(
      m['kind'].toString(), m['path'].toString(), (m['arg'] ?? '').toString());
}

class LabStep {
  const LabStep({required this.task, this.hint = '', required this.checks});

  final String task;
  final String hint;
  final List<LabCheck> checks;

  bool done(VirtualShell shell, List<String> commands) =>
      checks.isNotEmpty && checks.every((c) => c.holds(shell, commands));

  factory LabStep.fromMap(Map<String, dynamic> m) => LabStep(
        task: (m['task'] ?? '').toString(),
        hint: (m['hint'] ?? '').toString(),
        checks: [
          for (final c in (m['checks'] as List? ?? const []))
            LabCheck.fromMap(Map<String, dynamic>.from(c as Map)),
        ],
      );
}

class LabFile {
  const LabFile(this.path, this.content, [this.mode]);

  final String path;
  final String content;
  final int? mode;
}

class CourseLab {
  const CourseLab({
    required this.id,
    required this.title,
    this.scenario = '',
    this.dirs = const [],
    this.files = const [],
    required this.steps,
    this.debrief = '',
  });

  final String id;
  final String title;
  final String scenario;
  final List<String> dirs;
  final List<LabFile> files;
  final List<LabStep> steps;
  final String debrief;

  /// Terminal neuf, préparé pour le lab.
  VirtualShell createShell() {
    final shell = VirtualShell();
    for (final d in dirs) {
      shell.fs.mkdirp(_abs(d));
    }
    for (final f in files) {
      final p = _abs(f.path);
      final parent = p.substring(0, p.lastIndexOf('/'));
      if (parent.isNotEmpty) shell.fs.mkdirp(parent);
      shell.fs.write(p, f.content);
      if (f.mode != null) shell.fs.setPermissions(p, f.mode!);
    }
    return shell;
  }

  factory CourseLab.fromMap(Map<String, dynamic> m) => CourseLab(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? 'Lab').toString(),
        scenario: (m['scenario'] ?? '').toString(),
        dirs: List<String>.from(m['dirs'] ?? const []),
        files: [
          for (final f in (m['files'] as List? ?? const []))
            LabFile(
              (f as List)[0].toString(),
              f.length > 1 ? f[1].toString() : '',
              f.length > 2 ? int.tryParse(f[2].toString(), radix: 8) : null,
            ),
        ],
        steps: [
          for (final s in (m['steps'] as List? ?? const []))
            LabStep.fromMap(Map<String, dynamic>.from(s as Map)),
        ],
        debrief: (m['debrief'] ?? '').toString(),
      );
}
