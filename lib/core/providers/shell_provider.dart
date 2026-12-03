// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class ShellProvider extends ChangeNotifier {
  // Null until a screen sets a title; resolved lazily so that no .tr() runs
  // before localization is loaded.
  String? _title;
  List<Widget>? _actions;
  bool _showBackButton = false;
  VoidCallback? _onBack;
  String _activeRoute = '/';

  String get title => _title ?? 'app.title'.tr();
  List<Widget>? get actions => _actions;
  bool get showBackButton => _showBackButton;
  VoidCallback? get onBack => _onBack;
  String get activeRoute => _activeRoute;

  void updateShell({
    String? title,
    List<Widget>? actions,
    bool? showBackButton,
    VoidCallback? onBack,
    String? activeRoute,
  }) {
    if (title != null) _title = title;
    if (actions != null) _actions = actions;
    if (showBackButton != null) _showBackButton = showBackButton;
    _onBack = onBack; // Can be null
    if (activeRoute != null) _activeRoute = activeRoute;

    notifyListeners();
  }

  void setActiveRoute(String route) {
    if (_activeRoute != route) {
      _activeRoute = route;
      if (route == '/') {
        _title = 'home.title'.tr();
        _showBackButton = false;
        _actions = [];
      }
      notifyListeners();
    }
  }
}
