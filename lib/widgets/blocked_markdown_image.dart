// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter/material.dart';
import 'package:tutodecode/core/theme/app_theme.dart';

/// `imageBuilder` for every markdown view: images are never loaded, so course
/// content cannot make the app contact a remote host.
Widget blockedMarkdownImage(Uri uri, String? title, String? alt) {
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFF101010),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: TdcColors.accent.withValues(alpha: 0.2)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.image_not_supported,
          size: 16,
          color: TdcColors.textMuted,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            'Image bloquée par sécurité${alt == null || alt.isEmpty ? '' : ' : $alt'}',
            style: const TextStyle(
              fontSize: 12,
              color: TdcColors.textMuted,
              fontFamily: 'Aileron',
            ),
          ),
        ),
      ],
    ),
  );
}
