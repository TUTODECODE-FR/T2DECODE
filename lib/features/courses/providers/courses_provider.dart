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
import 'package:tdc_profile/tdc_profile.dart';

class CoursesProvider with ChangeNotifier {
  final StorageService _storage = StorageService();
  final ModuleService _moduleService = ModuleService();
  late final PhantomCacheService _phantomService;

  List<Course> _courses = [];
  List<String> _completed = [];
  String? _currentCourseId;
  String? _currentChapterId;

  // Parcours investi (rétention, non copiable) : série de jours, reprise.
  int _streakDays = 0;
  String? _resumeCourseId;
  String? _resumeChapterId;

  // First-run : false tant que le lab starter d'accueil n'est pas fait/passé.
  bool _onboardingSeen = true;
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
    List<String> completed = const [],
    int streakDays = 0,
    bool onboardingSeen = true,
  })  : _courses = List<Course>.from(courses),
        _currentCourseId = courseId,
        _currentChapterId = chapterId,
        _completed = List<String>.from(completed),
        _streakDays = streakDays,
        _resumeCourseId = courseId,
        _resumeChapterId = chapterId,
        _onboardingSeen = onboardingSeen,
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

  // ── Parcours investi ────────────────────────────────────
  /// Jours consécutifs où l'app a été ouverte (se remet à 1 si un jour saute).
  int get streakDays => _streakDays;

  /// XP dérivés du réel : 50 par chapitre validé. Pas de stockage séparé,
  /// donc jamais de divergence avec la progression affichée.
  int get xp => completedCount * 50;

  // ── Rang (socle partagé tdc_profile) ────────────────────
  /// Rang courant, dérivé de l'XP via l'échelle TUTODECODE commune.
  TdcRank get rank => rankForXp(xp);

  /// Prochain rang à viser, ou `null` au sommet.
  TdcRank? get nextRank => nextRankAfter(xp);

  /// Avancement [0..1] vers le prochain rang (1.0 si au sommet).
  double get rankProgress {
    final next = nextRank;
    if (next == null) return 1.0;
    final span = next.minXp - rank.minXp;
    if (span <= 0) return 1.0;
    return ((xp - rank.minXp) / span).clamp(0.0, 1.0);
  }

  String? get resumeCourseId => _resumeCourseId;
  String? get resumeChapterId => _resumeChapterId;

  /// true au tout premier lancement, tant que le lab starter n'est pas
  /// fait ou passé : l'app route alors vers le first-run plutôt que l'accueil.
  bool get needsOnboarding => !_onboardingSeen;

  /// Marque le first-run comme vu et amorce la reprise sur le premier cours
  /// si aucun chapitre n'a encore été ouvert, pour que l'accueil ne soit pas vide.
  Future<void> completeOnboarding() async {
    _onboardingSeen = true;
    if (_resumeCourseId == null && _courses.isNotEmpty) {
      final first = _courses.first;
      if (first.chapters.isNotEmpty) {
        _resumeCourseId = first.id;
        _resumeChapterId = first.chapters.first.id;
        await _storage.saveLastOpened('${first.id}:${first.chapters.first.id}');
      }
    }
    await _storage.saveOnboardingSeen();
    notifyListeners();
  }

  /// Le cours à reprendre (dernier ouvert), s'il existe encore au catalogue.
  Course? get resumeCourse {
    if (_resumeCourseId == null) return null;
    for (final c in _courses) {
      if (c.id == _resumeCourseId) return c;
    }
    return null;
  }

  /// Le chapitre à reprendre, s'il existe encore dans son cours.
  CourseChapter? get resumeChapter {
    final c = resumeCourse;
    if (c == null || _resumeChapterId == null) return null;
    for (final ch in c.chapters) {
      if (ch.id == _resumeChapterId) return ch;
    }
    return null;
  }

  static String _dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Met à jour la série à l'ouverture : +1 si l'ouverture précédente datait
  /// d'hier, inchangée si c'est déjà aujourd'hui, sinon repart à 1.
  Future<void> _loadProgressSignals() async {
    final last = await _storage.loadLastOpened();
    final sep = last.indexOf(':');
    if (sep > 0) {
      _resumeCourseId = last.substring(0, sep);
      _resumeChapterId = last.substring(sep + 1);
    }

    final today = _dayKey(DateTime.now());
    final yesterday = _dayKey(DateTime.now().subtract(const Duration(days: 1)));
    final s = await _storage.loadStreak();
    if (s == null) {
      _streakDays = 1;
    } else {
      final day = s['day'] as String?;
      final count = (s['count'] as num?)?.toInt() ?? 1;
      if (day == today) {
        _streakDays = count;
      } else if (day == yesterday) {
        _streakDays = count + 1;
      } else {
        _streakDays = 1;
      }
    }
    await _storage.saveStreak(_streakDays, today);
  }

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
    _resumeCourseId = courseId;
    _resumeChapterId = chapterId;
    _storage.saveLastOpened('$courseId:$chapterId');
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
      _onboardingSeen = await _storage.loadOnboardingSeen();
      await _loadProgressSignals();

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
