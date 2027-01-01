// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Écran d'un lab de fin de cours : scénario, terminal virtuel préparé, étapes
// cochées automatiquement après chaque commande, bilan à la fin.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/lab/services/virtual_shell.dart';
import 'package:tutodecode/widgets/blocked_markdown_image.dart';
import '../data/course_lab.dart';

class CourseLabScreen extends StatefulWidget {
  const CourseLabScreen({
    super.key,
    required this.lab,
    this.onFinished,
    this.finishCta = 'Continuer',
  });

  final CourseLab lab;

  /// Si fourni (ex. first-run d'accueil), un bouton [finishCta] s'affiche
  /// une fois le lab terminé et l'appelant décide de la suite.
  final VoidCallback? onFinished;
  final String finishCta;

  @override
  State<CourseLabScreen> createState() => _CourseLabScreenState();
}

class _CourseLabScreenState extends State<CourseLabScreen> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  late VirtualShell _shell;
  final List<String> _lines = [];
  final List<String> _commands = [];
  int _historyIndex = 0;
  final Set<int> _hints = {};
  late List<bool> _done;
  bool _celebrated = false;

  CourseLab get _lab => widget.lab;
  bool get _finished => _done.every((d) => d);

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _restart() {
    _shell = _lab.createShell();
    _lines
      ..clear()
      ..add('Terminal du lab. Tape help pour la liste des commandes.');
    _commands.clear();
    _hints.clear();
    _celebrated = false;
    _evaluate();
  }

  void _onLabFinished() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: TdcColors.success,
        duration: Duration(seconds: 4),
        content: Text(
          'Lab terminé — tu viens de le FAIRE, pas seulement de le lire.',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  void _evaluate() {
    _done = [for (final s in _lab.steps) s.done(_shell, _commands)];
  }

  void _run(String raw) {
    final cmd = raw.trim();
    setState(() {
      _lines.add('\u0001${_shell.prompt}$cmd');
      if (cmd.isNotEmpty) {
        _commands.add(cmd);
        for (final l in _shell.execute(cmd)) {
          if (l == '__CLEAR__') {
            _lines.clear();
          } else {
            _lines.add(l);
          }
        }
        if (_lines.length > 500) _lines.removeRange(0, _lines.length - 500);
      }
      _historyIndex = _commands.length;
      _evaluate();
    });
    if (_finished && !_celebrated) {
      _celebrated = true;
      _onLabFinished();
    }
    _input.clear();
    _inputFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _recall(int delta) {
    if (_commands.isEmpty) return;
    final i = (_historyIndex + delta).clamp(0, _commands.length);
    _historyIndex = i;
    _input.text = i < _commands.length ? _commands[i] : '';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final doneCount = _done.where((d) => d).length;
    return Scaffold(
      backgroundColor: TdcColors.bg,
      appBar: AppBar(
        backgroundColor: TdcColors.surface,
        foregroundColor: TdcColors.textPrimary,
        title: Text('Lab : ${_lab.title}'),
        actions: [
          IconButton(
            key: const Key('lab-restart'),
            tooltip: 'Recommencer le lab',
            onPressed: () => setState(_restart),
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_lab.scenario.trim().isNotEmpty) _markdown(_lab.scenario),
              const SizedBox(height: 12),
              _terminal(),
              const SizedBox(height: 16),
              Text(
                'ÉTAPES ($doneCount/${_lab.steps.length})',
                style: const TextStyle(
                  color: TdcColors.accent,
                  fontFamily: 'Aileron',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _lab.steps.length; i++) _step(i),
              if (_finished) _debrief(),
              if (_finished && widget.onFinished != null) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const Key('lab-finish-cta'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: TdcColors.accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: widget.onFinished,
                    child: Text(
                      widget.finishCta,
                      style: const TextStyle(
                        fontFamily: 'Aileron',
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _markdown(String data) => MarkdownBody(
        data: data,
        selectable: true,
        imageBuilder: blockedMarkdownImage,
        styleSheet: MarkdownStyleSheet(
          p: const TextStyle(
              color: TdcColors.textPrimary, fontSize: 15, height: 1.5),
          code: const TextStyle(
              fontFamily: 'monospace',
              color: TdcColors.accent,
              backgroundColor: TdcColors.surfaceAlt),
          listBullet: const TextStyle(color: TdcColors.textPrimary),
          strong: const TextStyle(
              color: TdcColors.textPrimary, fontWeight: FontWeight.w700),
        ),
      );

  Widget _step(int i) {
    final s = _lab.steps[i];
    final ok = _done[i];
    return Container(
      key: Key('lab-step-$i'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TdcColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: ok ? TdcColors.success : TdcColors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 20,
                  color: ok ? TdcColors.success : TdcColors.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${i + 1}. ${s.task}',
                    style: const TextStyle(
                        color: TdcColors.textPrimary, height: 1.4)),
              ),
              if (s.hint.isNotEmpty && !ok)
                TextButton(
                  onPressed: () => setState(() =>
                      _hints.contains(i) ? _hints.remove(i) : _hints.add(i)),
                  child: Text(_hints.contains(i) ? 'Masquer' : 'Indice'),
                ),
            ],
          ),
          if (_hints.contains(i) && !ok)
            Padding(
              padding: const EdgeInsets.only(left: 30, top: 4),
              child: Text(s.hint,
                  style: const TextStyle(
                      color: TdcColors.textSecondary, height: 1.4)),
            ),
        ],
      ),
    );
  }

  Widget _debrief() => Container(
        key: const Key('lab-debrief'),
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: TdcColors.success.withValues(alpha: 0.06),
          border: const Border(
              left: BorderSide(color: TdcColors.success, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lab réussi.',
                style: TextStyle(
                    color: TdcColors.success,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
            if (_lab.debrief.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              _markdown(_lab.debrief),
            ],
          ],
        ),
      );

  Widget _terminal() {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.4);
    return Container(
      height: 340,
      decoration: BoxDecoration(
        color: TdcColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: TdcColors.border),
      ),
      padding: const EdgeInsets.all(10),
      child: GestureDetector(
        onTap: () => _inputFocus.requestFocus(),
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                itemCount: _lines.length,
                itemBuilder: (context, i) {
                  final l = _lines[i];
                  final prompt = l.startsWith('\u0001');
                  return SelectableText(
                    prompt ? l.substring(1) : l,
                    style: mono.copyWith(
                        color:
                            prompt ? TdcColors.accent : TdcColors.textPrimary),
                  );
                },
              ),
            ),
            Row(
              children: [
                Text(_shell.prompt,
                    style: mono.copyWith(
                        color: TdcColors.accent, fontWeight: FontWeight.bold)),
                Expanded(
                  child: Focus(
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                        _recall(-1);
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                        _recall(1);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      key: const Key('lab-input'),
                      controller: _input,
                      focusNode: _inputFocus,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: mono.copyWith(color: TdcColors.textPrimary),
                      cursorColor: TdcColors.accent,
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 4),
                      ),
                      onSubmitted: _run,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
