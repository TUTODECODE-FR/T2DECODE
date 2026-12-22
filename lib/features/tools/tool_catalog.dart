// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:collection';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:tutodecode/core/theme/app_theme.dart';

class ToolCatalogEntry {
  /// Stable id; the tool's texts live under the translation group `tools.<id>`.
  final String id;
  final IconData icon;
  final Color color;
  final String route;
  final String category;

  const ToolCatalogEntry({
    required this.id,
    required this.icon,
    required this.color,
    required this.route,
    required this.category,
  });

  String get titleKey => 'tools.$id.title';
  String get descriptionKey => 'tools.$id.description';
  String get breadcrumbKey => 'tools.$id.breadcrumb';

  // Display texts, resolved in the active locale on every read.
  String get title => titleKey.tr();
  String get description => descriptionKey.tr();
  String get breadcrumb => breadcrumbKey.tr();
}

// ── Catégories ────────────────────────────────────────────────
const String catReseau = 'Réseau & IP';
const String catSecurite = 'Sécurité & Crypto';
const String catSysteme = 'Système & OS';
const String catDev = 'Dev & Code';
const String catReference = 'Référence';

// Category ids are data (compared in code); only their labels are translated.
const Map<String, String> _categoryKeys = {
  catReseau: 'tools.category.network',
  catSecurite: 'tools.category.security',
  catSysteme: 'tools.category.system',
  catDev: 'tools.category.dev',
  catReference: 'tools.category.reference',
};

/// Display label of a category id; an unknown id is shown as it is.
String toolCategoryLabel(String category) {
  final key = _categoryKeys[category];
  return key == null ? category : key.tr();
}

const List<ToolCatalogEntry> toolCatalog = [
  // ── Réseau & IP ──────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'ip_calc',
    icon: Icons.settings_ethernet,
    color: TdcColors.accent,
    route: '/tools/ip-calc',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'ports',
    icon: Icons.lan,
    color: TdcColors.cosmos,
    route: '/tools/ports',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'dns',
    icon: Icons.dns,
    color: TdcColors.cosmos,
    route: '/tools/dns',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'bandwidth',
    icon: Icons.speed,
    color: TdcColors.warning,
    route: '/tools/bandwidth',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'http_status',
    icon: Icons.http,
    color: TdcColors.warning,
    route: '/tools/http-status',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'raid',
    icon: Icons.storage,
    color: TdcColors.success,
    route: '/tools/raid',
    category: catReseau,
  ),

  // ── Sécurité & Crypto ────────────────────────────────────────
  ToolCatalogEntry(
    id: 'password_gen',
    icon: Icons.password,
    color: TdcColors.cosmos,
    route: '/tools/password-gen',
    category: catSecurite,
  ),
  ToolCatalogEntry(
    id: 'hash',
    icon: Icons.fingerprint,
    color: TdcColors.warning,
    route: '/tools/hash',
    category: catSecurite,
  ),
  ToolCatalogEntry(
    id: 'anonymity',
    icon: Icons.manage_accounts,
    color: TdcColors.cosmos,
    route: '/tools/anonymity',
    category: catSecurite,
  ),
  ToolCatalogEntry(
    id: 'ssh',
    icon: Icons.terminal,
    color: TdcColors.info,
    route: '/tools/ssh',
    category: catSecurite,
  ),

  // ── Système & OS ─────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'safe_tools',
    icon: Icons.security,
    color: TdcColors.success,
    route: '/tools/safe-tools',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'chmod',
    icon: Icons.rule,
    color: TdcColors.info,
    route: '/tools/chmod',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'cron',
    icon: Icons.schedule,
    color: TdcColors.success,
    route: '/tools/cron',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'syslog',
    icon: Icons.list_alt,
    color: TdcColors.warning,
    route: '/tools/syslog',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'archive',
    icon: Icons.inventory_2,
    color: TdcColors.warning,
    route: '/tools/archive',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'survival',
    icon: Icons.medication,
    color: TdcColors.warning,
    route: '/tools/survival',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'hardware',
    icon: Icons.memory,
    color: TdcColors.warning,
    route: '/tools/hardware',
    category: catSysteme,
  ),

  // ── Dev & Code ───────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'json',
    icon: Icons.settings_overscan,
    color: TdcColors.warning,
    route: '/tools/json',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'regex',
    icon: Icons.find_replace,
    color: TdcColors.warning,
    route: '/tools/regex',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'base64',
    icon: Icons.code,
    color: TdcColors.success,
    route: '/tools/base64',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'ascii',
    icon: Icons.swap_horiz,
    color: TdcColors.cosmos,
    route: '/tools/ascii',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'cyber_converter',
    icon: Icons.transform,
    color: TdcColors.info,
    route: '/tools/cyber-converter',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'scripts',
    icon: Icons.terminal,
    color: TdcColors.success,
    route: '/tools/scripts',
    category: catDev,
  ),

  // ── Référence ────────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'glossary',
    icon: Icons.menu_book,
    color: TdcColors.cosmos,
    route: '/tools/glossary',
    category: catReference,
  ),
  ToolCatalogEntry(
    id: 'data_converter',
    icon: Icons.analytics,
    color: TdcColors.warning,
    route: '/tools/data-converter',
    category: catReference,
  ),
];

/// Route → breadcrumb label. The labels are read in the active locale on every
/// lookup, so a caller may keep the map (the app shell caches it in a static).
Map<String, String> buildToolBreadcrumbMap() => const _ToolBreadcrumbMap();

class _ToolBreadcrumbMap extends UnmodifiableMapBase<String, String> {
  const _ToolBreadcrumbMap();

  @override
  Iterable<String> get keys => toolCatalog.map((t) => t.route);

  @override
  String? operator [](Object? key) {
    for (final tool in toolCatalog) {
      if (tool.route == key) return tool.breadcrumb;
    }
    return null;
  }
}

/// Returns ordered distinct categories from the catalog
List<String> get toolCategories {
  final seen = <String>{};
  return toolCatalog.map((t) => t.category).where(seen.add).toList();
}
