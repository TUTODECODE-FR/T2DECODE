// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// Reassuring error state: mascot, human title, one-click action,
// discreet "report this bug" link. Never red, never a raw trace.

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/tdc_icons.dart';
import 'tdc_bug_report.dart';
import 'tdc_feedback.dart';
import 'tdc_mascot.dart';

class TdcStateAction {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const TdcStateAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
}

/// Clickable suggestion under an empty or search state.
class TdcSuggestion {
  final String label;
  final VoidCallback onTap;

  const TdcSuggestion(this.label, this.onTap);
}

class TdcSuggestionChips extends StatelessWidget {
  final List<TdcSuggestion> suggestions;

  const TdcSuggestionChips({super.key, required this.suggestions});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: TdcSpacing.sm,
      runSpacing: TdcSpacing.sm,
      children: [
        for (final s in suggestions)
          TdcPressable(
            child: ActionChip(
              label: Text(s.label),
              onPressed: s.onTap,
              backgroundColor: Colors.transparent,
              side: TdcBorder.idle,
              shape: const RoundedRectangleBorder(borderRadius: TdcRadius.sm),
              labelStyle: const TextStyle(
                color: TdcColors.textSecondary,
                fontSize: TdcType.sm,
              ),
            ),
          ),
      ],
    );
  }
}

class TdcErrorState extends StatelessWidget {
  /// Human title, e.g. "Le relais met du temps à répondre".
  final String title;

  /// One short sentence on what to do next.
  final String? message;
  final TdcMascotPose pose;
  final TdcStateAction? primary;
  final TdcStateAction? secondary;

  /// When set, shows "Signaler ce bug à l'équipe".
  final TdcBugReport? report;

  const TdcErrorState({
    super.key,
    required this.title,
    this.message,
    this.pose = TdcMascotPose.error,
    this.primary,
    this.secondary,
    this.report,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TdcSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TdcMascot(pose: pose, size: 88),
              const SizedBox(height: TdcSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: TdcColors.textPrimary,
                  fontSize: TdcType.lg,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: TdcSpacing.sm),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: TdcType.sm,
                  ),
                ),
              ],
              if (primary != null || secondary != null) ...[
                const SizedBox(height: TdcSpacing.lg),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: TdcSpacing.sm,
                  runSpacing: TdcSpacing.sm,
                  children: [
                    if (primary != null) _button(primary!, primary: true),
                    if (secondary != null) _button(secondary!),
                  ],
                ),
              ],
              if (report != null) ...[
                const SizedBox(height: TdcSpacing.md),
                TextButton.icon(
                  onPressed: () => showTdcBugReportSheet(context, report!),
                  icon: const Icon(TdcIcons.reportBug, size: TdcIconSize.badge),
                  label: const Text('Signaler ce bug à l’équipe'),
                  style: TextButton.styleFrom(
                    foregroundColor: TdcColors.textMuted,
                    textStyle: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(fontSize: TdcType.xs),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(TdcStateAction a, {bool primary = false}) {
    return TdcActionButton(
      primary: primary,
      icon: a.icon,
      label: a.label,
      confirm: false,
      onPressed: a.onPressed,
    );
  }
}
