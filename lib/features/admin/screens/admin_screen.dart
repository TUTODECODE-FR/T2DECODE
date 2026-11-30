// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';
import 'package:tutodecode/core/theme/app_theme.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ShellProvider>().updateShell(
            title: 'admin.shell_title'.tr(),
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
          Text('admin.eyebrow'.tr(),
              style: const TextStyle(
                  color: TdcColors.accent,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                  letterSpacing: 1.2)),
          const SizedBox(height: 8),
          Text('admin.title'.tr(),
              style: const TextStyle(
                  color: TdcColors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 32),
          TdcCard(
            child: ListTile(
              leading:
                  const Icon(Icons.emergency_share, color: TdcColors.danger),
              title: Text('admin.broadcast.title'.tr(),
                  style: const TextStyle(color: TdcColors.textPrimary)),
              subtitle: Text('admin.broadcast.subtitle'.tr(),
                  style: const TextStyle(
                      color: TdcColors.textMuted, fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}
