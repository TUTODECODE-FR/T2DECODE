// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Permet de relancer l'application depuis l'interieur.
///
/// Sur bureau, le binaire est relance puis le processus courant s'arrete, donc
/// l'icone de fenetre et les ressources sont rechargees. Ailleurs, l'arbre de
/// widgets est reconstruit depuis zero : les etats, les providers et les
/// reglages sont relus.
class RestartWidget extends StatefulWidget {
  const RestartWidget({super.key, required this.child});

  final Widget child;

  static void restartApp(BuildContext context) {
    if (!kIsWeb &&
        (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      _relaunchProcess();
      return;
    }
    context.findAncestorStateOfType<_RestartWidgetState>()?._restart();
  }

  static Future<void> _relaunchProcess() async {
    try {
      await Process.start(
        Platform.resolvedExecutable,
        Platform.executableArguments,
        mode: ProcessStartMode.detached,
        workingDirectory: File(Platform.resolvedExecutable).parent.path,
      );
      exit(0);
    } on ProcessException catch (e) {
      debugPrint('Relance impossible : $e');
    }
  }

  @override
  State<RestartWidget> createState() => _RestartWidgetState();
}

class _RestartWidgetState extends State<RestartWidget> {
  Key _key = UniqueKey();

  void _restart() {
    setState(() {
      _key = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: _key, child: widget.child);
  }
}
