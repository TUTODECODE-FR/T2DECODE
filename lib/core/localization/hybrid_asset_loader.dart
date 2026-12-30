import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:path_provider/path_provider.dart';

import '../services/tdc_dsl_parser.dart';

class HybridAssetLoader extends AssetLoader {
  const HybridAssetLoader();

  /// Taille maximale d'une traduction déposée par l'utilisateur (les fichiers
  /// livrés font moins de 100 Kio) : au-delà, elle est ignorée.
  static const int maxUserFileBytes = 2 * 1024 * 1024;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async {
    final code = locale.languageCode;
    // 1. Le français, toujours chargé, comble les clés absentes des autres langues
    final base = await _fromAsset('$path/fr.tdc');
    if (code == 'fr') return base;

    // 2. La langue livrée avec l'application (assets/translations/<code>.tdc)
    _mergeDeep(base, await _fromAsset('$path/$code.tdc'));

    // 3. Une traduction déposée par l'utilisateur écrase les deux précédentes :
    //    <Documents>/T2DECODE/translations/<code>.tdc (ou .json, ancien format)
    try {
      final dir = await getApplicationDocumentsDirectory();
      for (final ext in const ['tdc', 'json']) {
        final file = File('${dir.path}/T2DECODE/translations/$code.$ext');
        if (await file.exists()) {
          if (await file.length() > maxUserFileBytes) {
            debugPrint('[HybridAssetLoader] $code.$ext trop gros, ignoré');
            break;
          }
          _mergeDeep(base, _decode(await file.readAsString(), ext));
          break;
        }
      }
    } catch (e) {
      debugPrint('[HybridAssetLoader] Traduction locale $code illisible : $e');
    }
    return base;
  }

  /// Un fichier absent ou mal formé donne une carte vide : l'app reste en
  /// français au lieu de planter.
  Future<Map<String, dynamic>> _fromAsset(String asset) async {
    try {
      return _decode(await rootBundle.loadString(asset), 'tdc');
    } catch (e) {
      debugPrint('[HybridAssetLoader] $asset illisible : $e');
      return <String, dynamic>{};
    }
  }

  static Map<String, dynamic> _decode(String content, String ext) =>
      ext == 'tdc'
          ? TdcDslParser.parseTranslations(content)
          : jsonDecode(content) as Map<String, dynamic>;

  void _mergeDeep(Map<String, dynamic> target, Map<String, dynamic> source) {
    source.forEach((key, value) {
      if (value is Map<String, dynamic> &&
          target[key] is Map<String, dynamic>) {
        _mergeDeep(target[key] as Map<String, dynamic>, value);
      } else {
        target[key] = value;
      }
    });
  }
}
