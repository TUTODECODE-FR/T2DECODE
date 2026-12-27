// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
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
        title: 'menu.settings'.tr(),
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
        title: Text('settings.title'.tr()),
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
              Expanded(
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: TdcColors.textPrimary)),
              ),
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
      title: 'settings.network.title'.tr(),
      icon: HeroiconsOutline.globeAlt,
      children: [
        _buildSwitchTile(
          title: 'settings.network.zero_network'.tr(),
          subtitle: 'settings.network.zero_network_desc'.tr(),
          value: settings.zeroNetworkMode,
          onChanged: settings.setZeroNetworkMode,
        ),
        const SizedBox(height: 12),
        _buildSwitchTile(
          title: 'settings.network.offline'.tr(),
          subtitle: 'settings.network.offline_desc'.tr(),
          value: settings.offlineMode,
          onChanged: settings.zeroNetworkMode ? null : settings.setOfflineMode,
        ),
        const SizedBox(height: 12),
        _buildSwitchTile(
          title: 'settings.network.phantom'.tr(),
          subtitle: 'settings.network.phantom_desc'.tr(),
          value: settings.phantomCourses,
          onChanged: (settings.zeroNetworkMode || settings.offlineMode)
              ? null
              : settings.setPhantomCourses,
        ),
        const SizedBox(height: 12),
        Text(
          'settings.network.remote_updates_off'.tr(),
          style: const TextStyle(
              color: TdcColors.textMuted, fontSize: 12, height: 1.3),
        ),
        if (settings.zeroNetworkMode) ...[
          const SizedBox(height: 8),
          Text(
            'settings.network.zero_network_warning'.tr(),
            style: const TextStyle(
                color: TdcColors.warning, fontSize: 12, height: 1.3),
          ),
        ],
        _buildModuleManagementSection(courses),
      ],
    );
  }

  Widget _buildAISection(SettingsProvider settings) {
    return _buildSection(
      title: 'settings.ai.title'.tr(),
      icon: HeroiconsOutline.cpuChip,
      children: [
        TextField(
          controller: _hostController,
          decoration: InputDecoration(
            labelText: 'settings.ai.server_url'.tr(),
            hintText: 'http://localhost:11434',
            helperText: 'settings.ai.server_url_hint'.tr(),
          ),
          onSubmitted: (val) {
            settings.setOllamaUrl(val);
            tdcHaptic();
            TdcToast.show(context, 'settings.ai.server_url_saved'.tr());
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
                  isExpanded: true,
                  initialValue: selectedValue,
                  decoration:
                      InputDecoration(labelText: 'settings.ai.model'.tr()),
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
            Flexible(
                child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: (_status?.running ?? false)
                    ? TdcColors.infoDim
                    : TdcColors.surfaceAlt,
                borderRadius: TdcRadius.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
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
                  Flexible(
                    child: Text(
                        (_status?.running ?? false)
                            ? 'settings.ai.connected'.tr()
                            : 'settings.ai.offline'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: (_status?.running ?? false)
                                ? TdcColors.info
                                : TdcColors.textSecondary,
                            fontSize: 12)),
                  ),
                ],
              ),
            )),
          ],
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: settings.tutorPersonality,
          decoration:
              InputDecoration(labelText: 'settings.ai.personality'.tr()),
          items: [
            DropdownMenuItem(
                value: 'Direct',
                child: Text('settings.ai.personality_direct'.tr())),
            DropdownMenuItem(
                value: 'Socratique',
                child: Text('settings.ai.personality_socratic'.tr())),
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
      title: 'settings.privacy.title'.tr(),
      icon: HeroiconsOutline.trash,
      children: [
        _buildActionTile(
          title: 'settings.privacy.clear_chat'.tr(),
          subtitle: 'settings.privacy.clear_chat_desc'.tr(),
          icon: HeroiconsOutline.trash,
          onTap: () async {
            await settings.clearChatHistory();
            if (!mounted) return;
            TdcToast.show(context, 'settings.privacy.chat_cleared'.tr(),
                icon: TdcIcons.success);
          },
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'settings.privacy.reset_progress'.tr(),
          subtitle: 'settings.privacy.reset_progress_desc'.tr(),
          icon: HeroiconsOutline.arrowPath,
          danger: true,
          onTap: () async {
            final confirm = await _showConfirmDialog(
                'settings.privacy.reset_progress_confirm'.tr());
            if (confirm) {
              await settings.resetProgress();
              await courses.reload();
              if (!mounted) return;
              TdcToast.show(context, 'settings.privacy.progress_reset'.tr(),
                  icon: TdcIcons.success);
            }
          },
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'settings.privacy.import_course'.tr(),
          subtitle: 'settings.privacy.import_course_desc'.tr(),
          icon: HeroiconsOutline.bookOpen,
          onTap: _importEncryptedBackup,
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'settings.privacy.export'.tr(),
          subtitle: 'settings.privacy.export_desc'.tr(),
          icon: HeroiconsOutline.arrowDownTray,
          onTap: _exportEncryptedBackup,
        ),
        const SizedBox(height: 12),
        _buildActionTile(
          title: 'settings.privacy.import'.tr(),
          subtitle: 'settings.privacy.import_desc'.tr(),
          icon: HeroiconsOutline.arrowUpTray,
          onTap: _importEncryptedBackup,
        ),
      ],
    );
  }

  Future<void> _exportEncryptedBackup() async {
    final password = await _promptPassword(
      title: 'settings.backup.password_title'.tr(),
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
    TdcToast.show(context, 'settings.backup.exported'.tr(),
        icon: TdcIcons.success);
  }

  Future<void> _importEncryptedBackup() async {
    final file = await openFile(acceptedTypeGroups: [
      XTypeGroup(
          label: 'settings.backup.file_type'.tr(),
          extensions: const ['tdc', 'json']),
    ]);
    if (file == null) return;

    const maxBackupBytes = 10 * 1024 * 1024;
    final fileSize = await file.length();
    if (fileSize <= 0 || fileSize > maxBackupBytes) {
      if (!mounted) return;
      TdcToast.show(context, 'settings.backup.invalid_file'.tr(),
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
        TdcToast.show(
            context,
            'settings.import.course_imported_modules'
                .tr(namedArgs: {'title': course.title}),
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
        TdcToast.show(
            context,
            'settings.import.course_imported_modules'
                .tr(namedArgs: {'title': course.title}),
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
              context,
              'settings.import.course_imported'
                  .tr(namedArgs: {'title': course.title}),
              icon: TdcIcons.success);
          return;
        }

        // Cas B: Sauvegarde chiffrée (TDCB)
        if (jsonDecoded['header'] is Map &&
            jsonDecoded['header']['magic'] == 'TDCB') {
          final password = await _promptPassword(
            title: 'settings.backup.password_title'.tr(),
            confirm: false,
          );
          if (password == null || password.isEmpty) return;

          await _backup.importEncrypted(bytes: bytes, password: password);
          if (!mounted) return;
          final settings = context.read<SettingsProvider>();
          final courses = context.read<CoursesProvider>();
          await settings.reload();
          await courses.reload();
          if (!mounted) return;
          TdcToast.show(context, 'settings.backup.restored'.tr(),
              icon: TdcIcons.success);
          return;
        }
      }

      // Cas C: Tentative de restauration chiffrée standard
      final password = await _promptPassword(
        title: 'settings.backup.password_title'.tr(),
        confirm: false,
      );
      if (password == null || password.isEmpty) return;

      await _backup.importEncrypted(bytes: bytes, password: password);
      if (!mounted) return;
      final settings = context.read<SettingsProvider>();
      final courses = context.read<CoursesProvider>();
      await settings.reload();
      await courses.reload();
      if (!mounted) return;
      TdcToast.show(context, 'settings.backup.restored'.tr(),
          icon: TdcIcons.success);
    } catch (e) {
      if (!mounted) return;
      final errorMsg = e.toString().replaceFirst('Exception: ', '');
      TdcToast.show(context,
          'settings.backup.import_failed'.tr(namedArgs: {'error': errorMsg}),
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
      throw Exception('settings.import.not_listed'.tr());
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
              decoration:
                  InputDecoration(labelText: 'settings.backup.password'.tr()),
            ),
            if (confirm)
              TextField(
                controller: c2,
                obscureText: true,
                decoration: InputDecoration(
                    labelText: 'settings.backup.confirm_password'.tr()),
              ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: Text('settings.dialog.cancel'.tr())),
          ElevatedButton(
            onPressed: () {
              final p1 = c1.text;
              final p2 = c2.text;
              if (confirm && p1 != p2) return;
              Navigator.pop(context, p1);
            },
            child: Text('settings.dialog.ok'.tr()),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalizationSection(SettingsProvider settings) {
    return _buildSection(
      title: 'settings.workshop.title'.tr(),
      icon: HeroiconsOutline.swatch,
      children: [
        Text('settings.workshop.terminal_style'.tr(),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        Slider(
          value: settings.terminalFontSize,
          min: 10,
          max: 24,
          divisions: 14,
          label: 'settings.workshop.font_size'
              .tr(namedArgs: {'size': '${settings.terminalFontSize.round()}'}),
          onChanged: settings.setTerminalFontSize,
        ),
        const SizedBox(height: 16),
        ListTile(
          title: Text('settings.workshop.theme'.tr()),
          trailing: DropdownButton<String>(
            value: settings.appTheme,
            items: [
              DropdownMenuItem(
                  value: 'Clair',
                  child: Text('settings.workshop.theme_light'.tr())),
              DropdownMenuItem(
                  value: 'Sombre',
                  child: Text('settings.workshop.theme_dark'.tr())),
              DropdownMenuItem(
                  value: 'System',
                  child: Text('settings.workshop.theme_system'.tr())),
            ],
            onChanged: (val) => val != null ? settings.setAppTheme(val) : null,
          ),
        ),
        const SizedBox(height: 24),
        Text('settings.app_icon.title'.tr(),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const AppIconPicker(),
      ],
    );
  }

  Widget _buildAboutSection() {
    return _buildSection(
      title: 'settings.about.title'.tr(),
      icon: HeroiconsOutline.informationCircle,
      children: [
        Text(
          'settings.about.association'.tr(),
          style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: TdcColors.textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          'settings.about.association_desc'.tr(),
          style: const TextStyle(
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(HeroiconsOutline.identification,
                      size: 14, color: TdcColors.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text('settings.about.legal'.tr(),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: _showBugReportDialog,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(HeroiconsOutline.bugAnt,
                      size: 14, color: TdcColors.warning),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text('settings.about.report_bug'.tr(),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: _showTesterDialog,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(HeroiconsOutline.beaker,
                      size: 14, color: TdcColors.success),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text('settings.about.become_tester'.tr(),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('settings.about.software'.tr(),
                style: const TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
            Text('app.title'.tr(),
                style: const TextStyle(
                    color: TdcColors.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
            const SizedBox(width: 16),
            Text('settings.about.license'.tr(),
                style: const TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
            Text('settings.about.license_id'.tr(),
                style: const TextStyle(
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
                  'settings.about.version'
                      .tr(namedArgs: {'version': kAppVersionName}),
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
                    context,
                    (v ? 'settings.toggle_on' : 'settings.toggle_off')
                        .tr(namedArgs: {'title': title}));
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
                  child: Text('settings.dialog.cancel'.tr())),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text('settings.dialog.confirm'.tr(),
                      style: const TextStyle(color: TdcColors.danger))),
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
        title: Row(
          children: [
            const Icon(HeroiconsOutline.bugAnt, color: TdcColors.warning),
            const SizedBox(width: 10),
            Text('settings.bug_report.title'.tr(),
                style: const TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'settings.bug_report.intro'.tr(),
              style: const TextStyle(
                  fontSize: 13, height: 1.4, color: TdcColors.textSecondary),
            ),
            const SizedBox(height: 16),
            SelectableText(
              'settings.bug_report.channels'.tr(),
              style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: TdcColors.accent),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('settings.dialog.close'.tr()),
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
        title: Row(
          children: [
            const Icon(HeroiconsOutline.beaker, color: TdcColors.success),
            const SizedBox(width: 10),
            Text('settings.about.become_tester'.tr(),
                style: const TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'settings.tester.intro'.tr(),
              style: const TextStyle(
                  fontSize: 13, height: 1.4, color: TdcColors.textSecondary),
            ),
            const SizedBox(height: 16),
            SelectableText(
              'settings.tester.links'.tr(),
              style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: TdcColors.accent),
            ),
            const SizedBox(height: 12),
            SelectableText(
              'settings.tester.mail_subject'
                  .tr(namedArgs: {'version': kAppVersionName}),
              style:
                  const TextStyle(fontSize: 12, color: TdcColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('settings.dialog.close'.tr()),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityDiagnosticLink() {
    return _buildActionTile(
      title: 'settings.diagnostic.link'.tr(),
      subtitle: 'settings.diagnostic.link_desc'.tr(),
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
        Text('settings.modules.installed'.tr(),
            style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: TdcColors.textMuted)),
        const SizedBox(height: 8),
        ...external.map((c) {
          final fileName = '${c.id}.json';
          return ListTile(
            dense: true,
            title: Text(c.title, style: const TextStyle(fontSize: 13)),
            subtitle: Text('settings.modules.id'.tr(namedArgs: {'id': c.id}),
                style: const TextStyle(fontSize: 11)),
            trailing: IconButton(
              tooltip: 'settings.modules.delete'.tr(),
              icon: const Icon(HeroiconsOutline.trash,
                  size: 20, color: TdcColors.textMuted),
              onPressed: () async {
                final ok = await _showConfirmDialog(
                    'settings.modules.delete_confirm'
                        .tr(namedArgs: {'title': c.title}));
                if (ok) await courses.deleteModule(fileName);
              },
            ),
          );
        }),
      ],
    );
  }
}
