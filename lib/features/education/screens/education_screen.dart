// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>

import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/education/classroom/classroom_models.dart';
import 'package:tutodecode/features/education/classroom/classroom_server.dart';
import 'package:tutodecode/features/education/classroom/session_crypto.dart';
import 'package:tutodecode/features/education/providers/education_provider.dart';
import 'package:tutodecode/features/education/screens/quiz_editor_screen.dart';
import 'package:tutodecode/features/education/screens/student_classroom_view.dart';

enum ClassroomRole { both, teacher, student }

/// Mode classe : l'enseignant diffuse un QCM sur le réseau local, les élèves
/// répondent depuis leur T2DECODE, la note est calculée chez l'enseignant.
class EducationScreen extends StatefulWidget {
  final ClassroomRole role;
  const EducationScreen({super.key, this.role = ClassroomRole.both});

  @override
  State<EducationScreen> createState() => _EducationScreenState();
}

class _EducationScreenState extends State<EducationScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        context.read<ShellProvider>().updateShell(
              title: 'Mode classe',
              showBackButton: widget.role == ClassroomRole.both,
            );
      } catch (_) {
        // Pas de coquille (applis dédiées prof / élève).
      }
      if (widget.role != ClassroomRole.student) {
        context.read<EducationProvider>().ensureLoaded();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    switch (widget.role) {
      case ClassroomRole.teacher:
        return const TdcPageWrapper(child: _Ink(child: _TeacherPanel()));
      case ClassroomRole.student:
        return const TdcPageWrapper(child: _Ink(child: StudentClassroomView()));
      case ClassroomRole.both:
        return const DefaultTabController(
          length: 2,
          child: TdcPageWrapper(
            child: _Ink(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TabBar(tabs: [
                  Tab(icon: Icon(Icons.co_present), text: 'Enseignant'),
                  Tab(icon: Icon(Icons.school), text: 'Élève'),
                ]),
                SizedBox(height: 16),
                Expanded(
                  child: TabBarView(children: [
                    _TeacherPanel(),
                    StudentClassroomView(),
                  ]),
                ),
              ],
            )),
          ),
        );
    }
  }
}

/// Surface Material transparente sous le fond animé de la page : les tuiles
/// et boutons y dessinent leurs effets d'appui (sinon masqués).
class _Ink extends StatelessWidget {
  final Widget child;
  const _Ink({required this.child});
  @override
  Widget build(BuildContext context) =>
      Material(type: MaterialType.transparency, child: child);
}

class _TeacherPanel extends StatelessWidget {
  const _TeacherPanel();

  @override
  Widget build(BuildContext context) {
    final edu = context.watch<EducationProvider>();
    return edu.session == null ? const _QuizLibrary() : const _LiveSession();
  }
}

// ─── Bibliothèque de QCM + réglages ──────────────────────────────────────
class _QuizLibrary extends StatelessWidget {
  const _QuizLibrary();

  Future<void> _edit(BuildContext context, [ClassQuiz? initial]) async {
    final edu = context.read<EducationProvider>();
    final quiz = await Navigator.of(context).push<ClassQuiz>(
      MaterialPageRoute(builder: (_) => QuizEditorScreen(initial: initial)),
    );
    if (quiz != null) await edu.saveQuiz(quiz);
  }

  Future<void> _fromCourse(BuildContext context) async {
    List<Course> courses = const [];
    try {
      courses = context
          .read<CoursesProvider>()
          .courses
          .where((c) => c.chapters.any((ch) => (ch.quiz ?? []).isNotEmpty))
          .toList();
    } catch (_) {
      // Pas de catalogue (appli enseignant dédiée).
    }
    if (courses.isEmpty) {
      _snack(context, 'Aucun cours avec quiz disponible.');
      return;
    }
    final course = await showDialog<Course>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Importer les questions d’un cours'),
        children: [
          for (final c in courses)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, c),
              child: Text(c.title),
            ),
        ],
      ),
    );
    if (course == null || !context.mounted) return;
    final draft = EducationProvider.fromCourse(course);
    if (draft.questions.isEmpty) {
      _snack(context, 'Ce cours n’a pas de question exploitable.');
      return;
    }
    await _edit(context, draft);
  }

  Future<void> _fromAi(BuildContext context) async {
    final edu = context.read<EducationProvider>();
    var model = 'qwen2.5:1.5b';
    try {
      model = context.read<SettingsProvider>().ollamaModel;
    } catch (_) {}
    final topic = await _prompt(context, 'Sujet du QCM (IA locale Ollama)');
    if (topic == null || topic.trim().isEmpty || !context.mounted) return;
    _snack(context, 'Génération en cours…');
    final draft = await edu.generateWithAi(topic, model);
    if (!context.mounted) return;
    if (draft == null) {
      _snack(context, 'Échec : Ollama est-il lancé avec un modèle installé ?');
      return;
    }
    await _edit(context, draft);
  }

  @override
  Widget build(BuildContext context) {
    final edu = context.watch<EducationProvider>();
    return ListView(children: [
      Text('Vos QCM', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      const Text('Créez un QCM, lancez la session, affichez le code au '
          'tableau : les élèves rejoignent depuis l’onglet Élève de T2DECODE, '
          'sur le même réseau. La note est calculée sur ce poste.'),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add),
            label: const Text('Nouveau QCM')),
        OutlinedButton.icon(
            onPressed: () => _fromCourse(context),
            icon: const Icon(Icons.menu_book),
            label: const Text('Depuis un cours')),
        OutlinedButton.icon(
            onPressed: () => _fromAi(context),
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('Brouillon par IA')),
      ]),
      if (edu.error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(edu.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      const SizedBox(height: 12),
      if (edu.quizzes.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Aucun QCM pour l’instant.', textAlign: TextAlign.center),
        ),
      for (final q in edu.quizzes)
        Card(
          child: ListTile(
            title: Text(q.title),
            subtitle: Text(
                '${q.questions.length} question(s) · ${q.totalPoints} pt(s)'),
            trailing: Wrap(children: [
              IconButton(
                  tooltip: 'Modifier',
                  onPressed: () => _edit(context, q),
                  icon: const Icon(Icons.edit_outlined)),
              IconButton(
                  tooltip: 'Supprimer',
                  onPressed: () async {
                    if (await _confirm(context, 'Supprimer « ${q.title} » ?')) {
                      await edu.deleteQuiz(q.id);
                    }
                  },
                  icon: const Icon(Icons.delete_outline)),
              IconButton(
                  tooltip: 'Lancer la session',
                  onPressed: edu.busy ? null : () => edu.startSession(q),
                  icon: const Icon(Icons.play_arrow)),
            ]),
          ),
        ),
      const Divider(height: 32),
      const _Settings(),
    ]);
  }
}

class _Settings extends StatefulWidget {
  const _Settings();
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  final _port = TextEditingController();
  final _name = TextEditingController();
  bool _dirty = false;

  @override
  void dispose() {
    _port.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final edu = context.watch<EducationProvider>();
    // Recopie les réglages chargés sans réécrire un texte identique (chaque
    // affectation notifie le champ et relancerait une construction).
    if (!_dirty) {
      if (_port.text != '${edu.port}') _port.text = '${edu.port}';
      if (_name.text != edu.className) _name.text = edu.className;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Réglages', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, children: [
        SizedBox(
          width: 260,
          child: TextField(
            controller: _name,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(
                labelText: 'Nom de la classe', border: OutlineInputBorder()),
          ),
        ),
        SizedBox(
          width: 140,
          child: TextField(
            controller: _port,
            onChanged: (_) => _dirty = true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
                labelText: 'Port', border: OutlineInputBorder()),
          ),
        ),
        OutlinedButton(
          onPressed: () async {
            final p = int.tryParse(_port.text) ?? -1;
            if (!ClassProtocol.validPort(p)) {
              _snack(context, 'Port entre 1024 et 65535.');
              return;
            }
            await edu.saveSettings(port: p, className: _name.text);
            _dirty = false;
            if (context.mounted) _snack(context, 'Réglages enregistrés.');
          },
          child: const Text('Enregistrer'),
        ),
      ]),
    ]);
  }
}

// ─── Session en cours ────────────────────────────────────────────────────
class _LiveSession extends StatelessWidget {
  const _LiveSession();

  Future<void> _export(BuildContext context, EducationProvider edu) async {
    final csv = edu.exportCsv();
    if (csv == null) return;
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    try {
      final loc = await getSaveLocation(
          suggestedName: 'notes-$stamp.csv',
          acceptedTypeGroups: const [
            XTypeGroup(label: 'CSV', extensions: ['csv'])
          ]);
      if (loc == null) return;
      // BOM UTF-8 : accents corrects à l'ouverture dans un tableur.
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
      await XFile.fromData(bytes, mimeType: 'text/csv').saveTo(loc.path);
      if (context.mounted) _snack(context, 'Notes exportées.');
    } on UnimplementedError {
      // Pas de boîte « Enregistrer sous » (Android) : presse-papiers.
      await Clipboard.setData(ClipboardData(text: csv));
      if (context.mounted) _snack(context, 'Notes copiées (format CSV).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final edu = context.watch<EducationProvider>();
    final s = edu.session!;
    final students = edu.students;
    final done = students.where((e) => e.submitted).length;
    final theme = Theme.of(context);
    final addresses = edu.localIps.isEmpty
        ? ['(adresse IP introuvable)']
        : [for (final ip in edu.localIps) '$ip:${edu.boundPort}'];
    return ListView(children: [
      Text(s.quiz.title, style: theme.textTheme.titleLarge),
      Text('${s.className} · ${s.quiz.questions.length} question(s) · '
          '${s.quiz.totalPoints} pt(s)'),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            const Text('Code de session à afficher au tableau'),
            const SizedBox(height: 8),
            FittedBox(
              child: SelectableText(
                SessionCrypto.formatCode(s.fullCode),
                style: theme.textTheme.displaySmall?.copyWith(
                    fontFamily: 'monospace', fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Text('Adresse : ${addresses.join('  ou  ')}',
                textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(
                'Les élèves du même réseau voient ce poste automatiquement. '
                'Le code d’admission chiffre l’inscription ; chaque élève a ensuite sa propre clé.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (s.state == ClassState.waiting)
          FilledButton.icon(
              onPressed: () => edu.setClassState(ClassState.open),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Lancer l’épreuve')),
        if (s.state == ClassState.open)
          FilledButton.icon(
              onPressed: () async {
                if (await _confirm(context,
                    'Ramasser les copies ? Plus aucun envoi ne sera accepté.')) {
                  await edu.setClassState(ClassState.closed);
                }
              },
              icon: const Icon(Icons.stop),
              label: const Text('Ramasser les copies')),
        OutlinedButton.icon(
            onPressed: students.isEmpty ? null : () => _export(context, edu),
            icon: const Icon(Icons.download),
            label: const Text('Exporter les notes (CSV)')),
        OutlinedButton.icon(
            onPressed: () async {
              if (await _confirm(context,
                  'Terminer la session ? Les copies restent enregistrées sur ce poste.')) {
                await edu.stopSession();
              }
            },
            icon: const Icon(Icons.close),
            label: const Text('Terminer la session')),
      ]),
      const SizedBox(height: 16),
      Text(
          '${_stateLabel(s.state)} · ${students.length} élève(s) connecté(s) · '
          '$done copie(s) reçue(s)',
          style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      for (final st in students)
        ListTile(
          dense: true,
          leading: Icon(st.submitted
              ? Icons.check_circle_outline
              : Icons.radio_button_unchecked),
          title: Text(st.name),
          subtitle: Text(st.ip),
          trailing: Text(st.score == null
              ? '—'
              : '${st.score!.outOf20.toStringAsFixed(1)} / 20'
                  '  (${st.score!.points}/${st.score!.total})'),
        ),
    ]);
  }

  static String _stateLabel(ClassState s) {
    switch (s) {
      case ClassState.waiting:
        return 'En attente';
      case ClassState.open:
        return 'Épreuve en cours';
      case ClassState.closed:
        return 'Copies ramassées';
    }
  }
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));

Future<bool> _confirm(BuildContext context, String text) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmer')),
        ],
      ),
    ) ==
    true;

Future<String?> _prompt(BuildContext context, String label) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(labelText: label)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('Générer')),
      ],
    ),
  ).whenComplete(c.dispose);
}
