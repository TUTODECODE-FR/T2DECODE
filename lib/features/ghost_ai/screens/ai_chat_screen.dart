// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/features/ghost_ai/providers/ai_tutor_provider.dart';
import 'package:tutodecode/features/ghost_ai/service/ollama_service.dart';
import 'package:tutodecode/features/courses/service/rag_service.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:heroicons_flutter/heroicons_flutter.dart';
import 'package:tutodecode/core/theme/tdc_icons.dart';
import 'package:tutodecode/core/widgets/tdc_bug_report.dart';
import 'package:tutodecode/core/widgets/tdc_mascot.dart';
import 'package:tutodecode/core/widgets/tdc_states.dart';
import 'package:tutodecode/core/widgets/tdc_transitions.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';

// ─── Prompt système ──────────────────────────────────────────────────────────
const _kSystem =
    '''Tu es Ghost, assistant technique de T2DECODE. Regles strictes :
- Reponds en francais, TOUJOURS court et direct (3-5 lignes max pour une question simple)
- PAS d'introduction, PAS de recapitulatif, PAS de "Bien sur !"
- Va droit au but : reponds uniquement a ce qui est demande
- Code uniquement si la question porte sur du code, sinon texte simple
- Si la reponse necessite un exemple, 1 seul exemple concis suffit
- Jamais de listes a puces si une phrase suffit
- Si la demande est ambigue, pose 1-2 questions de clarification AVANT de conclure
- Si tu n'es pas certain, dis-le clairement et propose une verification/une methode
- Fais un effort de comprehension: reformule en 1 phrase ce que l'utilisateur veut faire''';

class AIChatScreen extends StatefulWidget {
  const AIChatScreen({super.key});
  @override
  State<AIChatScreen> createState() => _AIChatScreenState();
}

class _AIChatScreenState extends State<AIChatScreen>
    with TickerProviderStateMixin {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _inputFocus = FocusNode();
  final List<_Msg> _msgs = [];

  bool _streaming = false;
  StreamSubscription? _sub;

  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final aiTutor = context.read<AiTutorProvider>();
      aiTutor.checkOllamaConnection();
      _updateShell(aiTutor);
      _requestInputFocus();
    });
  }

  void _requestInputFocus() {
    if (!mounted) return;
    _inputFocus.requestFocus();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _inputFocus.requestFocus();
    });
    Future.delayed(const Duration(milliseconds: 800), () {
      if (mounted && !_inputFocus.hasFocus) _inputFocus.requestFocus();
    });
  }

  void _updateShell(AiTutorProvider aiTutor) {
    final running = aiTutor.isConnected;
    context.read<ShellProvider>().updateShell(
      title: 'Ghost AI',
      showBackButton: true,
      actions: [
        if (running && aiTutor.availableModels.isNotEmpty)
          _buildModelPicker(context, aiTutor),
        if (_msgs.isNotEmpty)
          IconButton(
            icon: const Icon(HeroiconsOutline.trash,
                color: TdcColors.textMuted, size: TdcIconSize.active),
            onPressed: () => _clear(aiTutor),
            tooltip: 'Effacer la conversation',
          ),
      ],
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _pulseCtrl.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _detect() {
    context.read<AiTutorProvider>().checkOllamaConnection();
  }

  void _scrollBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _handleUnconnectedOllama(String text, AiTutorProvider aiTutor) {
    setState(() {
      _msgs.add(_Msg(role: 'user', text: text));
      _msgs.add(const _Msg(
        role: 'assistant',
        text: 'Ghost AI a besoin d’Ollama, l’IA locale, pour répondre. '
            'Lancez « ollama serve » sur cet appareil ou ouvrez la configuration. '
            'Le reste de T2DECODE fonctionne sans IA.',
      ));
    });
    _scrollBottom();
    _updateShell(aiTutor);
  }

  void _onStreamData(dynamic chunk) {
    if (!mounted) return;
    setState(() {
      final last = _msgs.last;
      if (chunk.isThinking) {
        _msgs[_msgs.length - 1] = last.withThinking(last.thinking + chunk.text);
      } else {
        _msgs[_msgs.length - 1] = last.withText(last.text + chunk.text);
      }
    });
    _scrollBottom();
  }

  void _onStreamDone() {
    if (!mounted) return;
    final last = _msgs.isNotEmpty ? _msgs.last : null;
    if (last != null &&
        last.role == 'assistant' &&
        last.text.isEmpty &&
        last.thinking.isNotEmpty) {
      setState(() {
        _msgs[_msgs.length - 1] =
            _Msg(role: 'assistant', text: last.thinking, thinking: '');
      });
    }
    setState(() => _streaming = false);
  }

  void _onStreamError(dynamic e, AiTutorProvider aiTutor) {
    if (!mounted) return;
    setState(() {
      _msgs[_msgs.length - 1] = _Msg(
        role: 'error',
        text: 'Ghost AI a perdu le fil avec Ollama. '
            'Vérifiez qu’il tourne (ollama serve), puis réessayez.',
        detail: e.toString(),
      );
      _streaming = false;
    });
    aiTutor.checkOllamaConnection();
    _updateShell(aiTutor);
  }

  Future<void> _startOllamaStream(
      String text, String modelSelected, AiTutorProvider aiTutor) async {
    final history = _msgs
        .where((m) => m.role != 'error' && m.text.isNotEmpty)
        .map((m) => {'role': m.role, 'content': m.text})
        .toList(growable: false);

    try {
      final contextText = await RagService().findRelevantContext(text);
      final finalSystemPrompt = contextText != null
          ? "$_kSystem\n\nCONTEXTE RELEVANT DES COURS :\n$contextText"
          : _kSystem;

      _sub = OllamaService.stream(modelSelected, history,
              system: finalSystemPrompt)
          .listen(
        _onStreamData,
        onDone: _onStreamDone,
        onError: (e) => _onStreamError(e, aiTutor),
        cancelOnError: true,
      );
    } catch (e) {
      setState(() {
        _msgs[_msgs.length - 1] = _Msg(
          role: 'error',
          text: 'Ghost AI n’a pas pu démarrer la réponse. '
              'Vérifiez qu’Ollama tourne, puis réessayez.',
          detail: e.toString(),
        );
        _streaming = false;
      });
    }
  }

  Future<void> _send(AiTutorProvider aiTutor) async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _streaming) return;

    _inputCtrl.clear();
    _requestInputFocus();

    final hasModels = aiTutor.availableModels.isNotEmpty;
    String? modelSelected;
    if (aiTutor.availableModels.contains(aiTutor.selectedModel)) {
      modelSelected = aiTutor.selectedModel;
    } else {
      modelSelected = hasModels ? aiTutor.availableModels.first : null;
    }

    if (!aiTutor.isConnected || modelSelected == null) {
      _handleUnconnectedOllama(text, aiTutor);
      return;
    }

    setState(() {
      _msgs.add(_Msg(role: 'user', text: text));
      _msgs.add(const _Msg(role: 'assistant', text: ''));
      _streaming = true;
    });
    _scrollBottom();
    _updateShell(aiTutor);

    await _startOllamaStream(text, modelSelected, aiTutor);
  }

  void _retryLast(AiTutorProvider aiTutor) {
    final last = _msgs.lastWhere((m) => m.role == 'user',
        orElse: () => const _Msg(role: 'user', text: ''));
    if (last.text.isEmpty) return;
    setState(() {
      while (_msgs.isNotEmpty && _msgs.last.role != 'user') {
        _msgs.removeLast();
      }
      if (_msgs.isNotEmpty) _msgs.removeLast();
    });
    _inputCtrl.text = last.text;
    _send(aiTutor);
  }

  void _stop() {
    _sub?.cancel();
    setState(() => _streaming = false);
  }

  void _clear(AiTutorProvider aiTutor) {
    setState(() => _msgs.clear());
    _updateShell(aiTutor);
  }

  @override
  Widget build(BuildContext context) {
    final aiTutor = context.watch<AiTutorProvider>();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateShell(aiTutor);
    });

    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final courseTitle = args?['title'] as String?;

    return Material(
      color: TdcColors.bg,
      child: SelectionArea(
        child: Column(children: [
          if (aiTutor.isCheckingOllama)
            const LinearProgressIndicator(
                color: TdcColors.accent,
                backgroundColor: Colors.transparent,
                minHeight: 1),
          _buildStatusHeader(aiTutor),
          if (courseTitle != null) _buildContextBadge(context, courseTitle),
          Expanded(
              child: _msgs.isEmpty
                  ? _buildEmpty(aiTutor)
                  : _buildMessages(context)),
          if (_streaming) _buildStreamingBar(context),
          _buildInput(context, aiTutor),
        ]),
      ),
    );
  }

  /// Icon only on narrow screens (tooltip keeps the label).
  Widget _headerAction(
      IconData icon, String label, VoidCallback onPressed, bool compact) {
    if (compact) {
      return IconButton(
        onPressed: onPressed,
        tooltip: label,
        icon: Icon(icon, size: 16),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: EdgeInsets.zero,
      );
    }
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: TextButton.styleFrom(
          padding: EdgeInsets.zero, minimumSize: Size.zero),
    );
  }

  Widget _buildStatusHeader(AiTutorProvider aiTutor) {
    final running = aiTutor.isConnected;
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: TdcColors.surface.withValues(alpha: 0.5),
        border: Border(
            bottom: BorderSide(color: TdcColors.border.withValues(alpha: 0.3))),
      ),
      child: Row(children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: running ? TdcColors.info : TdcColors.textMuted,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            running
                ? 'IA locale disponible'
                : 'IA locale en attente d’Ollama (optionnelle)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: running ? TdcColors.info : TdcColors.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (!running && !aiTutor.isCheckingOllama) ...[
          _headerAction(TdcIcons.retry, 'Détecter Ollama', _detect, compact),
          const SizedBox(width: 8),
          _headerAction(HeroiconsOutline.adjustmentsHorizontal, 'Configurer',
              () => Navigator.pushNamed(context, '/ai-config'), compact),
        ],
      ]),
    );
  }

  Widget _buildModelPicker(BuildContext context, AiTutorProvider aiTutor) {
    final hasModels = aiTutor.availableModels.isNotEmpty;
    String? modelSelected;
    if (aiTutor.availableModels.contains(aiTutor.selectedModel)) {
      modelSelected = aiTutor.selectedModel;
    } else {
      modelSelected = hasModels ? aiTutor.availableModels.first : null;
    }

    return Center(
      child: Container(
        height: 32,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: TdcColors.bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: TdcColors.border),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: modelSelected,
            items: aiTutor.availableModels
                .map((m) => DropdownMenuItem(
                      value: m,
                      child: Text(m.split(':').first,
                          style: const TextStyle(
                              color: TdcColors.textPrimary, fontSize: 12)),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                aiTutor.selectModel(v);
                _updateShell(aiTutor);
              }
            },
            dropdownColor: TdcColors.surface,
            icon: const Icon(HeroiconsMini.chevronDown, size: 16),
          ),
        ),
      ),
    );
  }

  Widget _buildContextBadge(BuildContext context, String title) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: TdcColors.accent.withValues(alpha: 0.1),
      child: Row(children: [
        const Icon(HeroiconsOutline.bookOpen,
            size: 14, color: TdcColors.accent),
        const SizedBox(width: 8),
        const Text('FOCUS : ',
            style: TextStyle(
                color: TdcColors.accent,
                fontSize: 10,
                fontWeight: FontWeight.bold)),
        Expanded(
            child: Text(title,
                style: TextStyle(color: TdcColors.textSecondary, fontSize: 10),
                overflow: TextOverflow.ellipsis)),
      ]),
    );
  }

  static const _starters = [
    'Explique chmod 755 en une phrase',
    'Qu’est-ce qu’un masque /24 ?',
    'Comment fonctionne une clé SSH ?',
  ];

  Widget _buildEmpty(AiTutorProvider aiTutor) {
    if (aiTutor.isCheckingOllama && !aiTutor.hasCheckedOllama) {
      return Center(
        child: SizedBox(width: 420, child: TdcSkeleton.lines(count: 3)),
      );
    }
    if (!aiTutor.isConnected) {
      return TdcErrorState(
        pose: TdcMascotPose.offline,
        title: 'Ghost AI attend Ollama',
        message: 'L’IA locale est optionnelle : tout le reste de T2DECODE '
            'fonctionne sans elle. Lancez « ollama serve » puis détectez-le.',
        primary: TdcStateAction(
            icon: TdcIcons.retry, label: 'Détecter Ollama', onPressed: _detect),
        secondary: TdcStateAction(
            icon: HeroiconsOutline.adjustmentsHorizontal,
            label: 'Configurer l’IA',
            onPressed: () => Navigator.pushNamed(context, '/ai-config')),
        report: (aiTutor.errorMessage ?? '').isEmpty
            ? null
            : TdcBugReport(
                where: 'Chat IA',
                summary: 'Ollama non détecté',
                details: aiTutor.errorMessage),
      );
    }
    return TdcEmptyState(
      pose: TdcMascotPose.idle,
      title: 'Ghost AI est prêt',
      subtitle: 'IA 100 % locale. Posez une question ou partez d’une piste.',
      suggestions: [
        for (final q in _starters)
          TdcSuggestion(q, () {
            _inputCtrl.text = q;
            _send(aiTutor);
          }),
      ],
    );
  }

  Widget _buildMessages(BuildContext context) {
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.all(20),
      itemCount: _msgs.length,
      itemBuilder: (_, i) => TdcStaggered(
        key: ValueKey('msg_$i'),
        index: 0,
        child: _buildMessage(context, _msgs[i]),
      ),
    );
  }

  Widget _buildMessage(BuildContext context, _Msg msg) {
    final isUser = msg.role == 'user';
    final isError = msg.role == 'error';

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        decoration: BoxDecoration(
          color: isUser
              ? TdcColors.accent.withValues(alpha: 0.1)
              : TdcColors.surface,
          borderRadius: TdcRadius.md,
          border: Border.all(
              color: isUser
                  ? TdcColors.accent.withValues(alpha: 0.3)
                  : isError
                      ? TdcColors.info.withValues(alpha: 0.4)
                      : TdcColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (msg.thinking.isNotEmpty) ...[
              Text('Réflexion...',
                  style: TextStyle(
                      color: TdcColors.accent.withValues(alpha: 0.5),
                      fontSize: 10,
                      fontStyle: FontStyle.italic)),
              const SizedBox(height: 4),
              Text(msg.thinking,
                  style: const TextStyle(
                      color: TdcColors.textMuted, fontSize: 12)),
              const Divider(height: 16),
            ],
            if (msg.text.isEmpty && !isUser)
              SizedBox(width: 240, child: TdcSkeleton.lines(count: 2))
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isError) ...[
                    const Icon(TdcIcons.info,
                        size: TdcIconSize.active, color: TdcColors.info),
                    const SizedBox(width: TdcSpacing.sm),
                  ],
                  Flexible(
                    child: Text(msg.text,
                        style: const TextStyle(
                            color: TdcColors.textPrimary,
                            fontSize: 14,
                            height: 1.5)),
                  ),
                ],
              ),
            if (isError) ...[
              const SizedBox(height: TdcSpacing.ms),
              Wrap(spacing: TdcSpacing.sm, children: [
                TextButton.icon(
                  onPressed: () => _retryLast(context.read<AiTutorProvider>()),
                  icon: const Icon(TdcIcons.retry, size: TdcIconSize.badge),
                  label: const Text('Réessayer'),
                ),
                TextButton.icon(
                  onPressed: () => showTdcBugReportSheet(
                      context,
                      TdcBugReport(
                          where: 'Chat IA',
                          summary: msg.text,
                          details: msg.detail)),
                  icon: const Icon(TdcIcons.reportBug, size: TdcIconSize.badge),
                  label: const Text('Signaler ce bug à l’équipe'),
                  style: TextButton.styleFrom(
                      foregroundColor: TdcColors.textMuted),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStreamingBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: TdcColors.surface,
      child: Row(children: [
        const TdcMascot(pose: TdcMascotPose.scan, size: 20),
        const SizedBox(width: TdcSpacing.sm),
        const Text('Ghost AI rédige…',
            style: TextStyle(color: TdcColors.textMuted, fontSize: 12)),
        const Spacer(),
        TextButton.icon(
            onPressed: _stop,
            icon: const Icon(HeroiconsOutline.stop, size: TdcIconSize.badge),
            label: const Text('Arrêter la réponse',
                style: TextStyle(fontSize: 12)),
            style:
                TextButton.styleFrom(foregroundColor: TdcColors.textSecondary)),
      ]),
    );
  }

  Widget _buildInput(BuildContext context, AiTutorProvider aiTutor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: TdcColors.surface,
        border: Border(top: BorderSide(color: TdcColors.border)),
      ),
      child: Row(children: [
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: TextField(
              controller: _inputCtrl,
              focusNode: _inputFocus,
              enabled: true,
              autofocus: true,
              onSubmitted: (_) => _send(aiTutor),
              onTap: _requestInputFocus, // Forcer le focus au clic
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              style:
                  const TextStyle(color: TdcColors.textPrimary, fontSize: 14),
              cursorColor: TdcColors.accent,
              decoration: InputDecoration(
                hintText: 'Posez une question...',
                hintStyle: const TextStyle(color: TdcColors.textMuted),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: _streaming ? null : () => _send(aiTutor),
          tooltip: 'Envoyer',
          icon: Icon(HeroiconsOutline.paperAirplane,
              color: _streaming ? TdcColors.textMuted : TdcColors.accent),
        ),
      ]),
    );
  }
}

class _Msg {
  final String role, text, thinking;

  /// Raw technical detail of an error, only shown in the local bug report.
  final String? detail;
  const _Msg(
      {required this.role,
      required this.text,
      this.thinking = '',
      this.detail});
  _Msg withText(String t) => _Msg(role: role, text: t, thinking: thinking);
  _Msg withThinking(String t) => _Msg(role: role, text: text, thinking: t);
}
