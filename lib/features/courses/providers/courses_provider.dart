// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// Feature: courses — State management (Provider)
// Single source of truth for all course state.
import 'package:flutter/material.dart';
import '../data/course_repository.dart';
import 'package:tutodecode/core/services/storage_service.dart';
import 'package:tutodecode/core/services/module_service.dart';
import 'dart:convert';
import 'package:tutodecode/core/services/phantom_cache_service.dart';
import 'package:tutodecode/core/security/phantom_trust_validator.dart';

class CoursesProvider with ChangeNotifier {
  final StorageService _storage = StorageService();
  final ModuleService _moduleService = ModuleService();
  late final PhantomCacheService _phantomService;

  List<Course> _courses = [];
  List<String> _completed = [];
  String? _currentCourseId;
  String? _currentChapterId;
  bool _loaded = false;
  bool _isUpdating = false;
  String? _errorMessage;
  bool _startupUpdateCheckDone = false;

  String _currentLocale = 'fr';

  CoursesProvider() {
    _phantomService = PhantomCacheService(PhantomTrustValidator());
    _load();
  }

  /// In-memory catalogue for widget tests. Skips asset and module loading.
  @visibleForTesting
  CoursesProvider.seeded(
    List<Course> courses, {
    String? courseId,
    String? chapterId,
  })  : _courses = List<Course>.from(courses),
        _currentCourseId = courseId,
        _currentChapterId = chapterId,
        _loaded = true {
    _phantomService = PhantomCacheService(PhantomTrustValidator());
  }

  void updateLocale(String locale) {
    if (_currentLocale != locale) {
      _currentLocale = locale;
      _load();
    }
  }

  // ── Getters ─────────────────────────────────────────────
  List<Course> get courses => _courses;
  List<String> get completed => _completed;
  String? get currentCourseId => _currentCourseId;
  String? get currentChapterId => _currentChapterId;
  bool get loaded => _loaded;
  bool get isUpdating => _isUpdating;
  String? get errorMessage => _errorMessage;
  bool get startupUpdateCheckDone => _startupUpdateCheckDone;

  int get totalChaptersCount =>
      _courses.fold(0, (s, c) => s + c.chapters.length);
  int get completedCount => _completed.length;
  double get overallProgress =>
      totalChaptersCount == 0 ? 0.0 : completedCount / totalChaptersCount;

  int courseChaptersCount(String courseId) {
    for (final c in _courses) {
      if (c.id == courseId) return c.chapters.length;
    }
    return 0;
  }

  int courseCompletedCount(String courseId) =>
      _completed.where((k) => k.startsWith('$courseId:')).length;

  Course? get currentCourse {
    if (_currentCourseId == null) {
      return _courses.isNotEmpty ? _courses.first : null;
    }
    for (final c in _courses) {
      if (c.id == _currentCourseId) return c;
    }
    return _courses.isNotEmpty ? _courses.first : null;
  }

  CourseChapter? get currentChapter {
    final course = currentCourse;
    if (course == null || _currentChapterId == null) return null;
    return course.chapters.firstWhere(
      (ch) => ch.id == _currentChapterId,
      orElse: () => course.chapters.first,
    );
  }

  // ── Actions ─────────────────────────────────────────────
  void selectChapter(String courseId, String chapterId) {
    _currentCourseId = courseId;
    _currentChapterId = chapterId;
    notifyListeners();
  }

  void toggleCompleted(String courseId, String chapterId) {
    final key = '$courseId:$chapterId';
    if (_completed.contains(key)) {
      _completed.remove(key);
    } else {
      _completed.add(key);
    }
    _storage.saveCompleted(_completed);
    notifyListeners();
  }

  bool isCompleted(String courseId, String chapterId) =>
      _completed.contains('$courseId:$chapterId');

  /// Valide un chapitre sans jamais le dévalider (contrairement à
  /// [toggleCompleted]). Renvoie true seulement si c'est une nouvelle
  /// validation, pour n'afficher la confirmation qu'une fois.
  bool markCompleted(String courseId, String chapterId) {
    final key = '$courseId:$chapterId';
    if (_completed.contains(key)) return false;
    _completed.add(key);
    _storage.saveCompleted(_completed);
    notifyListeners();
    return true;
  }

  Future<void> reload() => _load();

  /// Read-only update check (no downloads). Intended for startup notifications.
  Future<int> checkForUpdatesAvailable({bool markStartupDone = false}) async {
    if (markStartupDone) _startupUpdateCheckDone = true;
    _errorMessage = 'Mises à jour distantes désactivées.';
    if (markStartupDone) notifyListeners();
    return 0;
  }

  Future<bool> rollbackModule(String fileName) async {
    try {
      final ok = await _moduleService.rollbackLatest(fileName);
      if (ok) await _load();
      return ok;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    }
  }

  Future<List<String>> listRollbackCandidates() async {
    try {
      return await _moduleService.listRollbackCandidates();
    } catch (_) {
      return const [];
    }
  }

  /// Triggers a synchronization with the remote GitHub repository.
  Future<int> checkForUpdates() async {
    _isUpdating = false;
    _errorMessage = 'Mises à jour distantes désactivées.';
    notifyListeners();
    return 0;
  }

  Future<bool> deleteModule(String fileName) async {
    try {
      await _moduleService.deleteModule(fileName);
      await _load();
      return true;
    } catch (e) {
      _errorMessage = 'Delete failed: $e';
      return false;
    }
  }

  Future<void> loadFromPhantomCache(String passphrase) async {
    try {
      _errorMessage = null;
      _isUpdating = true;
      notifyListeners();

      // Pour l'exemple, on cherche un fichier "courses_index.json" dans le cache T2C-Phantom
      final jsonStr = await _phantomService.readDecryptedString(
        'courses_index.json',
        passphrase,
      );
      if (jsonStr != null) {
        final decoded = json.decode(jsonStr) as List;
        // Cache courses never inherit the association's author or signature
        // (GHSA-6pmq-c995-qp68): they are shown as third-party content.
        final phantomCourses =
            decoded.map((e) => Course.fromMap(phantomCourseMap(e))).toList();

        // Fusion des cours existants avec les cours Phantom
        _courses = [..._courses, ...phantomCourses];
      } else {
        throw Exception(
          "Impossible de lire le cache Phantom ou mot de passe incorrect.",
        );
      }
    } catch (e) {
      _errorMessage = "Erreur Phantom: $e";
    } finally {
      _isUpdating = false;
      notifyListeners();
    }
  }

  Future<void> _load() async {
    try {
      _errorMessage = null;
      _loaded = false;
      _completed = await _storage.loadCompleted();

      final assetCourses = await Course.loadAll(_currentLocale);
      final externalCourses = await _moduleService.loadExternalModules();

      // un cours reçu (T2C Phantom, modules) remplace la version intégrée de même id
      final externalIds = externalCourses.map((c) => c.id).toSet();
      _courses = [
        ...assetCourses.where((c) => !externalIds.contains(c.id)),
        ...externalCourses,
      ];
    } catch (err) {
      _errorMessage = err.toString();
      _courses = [];
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }
}

/// Strips any claimed author or signature from a course read from the
/// T2C-Phantom cache and marks it as third-party (`EXTERNAL`).
@visibleForTesting
Map<String, dynamic> phantomCourseMap(Object? raw) {
  final m = Map<String, dynamic>.from(raw as Map);
  m
    ..remove('author')
    ..remove('signedBy')
    ..remove('signed_by');
  final keywords = List<String>.from(m['keywords'] ?? const []);
  if (!keywords.contains('EXTERNAL')) keywords.add('EXTERNAL');
  m['keywords'] = keywords;
  return m;
}
