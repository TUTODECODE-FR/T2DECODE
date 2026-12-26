// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// Fichier genere par ~/projets/.medias/logos-refonte/generer-dart.py.
// Ne pas modifier a la main : relancer le generateur.
import 'package:flutter/material.dart';

class AppIconVariant {
  const AppIconVariant({
    required this.key,
    required this.labelKey,
    required this.groupKey,
    required this.background,
    required this.letters,
  });

  final String key;

  /// Cle de traduction du nom affiche.
  final String labelKey;

  /// Cle de traduction du groupe sous lequel la variante est rangee.
  final String groupKey;
  final Color background;
  final Color letters;

  String get asset => 'assets/icones/$key.png';
}

const List<AppIconVariant> kAppIconVariants = <AppIconVariant>[
  AppIconVariant(
    key: 'sombre',
    labelKey: 'settings.app_icon.variant.sombre',
    groupKey: 'settings.app_icon.group.essentials',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'clair',
    labelKey: 'settings.app_icon.variant.clair',
    groupKey: 'settings.app_icon.group.essentials',
    background: Color(0xFFFFFFFF),
    letters: Color(0xFF0B0B0C),
  ),
  AppIconVariant(
    key: 'couleur',
    labelKey: 'settings.app_icon.variant.couleur',
    groupKey: 'settings.app_icon.group.essentials',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFF6FD3A6),
  ),
  AppIconVariant(
    key: 'inverse',
    labelKey: 'settings.app_icon.variant.inverse',
    groupKey: 'settings.app_icon.group.essentials',
    background: Color(0xFFF5EBDA),
    letters: Color(0xFF0B0B0C),
  ),
  AppIconVariant(
    key: 'printemps',
    labelKey: 'settings.app_icon.variant.printemps',
    groupKey: 'settings.app_icon.group.seasons',
    background: Color(0xFFEDF6E3),
    letters: Color(0xFF1E5B2A),
  ),
  AppIconVariant(
    key: 'ete',
    labelKey: 'settings.app_icon.variant.ete',
    groupKey: 'settings.app_icon.group.seasons',
    background: Color(0xFF0B2E3A),
    letters: Color(0xFFFFD166),
  ),
  AppIconVariant(
    key: 'automne',
    labelKey: 'settings.app_icon.variant.automne',
    groupKey: 'settings.app_icon.group.seasons',
    background: Color(0xFF2B1710),
    letters: Color(0xFFF0A24B),
  ),
  AppIconVariant(
    key: 'hiver',
    labelKey: 'settings.app_icon.variant.hiver',
    groupKey: 'settings.app_icon.group.seasons',
    background: Color(0xFF0E1B2A),
    letters: Color(0xFFCDE8F7),
  ),
  AppIconVariant(
    key: 'fetes',
    labelKey: 'settings.app_icon.variant.fetes',
    groupKey: 'settings.app_icon.group.seasons',
    background: Color(0xFF123524),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'geometrique',
    labelKey: 'settings.app_icon.variant.geometrique',
    groupKey: 'settings.app_icon.group.typography',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'console',
    labelKey: 'settings.app_icon.variant.console',
    groupKey: 'settings.app_icon.group.typography',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFF9DF2B5),
  ),
  AppIconVariant(
    key: 'classique',
    labelKey: 'settings.app_icon.variant.classique',
    groupKey: 'settings.app_icon.group.typography',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'chaleureux',
    labelKey: 'settings.app_icon.variant.chaleureux',
    groupKey: 'settings.app_icon.group.typography',
    background: Color(0xFFE8D3A9),
    letters: Color(0xFF2B1710),
  ),
  AppIconVariant(
    key: 'duo',
    labelKey: 'settings.app_icon.variant.duo',
    groupKey: 'settings.app_icon.group.effects',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'degrade',
    labelKey: 'settings.app_icon.variant.degrade',
    groupKey: 'settings.app_icon.group.effects',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFF6FD3A6),
  ),
  AppIconVariant(
    key: 'contour',
    labelKey: 'settings.app_icon.variant.contour',
    groupKey: 'settings.app_icon.group.effects',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'neon',
    labelKey: 'settings.app_icon.variant.neon',
    groupKey: 'settings.app_icon.group.effects',
    background: Color(0xFF07070A),
    letters: Color(0xFF6FD3A6),
  ),
];

/// Variante proposee quand « suivre la saison » est actif.
const Map<int, String> kSeasonalIcons = <int, String>{
  1: 'hiver',
  2: 'hiver',
  3: 'printemps',
  4: 'printemps',
  5: 'printemps',
  6: 'ete',
  7: 'ete',
  8: 'ete',
  9: 'automne',
  10: 'automne',
  11: 'automne',
  12: 'fetes',
};

/// Variante installee par defaut : l icone livree avec l application.
const String kDefaultIconVariant = 'sombre';
