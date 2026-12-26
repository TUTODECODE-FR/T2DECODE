// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_selector/file_selector.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:heroicons_flutter/heroicons_flutter.dart';
import 'package:tutodecode/core/theme/tdc_icons.dart';
import 'package:tutodecode/core/widgets/tdc_feedback.dart';

import 'package:tutodecode/core/responsive/responsive.dart';
import 'package:tutodecode/features/ghost_ai/service/ollama_service.dart';
import 'package:tutodecode/core/services/backup_service.dart';
import 'package:tutodecode/core/services/module_service.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/core/services/tdc_studio_document.dart';
import 'package:tutodecode/core/app_version.dart';
import './security_diagnostic_screen.dart';
import '../widgets/app_icon_picker.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  OllamaStatus? _status;
  final TextEditingController _hostController = TextEditingController();
  final BackupService _backup = BackupService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ShellProvider>().updateShell(
        title: 'Paramètres',
        showBackButton: true,
        actions: [],
      );
    });
    final settings = context.read<SettingsProvider>();
    _hostController.text = settings.ollamaUrl;
    _checkOllama();
  }

  Future<void> _checkOllama() async {
    final status = await OllamaService.checkStatus();
    setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final courses = context.watch<CoursesProvider>();

    return Scaffold(
      backgroundColor: TdcColors.bg,
      appBar: AppBar(
        title: const Text('Paramètres & Transparence'),
        backgroundColor: TdcColors.bg,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(TdcAdaptive.padding(context, TdcSpacing.xl)),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSecurityDiagnosticLink(),
                const SizedBox(height: TdcSpacing.lg),
                _buildNetworkSection(settings, courses),
                const SizedBox(height: TdcSpacing.lg),
                _buildAISection(settings),
                const SizedBox(height: TdcSpacing.lg),
                _buildPrivacySection(settings, courses),
                const SizedBox(height: TdcSpacing.lg),
                _buildPersonalizationSection(settings),
                const SizedBox(height: TdcSpacing.lg),
                _buildAboutSection(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSection(
      {required String title,
      required IconData icon,
      required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(TdcSpacing.lg),
      decoration: BoxDecoration(
        color: TdcColors.surface,
        borderRadius: TdcRadius.lg,
        border: Border.all(color: TdcColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: TdcColors.accent, size: 20),
              const SizedBox(width: 12),
              Text(title,
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: TdcColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildNetworkSection(
      SettingsProvider settings, CoursesProvider courses) {
    return _buildSection(
      title: 'Gestion de la Transparence Réseau',
      icon: HeroiconsOutline.globeAlt,
      children: [
        _buildSwitchTile(
          title: 'Mode Zéro Réseau (Ultra Sécurité)',
          subtitle:
              'Bloque toute requête HTTP (GitHub + Ollama inclus) sur toutes les plateformes',
          value: settings.zeroNetworkMode,
          onChanged: settings.setZeroNetworkMode,
        ),
        const SizedBox(height: 12),
        _buildSwitchTile(
          title: 'Mode Hors-ligne Global',
          subtitle: 'Coupe toute tentative de connexion (màj incluses)',
          value: settings.offlineMode,
          onChanged: settings.zeroNetworkMode ? null : settings.setOfflineMode,
        ),
        const SizedBox(height: 12),
        _buildSwitchTile(
          title: 'Cours depuis T2C Phantom',
          subtitle:
              'Au lancement, cherche une version plus récente de cours.tdc sur cours.t2c via T2C Phantom (réseau anonyme, sans GitHub). Signature TUTODECODE vérifiée ; redémarrage proposé.',
          value: settings.phantomCourses,
          onChanged: (settings.zeroNetworkMode || settings.offlineMode)
              ? null
              : settings.setPhantomCourses,
        ),
        const SizedBox(height: 12),
        const Text(
          'Mises à jour distantes désactivées : aucune synchronisation réseau.',
          style:
              TextStyle(color: TdcColors.textMuted, fontSize: 12, height: 1.3),
        ),
        if (settings.zeroNetworkMode) ...[
          const SizedBox(height: 8),
          const Text(
            'Réseau désactivé : aucune synchronisation et aucune IA distante/locale via HTTP ne pourra fonctionner.',
            style:
                TextStyle(color: TdcColors.warning, fontSize: 12, height: 1.3),
          ),
        ],
        _buildModuleManagementSection(courses),
      ],
    );
  }

  Widget _buildAISection(SettingsProvider settings) {
    return _buildSection(
      title: 'Configuration de l\'IA Locale (Ghost AI)',
      icon: HeroiconsOutline.cpuChip,
      children: [
        TextField(
          controller: _hostController,
          decoration: const InputDecoration(
            labelText: 'Adresse du serveur Ollama',
            hintText: 'http://localhost:11434',
            helperText:
                'Sur cet appareil ou le réseau local. Validez avec Entrée.',
          ),
          onSubmitted: (val) {
            settings.setOllamaUrl(val);
            tdcHaptic();
            TdcToast.show(context, 'Adresse d’Ollama enregistrée');
          },
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Builder(builder: (context) {
                final availableModels =
                    _status?.models ?? [settings.ollamaModel];
                String? selectedValue = settings.ollamaModel;
                if (!availableModels.contains(selectedValue)) {
                  selectedValue =
                      availableModels.isNotEmpty ? availableModels.first : null;
                }

                return DropdownButtonFormField<String>(
                  initialValue: selectedValue,
                  decoration:
                      const InputDecoration(labelText: 'Sélecteur de modèle'),
                  items: availableModels
                      .toSet()
                      .toList()
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (val) =>
                      val != null ? settings.setOllamaModel(val) : null,
                );
              }),
            ),
            const SizedBox(width: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: (_status?.running ?? false)
                    ? TdcColors.infoDim
                    : TdcColors.surfaceAlt,
                borderRadius: TdcRadius.sm,
              ),
              child: Row(
                children: [
                  Icon(
                      (_status?.running ?? false)
                          ? TdcIcons.localAi
                          : TdcIcons.offline,
                      size: TdcIconSize.badge,
                      color: (_status?.running ?? false)
                          ? TdcColors.info
                          : TdcColors.textMuted),
                  const SizedBox(width: 8),
                  Text(
                      (_status?.running ?? false)
                          ? 'Ollama détecté'
                          : 'Ollama non détecté',
                      style: TextStyle(
                          color: (_status?.running ?? false)
                              ? TdcColors.info
                              : TdcColors.textSecondary,
                          fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: settings.tutorPersonality,
          decoration:
              const InputDecoration(labelText: 'Personnalité du tuteur'),
          items: const [
            DropdownMenuItem(
                value: 'Direct', child: Text('Direct (Donne la réponse)')),
            DropdownMenuItem(
                value: 'Socratique',
                child: Text('Socratique (Guide sans donner la solution)')),
          ],
          onChanged: (val) =>
              val != null ? settings.setTutorPersonality(val) : null,
        ),
      ],
    );
  }

  Widget _buildPrivacySection(
      SettingsProvider settings, CoursesProvider courses) {
    return _buildSection(
      title: 'Données et Vie Privée (Le Nettoyeur)',
      icon: HeroiconsOutline.trash,
      children: [
        _buildActionTile(
          title: 'Nettoyage du Cache',
          subtitle: 'Effacer l\'historique des discussions locales',
          icon: HeroiconsOutline.trash,
          onTap: () async {
            await settings.clearChatHistory();
            if (!mounted) return;
            TdcToast.show(context, 'Historique effacé.',
                icon: TdcIcons.success);
          },
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'Réinitialisation de la progression',
          subtitle: 'Repartir de zéro (21 cours)',
          icon: HeroiconsOutline.arrowPath,
          danger: true,
          onTap: () async {
            final confirm =
                await _showConfirmDialog('Réinitialiser la progression ?');
            if (confirm) {
              await settings.resetProgress();
              await courses.reload();
              if (!mounted) return;
              TdcToast.show(context, 'Progression réinitialisée.',
                  icon: TdcIcons.success);
            }
          },
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'Importer un cours / module (.tdc, .json)',
          subtitle:
              'Importer un cours créé avec TDC-SDK (.tdc) ou un module externe',
          icon: HeroiconsOutline.bookOpen,
          onTap: _importEncryptedBackup,
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'Export des données',
          subtitle:
              'Exporter progression + réglages en fichier chiffré (AES) avec mot de passe',
          icon: HeroiconsOutline.arrowDownTray,
          onTap: _exportEncryptedBackup,
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'Import des données',
          subtitle:
              'Restaurer progression + réglages depuis une sauvegarde chiffrée',
          icon: HeroiconsOutline.arrowUpTray,
          onTap: _importEncryptedBackup,
        ),
      ],
    );
  }

  Future<void> _exportEncryptedBackup() async {
    final password = await _promptPassword(
      title: 'Mot de passe de sauvegarde',
      confirm: true,
    );
    if (password == null || password.isEmpty) return;

    final now = DateTime.now();
    final stamp =
        '${now.year.toString().padLeft(4, '0')}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final location =
        await getSaveLocation(suggestedName: 'TUTODECODE-backup-$stamp.tdc');
    if (location == null) return;

    final bytes = await _backup.exportEncrypted(password: password);
    final xfile = XFile.fromData(
      bytes,
      mimeType: 'application/octet-stream',
      name: location.path.split('/').last,
    );
    await xfile.saveTo(location.path);

    if (!mounted) return;
    TdcToast.show(context, 'Sauvegarde exportée (chiffrée).',
        icon: TdcIcons.success);
  }

  Future<void> _importEncryptedBackup() async {
    final file = await openFile(acceptedTypeGroups: [
      const XTypeGroup(
          label: 'Fichiers TutoDeCode (.tdc, .json)',
          extensions: ['tdc', 'json']),
    ]);
    if (file == null) return;

    const maxBackupBytes = 10 * 1024 * 1024;
    final fileSize = await file.length();
    if (fileSize <= 0 || fileSize > maxBackupBytes) {
      if (!mounted) return;
      TdcToast.show(
          context, 'Fichier invalide (taille vide ou supérieure à 10 Mo).',
          icon: TdcIcons.info);
      return;
    }

    try {
      final bytes = await file.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true).trim();
      final namedTdc = TdcOpenDecision.claimsTdc(file.name) ||
          TdcOpenDecision.claimsTdc(file.path);
      final decision = TdcOpenDecision.decide(text, namedTdc: namedTdc);

      // Hiérarchie TDC Studio avant tout import. Une extension .tdc seule est refusée.
      if (decision.importCourse) {
        final moduleService = ModuleService();
        final course = await moduleService.importModuleContent(text);
        if (!mounted) return;
        final courses = context.read<CoursesProvider>();
        await courses.reload();
        if (!mounted) return;
        TdcToast.show(context,
            'Cours "${course.title}" importé avec succès dans vos modules !',
            icon: TdcIcons.success);
        return;
      }
      if (decision.rejected) {
        if (!mounted) return;
        TdcToast.show(
            context, decision.message ?? TdcStudioDocument.notStudioMessage,
            icon: TdcIcons.info);
        return;
      }
      if (decision.document != null) {
        if (!mounted) return;
        TdcToast.show(
            context, decision.message ?? decision.document!.openedMessage,
            icon: TdcIcons.success);
        return;
      }

      // 1. Détection automatique: cours TDC DSL sans en-tête Studio (v1).
      if (TdcDslParser.isTdcDsl(text)) {
        final moduleService = ModuleService();
        final course = await moduleService.importModuleContent(text);
        await _ensureImportedCourseVisible(course);
        if (!mounted) return;
        TdcToast.show(context,
            'Cours "${course.title}" importé avec succès dans vos modules !',
            icon: TdcIcons.success);
        return;
      }

      // 2. Détection automatique: Module de cours JSON ou Backup JSON
      dynamic jsonDecoded;
      try {
        jsonDecoded = jsonDecode(text);
      } catch (_) {}

      if (jsonDecoded is Map) {
        // Cas A: Module de cours JSON brut
        if (jsonDecoded['id'] != null &&
            jsonDecoded['content'] is List &&
            jsonDecoded['header'] == null &&
            jsonDecoded['settings'] == null) {
          final moduleService = ModuleService();
          final course = await moduleService.importModuleContent(text);
          await _ensureImportedCourseVisible(course);
          if (!mounted) return;
          TdcToast.show(
              context, 'Cours "${course.title}" importé avec succès !',
              icon: TdcIcons.success);
          return;
        }

        // Cas B: Sauvegarde chiffrée (TDCB)
        if (jsonDecoded['header'] is Map &&
            jsonDecoded['header']['magic'] == 'TDCB') {
          final password = await _promptPassword(
            title: 'Mot de passe de sauvegarde',
            confirm: false,
          );
          if (password == null || password.isEmpty) return;

          await _backup.importEncrypted(bytes: bytes, password: password);
          if (!mounted) return;
          final settings = context.read<SettingsProvider>();
          final courses = context.read<CoursesProvider>();
          await settings.reload();
          await courses.reload();
          TdcToast.show(context, 'Sauvegarde restaurée avec succès.',
              icon: TdcIcons.success);
          return;
        }
      }

      // Cas C: Tentative de restauration chiffrée standard
      final password = await _promptPassword(
        title: 'Mot de passe de sauvegarde',
        confirm: false,
      );
      if (password == null || password.isEmpty) return;

      await _backup.importEncrypted(bytes: bytes, password: password);
      if (!mounted) return;
      final settings = context.read<SettingsProvider>();
      final courses = context.read<CoursesProvider>();
      await settings.reload();
      await courses.reload();
      TdcToast.show(context, 'Sauvegarde restaurée avec succès.',
          icon: TdcIcons.success);
    } catch (e) {
      if (!mounted) return;
      final errorMsg = e.toString().replaceFirst('Exception: ', '');
      TdcToast.show(context, 'Import impossible : $errorMsg',
          icon: TdcIcons.info);
    }
  }

  /// Reloads courses and refuses a success message when the module is absent.
  Future<void> _ensureImportedCourseVisible(Course course) async {
    if (!mounted) return;
    final courses = context.read<CoursesProvider>();
    await courses.reload();
    if (!mounted) return;
    if (!ModuleService.courseAppearsInList(courses.courses, course)) {
      throw Exception('Le module n\'a pas été ajouté à la liste des cours.');
    }
  }

  Future<String?> _promptPassword(
      {required String title, required bool confirm}) async {
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    return showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title:
            Text(title, style: const TextStyle(color: TdcColors.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: c1,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe'),
            ),
            if (confirm)
              TextField(
                controller: c2,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirmer'),
              ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () {
              final p1 = c1.text;
              final p2 = c2.text;
              if (confirm && p1 != p2) return;
              Navigator.pop(context, p1);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalizationSection(SettingsProvider settings) {
    return _buildSection(
      title: 'Personnalisation de l\'Atelier',
      icon: HeroiconsOutline.swatch,
      children: [
        const Text('Style du Terminal',
            style: TextStyle(fontWeight: FontWeight.bold)),
        Slider(
          value: settings.terminalFontSize,
          min: 10,
          max: 24,
          divisions: 14,
          label: '${settings.terminalFontSize.round()}px',
          onChanged: settings.setTerminalFontSize,
        ),
        const SizedBox(height: 16),
        ListTile(
          title: const Text('Thème de l\'application'),
          trailing: DropdownButton<String>(
            value: settings.appTheme,
            items: const [
              DropdownMenuItem(value: 'Clair', child: Text('Clair')),
              DropdownMenuItem(value: 'Sombre', child: Text('Sombre')),
              DropdownMenuItem(value: 'System', child: Text('Automatique')),
            ],
            onChanged: (val) => val != null ? settings.setAppTheme(val) : null,
          ),
        ),
        const SizedBox(height: 24),
        const Text('Icône de l\'application',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const AppIconPicker(),
      ],
    );
  }

  Widget _buildAboutSection() {
    return _buildSection(
      title: 'Association & Mentions Légales',
      icon: HeroiconsOutline.informationCircle,
      children: [
        const Text(
          'Association TUTODECODE (Loi 1901)',
          style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: TdcColors.textPrimary),
        ),
        const SizedBox(height: 4),
        const Text(
          'Structure à but non lucratif dédiée à l\'éducation numérique et à la liberté technologique.',
          style: TextStyle(
              color: TdcColors.textSecondary, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton(
              onPressed: () =>
                  Navigator.pushNamed(context, '/mentions-legales'),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(HeroiconsOutline.identification,
                      size: 14, color: TdcColors.accent),
                  SizedBox(width: 8),
                  Text('Fiche d\'Identité & Mentions Légales'),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: _showBugReportDialog,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(HeroiconsOutline.bugAnt,
                      size: 14, color: TdcColors.warning),
                  SizedBox(width: 8),
                  Text('Signaler un bug / problème'),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: _showTesterDialog,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(HeroiconsOutline.beaker,
                      size: 14, color: TdcColors.success),
                  SizedBox(width: 8),
                  Text('Devenir testeur'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Row(
          children: [
            Text('LOGICIEL : ',
                style: TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
            Text('T2DECODE',
                style: TextStyle(
                    color: TdcColors.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
            SizedBox(width: 16),
            Text('LICENCE : ',
                style: TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
            Text('GPL-3.0-only',
                style: TextStyle(
                    color: TdcColors.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: const BoxDecoration(
            color: TdcColors.surfaceAlt,
            border: Border.fromBorderSide(BorderSide(color: TdcColors.border)),
          ),
          child: Row(
            children: [
              const Icon(
                HeroiconsOutline.informationCircle,
                color: TdcColors.textSecondary,
                size: 16,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Version : $kAppVersionName',
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: TdcColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSwitchTile(
      {required String title,
      required String subtitle,
      required bool value,
      required ValueChanged<bool>? onChanged}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      subtitle: Text(subtitle,
          style: const TextStyle(fontSize: 12, color: TdcColors.textSecondary)),
      trailing: Switch(
        value: value,
        onChanged: onChanged == null
            ? null
            : (v) {
                onChanged(v);
                tdcHaptic();
                TdcToast.show(
                    context, '$title : ${v ? 'activé' : 'désactivé'}');
              },
      ),
    );
  }

  Widget _buildActionTile(
      {required String title,
      required String subtitle,
      required IconData icon,
      required VoidCallback onTap,
      bool danger = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: TdcRadius.md,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
            color: TdcColors.surfaceAlt, borderRadius: TdcRadius.md),
        child: Row(
          children: [
            Icon(icon, color: danger ? TdcColors.danger : TdcColors.accent),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: danger
                              ? TdcColors.danger
                              : TdcColors.textPrimary)),
                  Text(subtitle,
                      style: const TextStyle(
                          fontSize: 12, color: TdcColors.textSecondary)),
                ],
              ),
            ),
            const Icon(HeroiconsMini.chevronRight, size: 18),
          ],
        ),
      ),
    );
  }

  Future<bool> _showConfirmDialog(String title) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Confirmer',
                      style: TextStyle(color: TdcColors.danger))),
            ],
          ),
        ) ??
        false;
  }

  void _showBugReportDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title: const Row(
          children: [
            Icon(HeroiconsOutline.bugAnt, color: TdcColors.warning),
            SizedBox(width: 10),
            Text('Signaler un Problème', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pour garantir l\'anonymat et le respect de la vie privée (Zero Tracking), le signalement de bugs s\'effectue via nos canaux officiels :',
              style: TextStyle(
                  fontSize: 13, height: 1.4, color: TdcColors.textSecondary),
            ),
            SizedBox(height: 16),
            SelectableText(
              '• Dépôt GitLab Officiel :\n  https://gitlab.com/tutodecode-org/T2DECODE/-/issues/new\n\n'
              '• Miroir GitHub :\n  https://github.com/TUTODECODE-FR/T2DECODE/issues/new\n\n'
              '• Support direct Association :\n  contact@tutodecode.org',
              style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: TdcColors.accent),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  void _showTesterDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title: const Row(
          children: [
            Icon(HeroiconsOutline.beaker, color: TdcColors.success),
            SizedBox(width: 10),
            Text('Devenir testeur', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Aide-nous à améliorer T2DECODE : environ 20 minutes, sans compte ni inscription. '
              'Le guide explique quoi tester et comment nous faire un retour.',
              style: TextStyle(
                  fontSize: 13, height: 1.4, color: TdcColors.textSecondary),
            ),
            const SizedBox(height: 16),
            const SelectableText(
              '• Guide du testeur :\n  https://github.com/TUTODECODE-FR/T2DECODE/blob/main/docs/TESTEURS.md\n\n'
              '• Formulaire de retour :\n  https://github.com/TUTODECODE-FR/T2DECODE/issues/new/choose\n\n'
              '• Par e-mail :\n  contact@tutodecode.org',
              style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: TdcColors.accent),
            ),
            const SizedBox(height: 12),
            SelectableText(
              'Objet du mail : [Test T2DECODE v$kAppVersionName]',
              style:
                  const TextStyle(fontSize: 12, color: TdcColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityDiagnosticLink() {
    return _buildActionTile(
      title: 'Diagnostic de Sécurité',
      subtitle: 'Journaux locaux, état des hôtes et validation des modules',
      icon: HeroiconsOutline.shieldCheck,
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const SecurityDiagnosticScreen())),
    );
  }

  Widget _buildModuleManagementSection(CoursesProvider courses) {
    final external =
        courses.courses.where((c) => c.keywords.contains('EXTERNAL')).toList();
    if (external.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text('Modules Installés',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: TdcColors.textMuted)),
        const SizedBox(height: 8),
        ...external.map((c) {
          final fileName = '${c.id}.json';
          return ListTile(
            dense: true,
            title: Text(c.title, style: const TextStyle(fontSize: 13)),
            subtitle: Text('ID: ${c.id}', style: const TextStyle(fontSize: 11)),
            trailing: IconButton(
              tooltip: 'Supprimer le module',
              icon: const Icon(HeroiconsOutline.trash,
                  size: 20, color: TdcColors.textMuted),
              onPressed: () async {
                final ok = await _showConfirmDialog(
                    'Supprimer le module ${c.title} ?');
                if (ok) await courses.deleteModule(fileName);
              },
            ),
          );
        }),
      ],
    );
  }
}
