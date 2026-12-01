// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/classroom/classroom_server.dart';
import 'package:tutodecode/features/education/classroom/classroom_store.dart';
import 'package:tutodecode/features/ghost_ai/service/ollama_service.dart';

/// État côté enseignant : bibliothèque de QCM, réglages, session en cours.
class EducationProvider extends ChangeNotifier {
  ClassroomStore? _store;
  ClassroomServer? _server;
  StreamSubscription<void>? _sub;
  Future<void>? _loading;

  List<ClassQuiz> _quizzes = [];
  int _port = ClassProtocol.defaultPort;
  String _className = 'Classe';
  List<String> _localIps = [];
  String? _error;
  bool _busy = false;

  /// [storageDir] : dossier de stockage imposé (tests).
  EducationProvider({Directory? storageDir}) {
    if (storageDir != null) _store = ClassroomStore(storageDir);
  }

  List<ClassQuiz> get quizzes => List.unmodifiable(_quizzes);
  int get port => _port;
  String get className => _className;
  List<String> get localIps => _localIps;
  String? get error => _error;
  bool get busy => _busy;
  ClassSession? get session => _server?.session;
  bool get running => _server?.running ?? false;
  int? get boundPort => _server?.port;

  List<StudentRecord> get students {
    final s = session?.students ?? const <StudentRecord>[];
    return [...s]..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      _store ??= ClassroomStore(Directory(
          p.join((await getApplicationSupportDirectory()).path, 'classe')));
      _quizzes = await _store!.loadQuizzes();
      final cfg = await _store!.loadConfig();
      final port = cfg['port'];
      if (port is int && ClassProtocol.validPort(port)) _port = port;
      final name = cfg['className'];
      if (name is String && name.trim().isNotEmpty) _className = name;
    } catch (e) {
      _error = 'Stockage indisponible : $e';
    }
    _localIps = await localAddresses();
    notifyListeners();
  }

  static Future<List<String>> localAddresses() async {
    final out = <String>[];
    try {
      for (final i in await NetworkInterface.list(includeLoopback: false)) {
        for (final a in i.addresses) {
          if (a.type == InternetAddressType.IPv4) out.add(a.address);
        }
      }
    } catch (_) {}
    return out;
  }

  Future<void> saveSettings(
      {required int port, required String className}) async {
    if (!ClassProtocol.validPort(port)) {
      throw ArgumentError('Port entre 1024 et 65535');
    }
    final name = cleanStudentName(className) ?? 'Classe';
    _port = port;
    _className = name;
    await _store?.saveConfig({'port': _port, 'className': _className});
    notifyListeners();
  }

  Future<void> saveQuiz(ClassQuiz quiz) async {
    final err = quiz.validate();
    if (err != null) throw ArgumentError(err);
    final i = _quizzes.indexWhere((q) => q.id == quiz.id);
    if (i >= 0) {
      _quizzes[i] = quiz;
    } else {
      _quizzes.add(quiz);
    }
    notifyListeners();
    await _store?.saveQuizzes(_quizzes);
  }

  Future<void> deleteQuiz(String id) async {
    _quizzes.removeWhere((q) => q.id == id);
    notifyListeners();
    await _store?.saveQuizzes(_quizzes);
  }

  // ─── Session ───────────────────────────────────────────────────────────
  Future<void> startSession(ClassQuiz quiz) async {
    await ensureLoaded();
    final store = _store;
    if (store == null) return;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      final server = _server ??= ClassroomServer(store: store);
      _sub ??= server.changes.listen((_) => notifyListeners());
      await server.start(quiz: quiz, className: _className, port: _port);
      _localIps = await localAddresses();
    } on SocketException catch (e) {
      _error = 'Port $_port indisponible (${e.osError?.message ?? e.message}). '
          'Choisissez-en un autre dans les réglages.';
    } catch (e) {
      _error = '$e';
    }
    _busy = false;
    notifyListeners();
  }

  Future<void> setClassState(ClassState s) async => _server?.setState(s);

  Future<void> stopSession() async {
    await _server?.stop();
    notifyListeners();
  }

  String? exportCsv() {
    final s = session;
    if (s == null) return null;
    return exportResultsCsv(s.quiz, students);
  }

  // ─── Création de QCM ───────────────────────────────────────────────────
  static String newId() {
    final r = Random.secure();
    return List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
  }

  /// QCM brouillon à partir des banques de questions d'un cours.
  static ClassQuiz fromCourse(Course course, {int max = 20}) {
    final qs = <ClassQuestion>[];
    for (final ch in course.chapters) {
      for (final q in ch.quiz ?? const <QuizQuestion>[]) {
        if (qs.length >= max) break;
        final cq = fromQuizQuestion(q);
        if (cq != null) qs.add(cq);
      }
    }
    final title = course.title.length > ClassLimits.maxTitleChars
        ? course.title.substring(0, ClassLimits.maxTitleChars)
        : course.title;
    return ClassQuiz(id: newId(), title: title, questions: qs);
  }

  static ClassQuestion? fromQuizQuestion(QuizQuestion q) {
    final c = ClassQuestion(
      id: newId(),
      text: q.question.trim(),
      choices: [for (final c in q.choices) c.trim()],
      correct: [q.correctIndex],
    );
    return c.validate() == null ? c : null;
  }

  /// Brouillon généré par l'IA locale (Ollama) : à relire avant usage.
  Future<ClassQuiz?> generateWithAi(String topic, String model) async {
    final list = await OllamaService.generateQcm(model, topic);
    if (list == null || list.isEmpty) return null;
    final qs = <ClassQuestion>[];
    for (final q in list.take(ClassLimits.maxQuestions)) {
      final c = fromQuizQuestion(q);
      if (c != null) qs.add(c);
    }
    if (qs.isEmpty) return null;
    var title = topic.trim().isEmpty ? 'QCM' : topic.trim();
    if (title.length > ClassLimits.maxTitleChars) {
      title = title.substring(0, ClassLimits.maxTitleChars);
    }
    return ClassQuiz(id: newId(), title: title, questions: qs);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _server?.dispose();
    super.dispose();
  }
}
