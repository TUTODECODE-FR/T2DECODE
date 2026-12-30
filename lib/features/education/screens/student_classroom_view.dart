// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tutodecode/features/education/classroom/classroom_client.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/classroom/classroom_server.dart';

/// Côté élève : trouver le poste enseignant, rejoindre, répondre au QCM.
class StudentClassroomView extends StatefulWidget {
  const StudentClassroomView({super.key});

  @override
  State<StudentClassroomView> createState() => _StudentClassroomViewState();
}

class _StudentClassroomViewState extends State<StudentClassroomView>
    with AutomaticKeepAliveClientMixin {
  // Garde la session élève quand on change d'onglet.
  @override
  bool get wantKeepAlive => true;

  final _discovery = TeacherDiscovery();
  StreamSubscription<List<DiscoveredTeacher>>? _discSub;
  List<DiscoveredTeacher> _teachers = [];
  bool _discoveryOk = true;

  final _address = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();

  ClassroomClient? _client;
  StudentView? _view;
  Timer? _poll;
  bool _busy = false;
  String? _message;
  final Map<String, Set<int>> _answers = {};

  @override
  void initState() {
    super.initState();
    _discSub = _discovery.changes.listen((t) {
      if (mounted) setState(() => _teachers = t);
    });
    _discovery.start().then((ok) {
      if (mounted) setState(() => _discoveryOk = ok);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _discSub?.cancel();
    _discovery.dispose();
    _client?.close();
    _address.dispose();
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final base = ClassroomClient.parseAddress(_address.text);
    if (base == null) {
      setState(() => _message = 'Adresse invalide (ex. 192.168.1.20:47801).');
      return;
    }
    if (cleanStudentName(_name.text) == null) {
      setState(() => _message = 'Indiquez votre nom (1 à 60 caractères).');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final c = ClassroomClient(base);
    try {
      await c.connect(_code.text);
      await c.join(_name.text);
      _client?.close();
      _client = c;
      _discovery.stop();
      await _refresh();
      _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
    } on ClassroomException catch (e) {
      c.close();
      _message = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _refresh() async {
    final c = _client;
    if (c == null) return;
    try {
      final v = await c.fetch();
      if (!mounted) return;
      setState(() {
        _view = v;
        _message = null;
      });
      if (v.submitted || v.state == ClassState.closed) _poll?.cancel();
    } on ClassroomException catch (e) {
      if (mounted) setState(() => _message = e.message);
    }
  }

  Future<void> _submit(StudentQuiz quiz) async {
    final unanswered =
        quiz.questions.where((q) => (_answers[q.id] ?? {}).isEmpty).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Envoyer la copie ?'),
        content: Text(unanswered == 0
            ? 'Vous ne pourrez plus la modifier.'
            : '$unanswered question(s) sans réponse. '
                'Vous ne pourrez plus modifier la copie.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Envoyer')),
        ],
      ),
    );
    if (ok != true || _client == null) return;
    setState(() => _busy = true);
    try {
      final v = await _client!.submit(quiz.id, {
        for (final e in _answers.entries)
          if (e.value.isNotEmpty) e.key: (e.value.toList()..sort()),
      });
      _poll?.cancel();
      _view = v;
      _message = null;
    } on ClassroomException catch (e) {
      _message = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final v = _view;
    Widget body;
    if (_client == null) {
      body = _joinForm();
    } else if (v == null || v.state == ClassState.waiting) {
      body = _info(
          Icons.hourglass_top,
          'Connecté en tant que ${_client!.name}.',
          'En attente du lancement de l’épreuve par l’enseignant…');
    } else if (v.submitted) {
      body = _info(
        Icons.check_circle_outline,
        'Copie envoyée.',
        v.points != null
            ? 'Résultat : ${v.points} / ${v.total} point(s).'
            : 'L’enseignant communiquera la note.',
      );
    } else if (v.state == ClassState.closed || v.quiz == null) {
      body = _info(Icons.lock_outline, 'Épreuve terminée.',
          'Les copies ont été ramassées.');
    } else {
      body = _quizForm(v.quiz!);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _info(IconData icon, String title, String text) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48),
          const SizedBox(height: 12),
          Text(title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(text, textAlign: TextAlign.center),
        ]),
      );

  Widget _joinForm() {
    return ListView(children: [
      Text('Postes enseignants détectés',
          style: Theme.of(context).textTheme.titleSmall),
      if (_teachers.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(_discoveryOk
              ? 'Recherche sur le réseau local… Sinon, saisissez l’adresse affichée par l’enseignant.'
              : 'Détection automatique indisponible : saisissez l’adresse affichée par l’enseignant.'),
        ),
      for (final t in _teachers)
        ListTile(
          leading: const Icon(Icons.cast_for_education),
          title: Text(t.name.isEmpty ? t.address : t.name),
          subtitle: Text('${t.quiz} · ${t.address}'),
          selected: _address.text == t.address,
          onTap: () => setState(() => _address.text = t.address),
        ),
      const SizedBox(height: 12),
      TextField(
        controller: _address,
        decoration: const InputDecoration(
            labelText: 'Adresse du poste enseignant',
            hintText: '192.168.1.20:47801',
            border: OutlineInputBorder()),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _code,
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        decoration: const InputDecoration(
            labelText: 'Code de session complet (au tableau)',
            hintText: 'ABCD-EFGH-JKMN-PQRS-TVWX',
            border: OutlineInputBorder()),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _name,
        maxLength: ClassLimits.maxNameChars,
        decoration: const InputDecoration(
            labelText: 'Nom et prénom', border: OutlineInputBorder()),
      ),
      FilledButton.icon(
        onPressed: _busy ? null : _join,
        icon: const Icon(Icons.login),
        label: const Text('Rejoindre la classe'),
      ),
    ]);
  }

  Widget _quizForm(StudentQuiz quiz) {
    return ListView(children: [
      Text(quiz.title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      for (var i = 0; i < quiz.questions.length; i++)
        _questionCard(i, quiz.questions[i]),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: _busy ? null : () => _submit(quiz),
        icon: const Icon(Icons.send),
        label: const Text('Envoyer ma copie'),
      ),
      const SizedBox(height: 24),
    ]);
  }

  Widget _questionCard(int i, StudentQuestion q) {
    final picked = _answers.putIfAbsent(q.id, () => <int>{});
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${i + 1}. ${q.text}',
                style: Theme.of(context).textTheme.titleSmall),
            Text(
                '${q.points} pt${q.points > 1 ? 's' : ''}'
                '${q.multiple ? ' · plusieurs réponses' : ''}',
                style: Theme.of(context).textTheme.bodySmall),
            if (q.multiple)
              for (var c = 0; c < q.choices.length; c++)
                CheckboxListTile(
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: picked.contains(c),
                  title: Text(q.choices[c]),
                  onChanged: (v) => setState(
                      () => v == true ? picked.add(c) : picked.remove(c)),
                )
            else
              RadioGroup<int>(
                groupValue: picked.isEmpty ? null : picked.first,
                onChanged: (v) => setState(() {
                  picked.clear();
                  if (v != null) picked.add(v);
                }),
                child: Column(children: [
                  for (var c = 0; c < q.choices.length; c++)
                    RadioListTile<int>(
                      dense: true,
                      value: c,
                      title: Text(q.choices[c]),
                    ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}
