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
    color: Color(0xFF8B5CF6),
    route: '/tools/ports',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'dns',
    icon: Icons.dns,
    color: Color(0xFF8B5CF6),
    route: '/tools/dns',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'bandwidth',
    icon: Icons.speed,
    color: Color(0xFFF59E0B),
    route: '/tools/bandwidth',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'http_status',
    icon: Icons.http,
    color: Color(0xFFF43F5E),
    route: '/tools/http-status',
    category: catReseau,
  ),
  ToolCatalogEntry(
    id: 'raid',
    icon: Icons.storage,
    color: Color(0xFF10B981),
    route: '/tools/raid',
    category: catReseau,
  ),

  // ── Sécurité & Crypto ────────────────────────────────────────
  ToolCatalogEntry(
    id: 'password_gen',
    icon: Icons.password,
    color: Color(0xFF6366F1),
    route: '/tools/password-gen',
    category: catSecurite,
  ),
  ToolCatalogEntry(
    id: 'hash',
    icon: Icons.fingerprint,
    color: Color(0xFFEF4444),
    route: '/tools/hash',
    category: catSecurite,
  ),
  ToolCatalogEntry(
    id: 'anonymity',
    icon: Icons.manage_accounts,
    color: Color(0xFF8B5CF6),
    route: '/tools/anonymity',
    category: catSecurite,
  ),
  ToolCatalogEntry(
    id: 'ssh',
    icon: Icons.terminal,
    color: Color(0xFF3B82F6),
    route: '/tools/ssh',
    category: catSecurite,
  ),

  // ── Système & OS ─────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'safe_tools',
    icon: Icons.security,
    color: Color(0xFF22C55E),
    route: '/tools/safe-tools',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'chmod',
    icon: Icons.rule,
    color: Color(0xFF3B82F6),
    route: '/tools/chmod',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'cron',
    icon: Icons.schedule,
    color: Color(0xFF14B8A6),
    route: '/tools/cron',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'syslog',
    icon: Icons.list_alt,
    color: Color(0xFFEF4444),
    route: '/tools/syslog',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'archive',
    icon: Icons.inventory_2,
    color: Color(0xFFF59E0B),
    route: '/tools/archive',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'survival',
    icon: Icons.medication,
    color: Color(0xFFEF4444),
    route: '/tools/survival',
    category: catSysteme,
  ),
  ToolCatalogEntry(
    id: 'hardware',
    icon: Icons.memory,
    color: Color(0xFFF59E0B),
    route: '/tools/hardware',
    category: catSysteme,
  ),

  // ── Dev & Code ───────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'json',
    icon: Icons.settings_overscan,
    color: Color(0xFFFACC15),
    route: '/tools/json',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'regex',
    icon: Icons.find_replace,
    color: Color(0xFFF43F5E),
    route: '/tools/regex',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'base64',
    icon: Icons.code,
    color: Color(0xFF14B8A6),
    route: '/tools/base64',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'ascii',
    icon: Icons.swap_horiz,
    color: Color(0xFF6366F1),
    route: '/tools/ascii',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'cyber_converter',
    icon: Icons.transform,
    color: Color(0xFF3B82F6),
    route: '/tools/cyber-converter',
    category: catDev,
  ),
  ToolCatalogEntry(
    id: 'scripts',
    icon: Icons.terminal,
    color: Color(0xFF10B981),
    route: '/tools/scripts',
    category: catDev,
  ),

  // ── Référence ────────────────────────────────────────────────
  ToolCatalogEntry(
    id: 'glossary',
    icon: Icons.menu_book,
    color: Color(0xFF8B5CF6),
    route: '/tools/glossary',
    category: catReference,
  ),
  ToolCatalogEntry(
    id: 'data_converter',
    icon: Icons.analytics,
    color: Color(0xFFEC4899),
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
