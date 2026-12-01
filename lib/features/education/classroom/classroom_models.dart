// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

// Modèle du mode classe : QCM, copies, notation et export.
// La note est TOUJOURS recalculée par l'enseignant à partir des réponses
// brutes de l'élève (`scoreAnswers`) ; l'élève n'envoie jamais de note.

/// Limites appliquées à tout QCM (création, import, réception réseau).
abstract class ClassLimits {
  static const maxQuestions = 100;
  static const minChoices = 2;
  static const maxChoices = 8;
  static const maxQuestionChars = 1000;
  static const maxChoiceChars = 300;
  static const maxTitleChars = 120;
  static const maxPoints = 20;
  static const maxNameChars = 60;
  static const maxStudents = 200;
}

class ClassQuestion {
  final String id;
  final String text;
  final List<String> choices;

  /// Indices des bonnes réponses (au moins une). Jamais envoyé aux élèves.
  final List<int> correct;
  final int points;

  const ClassQuestion({
    required this.id,
    required this.text,
    required this.choices,
    required this.correct,
    this.points = 1,
  });

  bool get multiple => correct.length > 1;

  ClassQuestion copyWith({
    String? text,
    List<String>? choices,
    List<int>? correct,
    int? points,
  }) =>
      ClassQuestion(
        id: id,
        text: text ?? this.text,
        choices: choices ?? this.choices,
        correct: correct ?? this.correct,
        points: points ?? this.points,
      );

  /// Version enseignant (avec corrigé).
  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'choices': choices,
        'correct': correct,
        'points': points,
      };

  /// Version élève : sans corrigé, mais indique si plusieurs réponses sont
  /// attendues (sinon l'élève ne pourrait pas répondre correctement).
  Map<String, dynamic> toStudentJson() => {
        'id': id,
        'text': text,
        'choices': choices,
        'multiple': multiple,
        'points': points,
      };

  factory ClassQuestion.fromJson(Map<String, dynamic> m) => ClassQuestion(
        id: m['id'] as String,
        text: m['text'] as String,
        choices: (m['choices'] as List).cast<String>(),
        correct: ((m['correct'] as List?) ?? const []).cast<int>(),
        points: (m['points'] as int?) ?? 1,
      );

  /// Message d'erreur en français, ou null si la question est valide.
  String? validate() {
    final t = text.trim();
    if (t.isEmpty) return 'Énoncé vide';
    if (t.length > ClassLimits.maxQuestionChars) return 'Énoncé trop long';
    if (choices.length < ClassLimits.minChoices ||
        choices.length > ClassLimits.maxChoices) {
      return 'Il faut entre ${ClassLimits.minChoices} et '
          '${ClassLimits.maxChoices} choix';
    }
    for (final c in choices) {
      if (c.trim().isEmpty) return 'Un choix est vide';
      if (c.length > ClassLimits.maxChoiceChars) {
        return 'Un choix est trop long';
      }
    }
    if (correct.isEmpty) return 'Aucune bonne réponse cochée';
    if (correct.toSet().length != correct.length) return 'Corrigé en double';
    if (correct.any((i) => i < 0 || i >= choices.length)) {
      return 'Corrigé hors des choix';
    }
    if (points < 1 || points > ClassLimits.maxPoints) {
      return 'Barème entre 1 et ${ClassLimits.maxPoints} points';
    }
    return null;
  }
}

class ClassQuiz {
  final String id;
  final String title;
  final List<ClassQuestion> questions;

  /// Montrer la note à l'élève juste après l'envoi de sa copie.
  final bool revealScore;

  const ClassQuiz({
    required this.id,
    required this.title,
    required this.questions,
    this.revealScore = false,
  });

  int get totalPoints => questions.fold(0, (s, q) => s + q.points);

  ClassQuiz copyWith({
    String? title,
    List<ClassQuestion>? questions,
    bool? revealScore,
  }) =>
      ClassQuiz(
        id: id,
        title: title ?? this.title,
        questions: questions ?? this.questions,
        revealScore: revealScore ?? this.revealScore,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'revealScore': revealScore,
        'questions': [for (final q in questions) q.toJson()],
      };

  Map<String, dynamic> toStudentJson() => {
        'id': id,
        'title': title,
        'questions': [for (final q in questions) q.toStudentJson()],
      };

  factory ClassQuiz.fromJson(Map<String, dynamic> m) => ClassQuiz(
        id: m['id'] as String,
        title: m['title'] as String,
        revealScore: (m['revealScore'] as bool?) ?? false,
        questions: [
          for (final q in (m['questions'] as List))
            ClassQuestion.fromJson((q as Map).cast<String, dynamic>()),
        ],
      );

  String? validate() {
    final t = title.trim();
    if (t.isEmpty) return 'Titre vide';
    if (t.length > ClassLimits.maxTitleChars) return 'Titre trop long';
    if (questions.isEmpty) return 'Le QCM ne contient aucune question';
    if (questions.length > ClassLimits.maxQuestions) {
      return 'Trop de questions (max ${ClassLimits.maxQuestions})';
    }
    final ids = <String>{};
    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      if (!ids.add(q.id)) return 'Identifiant de question en double';
      final e = q.validate();
      if (e != null) return 'Question ${i + 1} : $e';
    }
    return null;
  }
}

/// Résultat d'une copie, calculé côté enseignant.
class QuizScore {
  final int points;
  final int total;
  final Map<String, bool> perQuestion;

  const QuizScore(this.points, this.total, this.perQuestion);

  /// Note sur 20 (total > 0 garanti par `ClassQuiz.validate`).
  double get outOf20 => total == 0 ? 0 : points * 20 / total;
}

/// Une question est juste si l'ensemble des choix cochés est exactement le
/// corrigé (pas de points partiels : pas d'avantage à tout cocher).
QuizScore scoreAnswers(ClassQuiz quiz, Map<String, List<int>> answers) {
  var points = 0;
  final per = <String, bool>{};
  for (final q in quiz.questions) {
    final given = (answers[q.id] ?? const <int>[]).toSet();
    final ok = given.length == q.correct.length &&
        given.containsAll(q.correct.toSet());
    per[q.id] = ok;
    if (ok) points += q.points;
  }
  return QuizScore(points, quiz.totalPoints, per);
}

/// Valide et normalise les réponses reçues d'un élève. Renvoie null si le
/// format est invalide (question inconnue, indice hors limites, type faux).
Map<String, List<int>>? parseAnswers(ClassQuiz quiz, Object? raw) {
  if (raw is! Map) return null;
  final byId = {for (final q in quiz.questions) q.id: q};
  final out = <String, List<int>>{};
  for (final e in raw.entries) {
    final q = byId[e.key];
    final v = e.value;
    if (q == null || v is! List || v.length > q.choices.length) return null;
    final picked = <int>{};
    for (final i in v) {
      if (i is! int || i < 0 || i >= q.choices.length) return null;
      picked.add(i);
    }
    if (!q.multiple && picked.length > 1) return null;
    out[q.id] = picked.toList()..sort();
  }
  return out;
}

/// Nettoie un nom d'élève : espaces normalisés, caractères de contrôle
/// interdits. Renvoie null si le nom est vide ou trop long.
String? cleanStudentName(Object? raw) {
  if (raw is! String) return null;
  final s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.isEmpty || s.length > ClassLimits.maxNameChars) return null;
  if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(s)) return null;
  return s;
}

class StudentRecord {
  final String id;
  final String name;
  final String ip;
  final DateTime joinedAt;
  Map<String, List<int>>? answers;
  QuizScore? score;
  DateTime? submittedAt;

  StudentRecord({
    required this.id,
    required this.name,
    required this.ip,
    required this.joinedAt,
    this.answers,
    this.score,
    this.submittedAt,
  });

  bool get submitted => submittedAt != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ip': ip,
        'joinedAt': joinedAt.toIso8601String(),
        if (answers != null) 'answers': answers,
        if (submittedAt != null) 'submittedAt': submittedAt!.toIso8601String(),
        if (score != null) 'points': score!.points,
        if (score != null) 'total': score!.total,
      };

  factory StudentRecord.fromJson(Map<String, dynamic> m, ClassQuiz? quiz) {
    final raw = m['answers'] as Map?;
    final answers = raw == null
        ? null
        : {
            for (final e in raw.entries)
              e.key as String: (e.value as List).cast<int>(),
          };
    return StudentRecord(
      id: m['id'] as String,
      name: m['name'] as String,
      ip: (m['ip'] as String?) ?? '',
      joinedAt: DateTime.parse(m['joinedAt'] as String),
      answers: answers,
      submittedAt: m['submittedAt'] == null
          ? null
          : DateTime.parse(m['submittedAt'] as String),
      score: (answers != null && quiz != null)
          ? scoreAnswers(quiz, answers)
          : null,
    );
  }
}

/// Neutralise l'injection de formules (=, +, -, @, tab, CR) et échappe les
/// guillemets : chaque champ est entre guillemets.
String csvField(String v) {
  var s = v.replaceAll('\r', ' ').replaceAll('\n', ' ');
  if (s.isNotEmpty && '=+-@\t'.contains(s[0])) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

/// Export CSV (séparateur `;`, importable dans Pronote / un tableur).
String exportResultsCsv(ClassQuiz quiz, Iterable<StudentRecord> students) {
  final b = StringBuffer()
    ..writeln([
      'Élève',
      'Note/20',
      'Points',
      'Total',
      'Envoyé le',
      'QCM',
    ].map(csvField).join(';'));
  for (final s in students) {
    final sc = s.score;
    b.writeln([
      csvField(s.name),
      csvField(sc == null ? 'ABS' : sc.outOf20.toStringAsFixed(2)),
      csvField(sc == null ? '' : '${sc.points}'),
      csvField('${quiz.totalPoints}'),
      csvField(s.submittedAt?.toIso8601String() ?? ''),
      csvField(quiz.title),
    ].join(';'));
  }
  return b.toString();
}
