// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import '../features/courses/data/course_repository.dart';

/// CourseExpansion : formatte le contenu pédagogique de façon propre et professionnelle
/// en s'appuyant sur le contenu JSON brut.
class CourseExpansion {
  // ─── Utilitaires markdown ────────────────────────────────────────────────
  static String stripMarkdownSyntax(String value) {
    return value
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAll(RegExp(r'`([^`]+)`'), r'\1')
        .replaceAll(RegExp(r'#+\s?'), '')
        .replaceAll(RegExp(r'[>*_]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String clipText(String value, int maxLength) {
    if (value.length <= maxLength) return value;
    return '${value.substring(0, maxLength - 1).trimRight()}…';
  }

  // ─── Point d'entrée principal ────────────────────────────────────────────
  static String expandChapterContent(
      Course course, CourseChapter chapter, int index) {
    final rawContent = chapter.content.trim();
    if (rawContent.isEmpty) {
      return '# ${chapter.title}\n\nContenu du chapitre en cours de rédaction.';
    }
    if (!rawContent.startsWith('#')) {
      return '# ${chapter.title}\n\n$rawContent';
    }
    return rawContent;
  }
}
