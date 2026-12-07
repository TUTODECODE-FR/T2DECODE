// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';

class SyslogToolScreen extends StatefulWidget {
  const SyslogToolScreen({super.key});

  @override
  State<SyslogToolScreen> createState() => _SyslogToolScreenState();
}

class _SyslogToolScreenState extends State<SyslogToolScreen> {
  final List<SyslogLevel> _levels = [
    SyslogLevel(
        0,
        'Emergency',
        'system is unusable',
        'Panne totale du noyau, corruption disque critique.',
        TdcColors.warning),
    SyslogLevel(
        1,
        'Alert',
        'action must be taken immediately',
        'Base de données corrompue, perte de connectivité lien principal.',
        TdcColors.warning),
    SyslogLevel(
        2,
        'Critical',
        'critical conditions',
        'Erreur matérielle (RAID dégradé), processus critique arrêté.',
        TdcColors.warning),
    SyslogLevel(
        3,
        'Error',
        'error conditions',
        'Échec d\'écriture fichier, erreur application non critique.',
        TdcColors.warning),
    SyslogLevel(4, 'Warning', 'warning conditions',
        'Disque à 90%, utilisation CPU inhabituelle.', TdcColors.warning),
    SyslogLevel(
        5,
        'Notice',
        'normal but significant condition',
        'Redémarrage service, changement de configuration.',
        TdcColors.info),
    SyslogLevel(
        6,
        'Informational',
        'informational messages',
        'Tentative de login réussie, transfert de fichier terminé.',
        TdcColors.info),
    SyslogLevel(
        7,
        'Debug',
        'debug-level messages',
        'Traces détaillées pour développeurs (très verbeux).',
        Colors.grey.shade600),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ShellProvider>().updateShell(
            title: 'Niveaux Syslog (RFC 5424)',
            showBackButton: true,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    return TdcPageWrapper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Référence de Sévérité Syslog',
            style: TextStyle(
                color: TdcColors.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Comprendre les codes de priorité pour filtrer efficacement vos serveurs de logs.',
            style: TextStyle(color: TdcColors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: ListView.builder(
              itemCount: _levels.length,
              itemBuilder: (context, index) {
                final level = _levels[index];
                return _buildLevelCard(level);
              },
            ),
          ),
          _buildTip(),
        ],
      ),
    );
  }

  Widget _buildLevelCard(SyslogLevel level) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TdcColors.surface,
        borderRadius: TdcRadius.md,
        border: Border.all(color: TdcColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: level.color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: level.color.withValues(alpha: 0.3)),
            ),
            child: Center(
              child: Text(
                level.code.toString(),
                style:
                    TextStyle(color: level.color, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      level.name,
                      style: TextStyle(
                          color: level.color,
                          fontWeight: FontWeight.bold,
                          fontSize: 16),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '(${level.description})',
                      style: const TextStyle(
                          color: TdcColors.textMuted,
                          fontSize: 11,
                          fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  level.example,
                  style: const TextStyle(
                      color: TdcColors.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTip() {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TdcColors.info.withValues(alpha: 0.05),
        borderRadius: TdcRadius.md,
        border: Border.all(color: TdcColors.info.withValues(alpha: 0.2)),
      ),
      child: const Row(
        children: [
          Icon(Icons.lightbulb, color: TdcColors.info, size: 20),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Astuce : En production, ne loggez jamais au-dessus du niveau 5 (Notice) pour éviter de saturer vos disques, sauf en phase de debug temporaire.',
              style: TextStyle(color: TdcColors.info, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class SyslogLevel {
  final int code;
  final String name;
  final String description;
  final String example;
  final Color color;

  SyslogLevel(this.code, this.name, this.description, this.example, this.color);
}
