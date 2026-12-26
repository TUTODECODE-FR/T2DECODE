// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// Fichier genere par ~/projets/.medias/logos-refonte/generer-dart.py.
// Ne pas modifier a la main : relancer le generateur.
import 'package:flutter/material.dart';

class AppIconVariant {
  const AppIconVariant({
    required this.key,
    required this.label,
    required this.group,
    required this.background,
    required this.letters,
  });

  final String key;
  final String label;
  final String group;
  final Color background;
  final Color letters;

  String get asset => 'assets/icones/$key.png';
}

const List<AppIconVariant> kAppIconVariants = <AppIconVariant>[
  AppIconVariant(
    key: 'sombre',
    label: 'Sombre',
    group: 'Essentielles',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'clair',
    label: 'Clair',
    group: 'Essentielles',
    background: Color(0xFFFFFFFF),
    letters: Color(0xFF0B0B0C),
  ),
  AppIconVariant(
    key: 'couleur',
    label: 'Couleur du projet',
    group: 'Essentielles',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFF6FD3A6),
  ),
  AppIconVariant(
    key: 'inverse',
    label: 'Inverse',
    group: 'Essentielles',
    background: Color(0xFFF5EBDA),
    letters: Color(0xFF0B0B0C),
  ),
  AppIconVariant(
    key: 'printemps',
    label: 'Printemps',
    group: 'Saisons',
    background: Color(0xFFEDF6E3),
    letters: Color(0xFF1E5B2A),
  ),
  AppIconVariant(
    key: 'ete',
    label: 'Ete',
    group: 'Saisons',
    background: Color(0xFF0B2E3A),
    letters: Color(0xFFFFD166),
  ),
  AppIconVariant(
    key: 'automne',
    label: 'Automne',
    group: 'Saisons',
    background: Color(0xFF2B1710),
    letters: Color(0xFFF0A24B),
  ),
  AppIconVariant(
    key: 'hiver',
    label: 'Hiver',
    group: 'Saisons',
    background: Color(0xFF0E1B2A),
    letters: Color(0xFFCDE8F7),
  ),
  AppIconVariant(
    key: 'fetes',
    label: 'Fetes de fin d annee',
    group: 'Saisons',
    background: Color(0xFF123524),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'geometrique',
    label: 'Geometrique',
    group: 'Typographies',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'console',
    label: 'Console',
    group: 'Typographies',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFF9DF2B5),
  ),
  AppIconVariant(
    key: 'classique',
    label: 'Classique',
    group: 'Typographies',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'chaleureux',
    label: 'Chaleureux',
    group: 'Typographies',
    background: Color(0xFFE8D3A9),
    letters: Color(0xFF2B1710),
  ),
  AppIconVariant(
    key: 'duo',
    label: 'Bicolore',
    group: 'Effets',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'degrade',
    label: 'Degrade',
    group: 'Effets',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFF6FD3A6),
  ),
  AppIconVariant(
    key: 'contour',
    label: 'Contour',
    group: 'Effets',
    background: Color(0xFF0B0B0C),
    letters: Color(0xFFF5EBDA),
  ),
  AppIconVariant(
    key: 'neon',
    label: 'Neon',
    group: 'Effets',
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
