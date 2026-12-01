// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'package:flutter/material.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/providers/education_provider.dart';

class _QuestionDraft {
  final String id;
  final TextEditingController text;
  final List<TextEditingController> choices;
  final Set<int> correct;
  int points;

  _QuestionDraft(this.id, String t, List<String> c, this.correct, this.points)
      : text = TextEditingController(text: t),
        choices = [for (final x in c) TextEditingController(text: x)];

  factory _QuestionDraft.blank() =>
      _QuestionDraft(EducationProvider.newId(), '', ['', ''], <int>{0}, 1);

  ClassQuestion build() => ClassQuestion(
        id: id,
        text: text.text.trim(),
        choices: [for (final c in choices) c.text.trim()],
        correct: correct.toList()..sort(),
        points: points,
      );

  void dispose() {
    text.dispose();
    for (final c in choices) {
      c.dispose();
    }
  }
}

/// Création / modification d'un QCM. Renvoie le QCM validé via `Navigator.pop`.
class QuizEditorScreen extends StatefulWidget {
  final ClassQuiz? initial;
  const QuizEditorScreen({super.key, this.initial});

  @override
  State<QuizEditorScreen> createState() => _QuizEditorScreenState();
}

class _QuizEditorScreenState extends State<QuizEditorScreen> {
  late final String _id;
  late final TextEditingController _title;
  late bool _reveal;
  late final List<_QuestionDraft> _questions;

  @override
  void initState() {
    super.initState();
    final q = widget.initial;
    _id = q?.id ?? EducationProvider.newId();
    _title = TextEditingController(text: q?.title ?? '');
    _reveal = q?.revealScore ?? false;
    _questions = q == null || q.questions.isEmpty
        ? [_QuestionDraft.blank()]
        : [
            for (final x in q.questions)
              _QuestionDraft(
                  x.id, x.text, x.choices, x.correct.toSet(), x.points),
          ];
  }

  @override
  void dispose() {
    _title.dispose();
    for (final q in _questions) {
      q.dispose();
    }
    super.dispose();
  }

  void _save() {
    final quiz = ClassQuiz(
      id: _id,
      title: _title.text.trim(),
      revealScore: _reveal,
      questions: [for (final q in _questions) q.build()],
    );
    final err = quiz.validate();
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    Navigator.of(context).pop(quiz);
  }

  @override
  Widget build(BuildContext context) {
    final total = _questions.fold<int>(0, (s, q) => s + q.points);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initial == null ? 'Nouveau QCM' : 'Modifier le QCM'),
        actions: [
          TextButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: const Text('Enregistrer'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _title,
            maxLength: ClassLimits.maxTitleChars,
            decoration: const InputDecoration(
                labelText: 'Titre du QCM', border: OutlineInputBorder()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _reveal,
            onChanged: (v) => setState(() => _reveal = v),
            title: const Text('Montrer la note à l’élève après l’envoi'),
          ),
          Text('${_questions.length} question(s) · $total point(s)',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          for (var i = 0; i < _questions.length; i++) _questionCard(i),
          const SizedBox(height: 8),
          if (_questions.length < ClassLimits.maxQuestions)
            OutlinedButton.icon(
              onPressed: () =>
                  setState(() => _questions.add(_QuestionDraft.blank())),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une question'),
            ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _questionCard(int i) {
    final q = _questions[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text('Question ${i + 1}',
                    style: Theme.of(context).textTheme.titleSmall),
              ),
              const Text('Points'),
              const SizedBox(width: 4),
              DropdownButton<int>(
                value: q.points,
                items: [
                  for (var p = 1; p <= ClassLimits.maxPoints; p++)
                    DropdownMenuItem(value: p, child: Text('$p')),
                ],
                onChanged: (v) => setState(() => q.points = v ?? 1),
              ),
              IconButton(
                tooltip: 'Supprimer la question',
                onPressed: _questions.length == 1
                    ? null
                    : () => setState(() {
                          _questions.removeAt(i).dispose();
                        }),
                icon: const Icon(Icons.delete_outline),
              ),
            ]),
            TextField(
              controller: q.text,
              maxLines: null,
              maxLength: ClassLimits.maxQuestionChars,
              decoration: const InputDecoration(labelText: 'Énoncé'),
            ),
            const Text('Cochez la ou les bonnes réponses :'),
            for (var c = 0; c < q.choices.length; c++)
              Row(children: [
                Checkbox(
                  value: q.correct.contains(c),
                  onChanged: (v) => setState(() {
                    v == true ? q.correct.add(c) : q.correct.remove(c);
                  }),
                ),
                Expanded(
                  child: TextField(
                    controller: q.choices[c],
                    maxLength: ClassLimits.maxChoiceChars,
                    decoration: InputDecoration(
                        hintText: 'Choix ${c + 1}', counterText: ''),
                  ),
                ),
                IconButton(
                  tooltip: 'Retirer ce choix',
                  onPressed: q.choices.length <= ClassLimits.minChoices
                      ? null
                      : () => setState(() {
                            q.choices.removeAt(c).dispose();
                            final shifted = {
                              for (final k in q.correct)
                                if (k != c) k > c ? k - 1 : k
                            };
                            q.correct
                              ..clear()
                              ..addAll(shifted);
                          }),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ]),
            if (q.choices.length < ClassLimits.maxChoices)
              TextButton.icon(
                onPressed: () =>
                    setState(() => q.choices.add(TextEditingController())),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Ajouter un choix'),
              ),
          ],
        ),
      ),
    );
  }
}
