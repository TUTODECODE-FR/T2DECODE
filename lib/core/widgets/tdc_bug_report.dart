// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// Local bug report. Nothing is ever sent: the report is built on the
// device, anonymized, and the user copies or saves it themselves.

import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_version.dart';
import '../theme/app_theme.dart';
import '../theme/tdc_icons.dart';
import 'tdc_feedback.dart';

class TdcBugReport {
  /// Screen or module where it happened, e.g. "Chat IA".
  final String where;

  /// Human summary shown to the user, e.g. "Ollama ne répond pas".
  final String summary;

  /// Raw technical details (error, stack). Anonymized before display.
  final String? details;

  const TdcBugReport({
    required this.where,
    required this.summary,
    this.details,
  });

  static final _rules = <RegExp, String>{
    RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+'): '<email>',
    RegExp(r'\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b'): '<mac>',
    RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}\b'): '<ip>',
    RegExp(r'\b(?:[0-9A-Fa-f]{1,4}:){3,7}[0-9A-Fa-f]{0,4}\b'): '<ip6>',
    RegExp(r'(/Users/|/home/|[A-Za-z]:\\Users\\)[^/\\\s]+'): r'$1<user>',
    RegExp(r'\b[0-9A-Fa-f]{32,}\b'): '<hex>',
  };

  /// Removes emails, MAC and IP addresses, user names in paths and long
  /// hex strings (keys, tokens).
  static String anonymize(String input) {
    var out = input;
    _rules.forEach((re, replacement) {
      out = out.replaceAllMapped(re, (m) {
        if (replacement.contains(r'$1')) {
          return replacement.replaceFirst(r'$1', m.group(1)!);
        }
        return replacement;
      });
    });
    return out;
  }

  String toText() {
    final parts = kAppVersion.split('+');
    final buf = StringBuffer()
      ..writeln('## Rapport T2DECODE')
      ..writeln(
        'Version : ${parts.first}'
        '${parts.length > 1 ? ' (build ${parts[1]})' : ''}',
      )
      ..writeln('Plateforme : ${kIsWeb ? 'web' : defaultTargetPlatform.name}')
      ..writeln('Écran : $where')
      ..writeln('Problème : ${anonymize(summary)}');
    final d = details?.trim();
    if (d != null && d.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('Détails (anonymisés) :')
        ..writeln('```')
        ..writeln(anonymize(d))
        ..writeln('```');
    }
    buf
      ..writeln()
      ..writeln('Ce que je faisais : ');
    return buf.toString();
  }
}

bool get _canSaveFile =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Shows the report so the user decides what to do with it.
Future<void> showTdcBugReportSheet(BuildContext context, TdcBugReport report) {
  final text = report.toText();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: TdcColors.surfaceAlt,
    shape: const RoundedRectangleBorder(
      side: TdcBorder.idle,
      borderRadius: TdcRadius.md,
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(TdcSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Signaler ce bug à l’équipe',
              style: TextStyle(
                color: TdcColors.textPrimary,
                fontSize: TdcType.lg,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: TdcSpacing.xs),
            const Text(
              'Rien n’est envoyé automatiquement. Copiez ce rapport puis '
              'collez-le dans une issue GitHub ou un mail à l’équipe.',
              style: TextStyle(
                color: TdcColors.textMuted,
                fontSize: TdcType.sm,
              ),
            ),
            const SizedBox(height: TdcSpacing.md),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.4,
              ),
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: TdcColors.bg,
                  border: Border.fromBorderSide(TdcBorder.idle),
                ),
                padding: const EdgeInsets.all(TdcSpacing.ms),
                child: SingleChildScrollView(
                  child: SelectableText(text, style: TdcType.mono),
                ),
              ),
            ),
            const SizedBox(height: TdcSpacing.md),
            Wrap(
              spacing: TdcSpacing.sm,
              runSpacing: TdcSpacing.sm,
              children: [
                TdcActionButton(
                  primary: true,
                  icon: TdcIcons.copy,
                  label: 'Copier le rapport',
                  doneLabel: 'Copié',
                  onPressed: () => Clipboard.setData(ClipboardData(text: text)),
                ),
                if (_canSaveFile)
                  TdcActionButton(
                    icon: TdcIcons.download,
                    label: 'Enregistrer en .txt',
                    doneLabel: 'Enregistré',
                    onPressed: () async {
                      final loc = await getSaveLocation(
                        suggestedName: 'rapport-t2decode.txt',
                      );
                      if (loc == null) throw const _Cancelled();
                      await XFile.fromData(
                        Uint8List.fromList(utf8.encode(text)),
                        mimeType: 'text/plain',
                        name: 'rapport-t2decode.txt',
                      ).saveTo(loc.path);
                    },
                    onError: (e) {
                      if (e is _Cancelled) return;
                      TdcToast.show(
                        ctx,
                        'Le fichier n’a pas pu être enregistré. '
                        'Copiez le rapport à la place.',
                        icon: TdcIcons.info,
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Cancelled implements Exception {
  const _Cancelled();
}
