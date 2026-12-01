// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'classroom_models.dart';

/// Stockage persistant du mode classe, dans le dossier de l'application
/// (jamais dans le dossier temporaire) : bibliothèque de QCM, réglages et
/// une fiche par session (copies + notes). Écritures atomiques et en série.
class ClassroomStore {
  final Directory root;
  Future<void> _queue = Future.value();

  ClassroomStore(this.root);

  File get _quizzesFile => File(p.join(root.path, 'qcm.json'));
  File get _configFile => File(p.join(root.path, 'reglages.json'));
  Directory get sessionsDir => Directory(p.join(root.path, 'sessions'));

  Future<List<ClassQuiz>> loadQuizzes() async {
    final raw = await _readJson(_quizzesFile);
    if (raw is! List) return [];
    final out = <ClassQuiz>[];
    for (final e in raw) {
      try {
        final q = ClassQuiz.fromJson((e as Map).cast<String, dynamic>());
        if (q.validate() == null) out.add(q);
      } catch (_) {
        // Entrée corrompue : ignorée, les autres QCM restent utilisables.
      }
    }
    return out;
  }

  Future<void> saveQuizzes(List<ClassQuiz> quizzes) =>
      _write(_quizzesFile, [for (final q in quizzes) q.toJson()]);

  Future<Map<String, dynamic>> loadConfig() async {
    final raw = await _readJson(_configFile);
    return raw is Map ? raw.cast<String, dynamic>() : {};
  }

  Future<void> saveConfig(Map<String, dynamic> config) =>
      _write(_configFile, config);

  Future<void> saveSession(String sessionId, Map<String, dynamic> data) {
    final safe = sessionId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return _write(File(p.join(sessionsDir.path, '$safe.json')), data);
  }

  Future<Object?> _readJson(File f) async {
    try {
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  /// Écrit dans un fichier temporaire voisin puis renomme (atomique) ; les
  /// écritures passent par une file pour ne jamais se chevaucher.
  Future<void> _write(File f, Object data) {
    final next = _queue.then((_) async {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      await tmp.rename(f.path);
    });
    _queue = next.catchError((_) {});
    return next;
  }
}
