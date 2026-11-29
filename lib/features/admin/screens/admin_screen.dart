// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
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
            title: 'Administration',
            showBackButton: true,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    return const TdcPageWrapper(
      child: SingleChildScrollView(
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Network Controller Plan',
              style: TextStyle(
                  color: TdcColors.accent,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                  letterSpacing: 1.2)),
          SizedBox(height: 8),
          Text('Panneau d\'administration',
              style: TextStyle(
                  color: TdcColors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold)),
          SizedBox(height: 32),
          TdcCard(
            child: ListTile(
              leading: Icon(Icons.emergency_share, color: TdcColors.danger),
              title: Text('Broadcast control (simulation)',
                  style: TextStyle(color: TdcColors.textPrimary)),
              subtitle: Text(
                  'Diffuser un message d\'urgence sur tous les nœuds',
                  style: TextStyle(color: TdcColors.textMuted, fontSize: 12)),
            ),
          ),
        ],
      )),
    );
  }
}
