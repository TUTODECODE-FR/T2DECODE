// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_dynamic_icon_plus/flutter_dynamic_icon_plus.dart';

import '../theme/app_icon_variants.dart';
import 'storage_service.dart';

/// Choix de l'icone de l'application, gratuit et entierement local.
///
/// Android et iOS changent reellement l'icone du lanceur. Sur les autres
/// plateformes le choix est enregistre et sert a l'affichage dans
/// l'application : l'icone du bureau y est figee dans le paquet installe.
class AppIconService {
  AppIconService._();

  static const String _variantKey = 'app_icon_variant';
  static const String _followSeasonKey = 'app_icon_follow_season';

  static final StorageService _storage = StorageService();

  /// Vrai la ou l'icone du lanceur peut etre changee a chaud.
  static bool get supportsLauncherChange =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static AppIconVariant variantFor(String key) {
    return kAppIconVariants.firstWhere(
      (AppIconVariant v) => v.key == key,
      orElse: () => kAppIconVariants.first,
    );
  }

  /// Variante choisie a la main, meme si « suivre la saison » est actif.
  static Future<String> selectedVariant() async {
    final String key = await _storage.getString(_variantKey,
        defaultValue: kDefaultIconVariant);
    return variantFor(key).key;
  }

  static Future<bool> followSeason() async {
    return _storage.getBool(_followSeasonKey, defaultValue: false);
  }

  /// Variante de la saison en cours.
  static String seasonalVariant([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    return kSeasonalIcons[d.month] ?? kDefaultIconVariant;
  }

  /// Variante qui doit etre affichee et appliquee maintenant.
  static Future<String> effectiveVariant() async {
    if (await followSeason()) {
      return seasonalVariant();
    }
    return selectedVariant();
  }

  /// Enregistre le choix puis l'applique au lanceur.
  ///
  /// Retourne vrai si l'icone du lanceur a effectivement ete changee, donc si
  /// l'application doit redemarrer pour que tout soit coherent.
  static Future<bool> select(String key, {bool useSeason = false}) async {
    final AppIconVariant v = variantFor(key);
    await _storage.setString(_variantKey, v.key);
    await _storage.setBool(_followSeasonKey, useSeason);
    return _applyToLauncher(useSeason ? seasonalVariant() : v.key);
  }

  /// Active ou coupe le suivi de la saison, et applique l'icone qui en decoule.
  static Future<bool> setFollowSeason(bool value) async {
    await _storage.setBool(_followSeasonKey, value);
    final String key = value ? seasonalVariant() : await selectedVariant();
    return _applyToLauncher(key);
  }

  /// Au demarrage : si la saison a change depuis la derniere fois, l'icone
  /// du lanceur est remise a jour sans rien demander a l'utilisateur.
  static Future<void> syncAtLaunch() async {
    if (!supportsLauncherChange || !await followSeason()) {
      return;
    }
    await _applyToLauncher(seasonalVariant());
  }

  static Future<bool> _applyToLauncher(String key) async {
    if (!supportsLauncherChange) {
      return false;
    }
    if (!await FlutterDynamicIconPlus.supportsAlternateIcons) {
      return false;
    }
    final String? current = await FlutterDynamicIconPlus.alternateIconName;
    final String? cible = key == kDefaultIconVariant ? null : key;
    if (current == cible) {
      return false;
    }
    await FlutterDynamicIconPlus.setAlternateIconName(
      iconName: cible,
      isSilent: true,
    );
    return true;
  }
}
