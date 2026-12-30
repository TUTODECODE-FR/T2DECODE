// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:cryptography/cryptography.dart';
import 'tdc_dsl_parser.dart';

class ModuleService {
  static const String _moduleFolder = 'TUTODECODE_Modules';
  static const String _backupFolder = 'TUTODECODE_ModuleBackups';
  static const String _shaFile = '.module_shas.json';
  static const String _jsonExtension = '.json';
  static const String _tdcExtension = '.tdc';
  static const int _maxModuleBytes = 5 * 1024 * 1024; // 5 MB
  static const int _maxBackupsPerModule = 5;

  /// TDC Studio course intros are several paragraphs. 500 characters rejected
  /// python-scripting.tdc (1348) and bash-scripting.tdc (1110) before save.
  static const int maxDescriptionChars = 4000;

  bool _isModuleFile(FileSystemEntity f) {
    if (f is! File) return false;
    final name = f.path.split(Platform.pathSeparator).last;
    if (name.startsWith('.')) return false;
    final lower = name.toLowerCase();
    return lower.endsWith(_jsonExtension) || lower.endsWith(_tdcExtension);
  }

  /// Préfixe des cours livrés par T2C Phantom, dont la signature a été vérifiée
  /// avant l'écriture ([PhantomCoursesService]). Réservé : un import le refuse.
  static const String verifiedPrefix = 't2c-';

  static final _safeId = RegExp(
      r'^(?!t2c-)[\p{L}\p{N}_][\p{L}\p{N} _.\-]{0,63}$',
      unicode: true,
      caseSensitive: false);

  static const _confusables = {
    '\u0410': 'A',
    '\u0412': 'B',
    '\u0415': 'E',
    '\u041A': 'K',
    '\u041C': 'M',
    '\u041D': 'H',
    '\u041E': 'O',
    '\u0420': 'P',
    '\u0421': 'C',
    '\u0422': 'T',
    '\u0425': 'X',
    '\u0391': 'A',
    '\u0392': 'B',
    '\u0395': 'E',
    '\u039F': 'O',
    '\u03A4': 'T',
    '0': 'O',
    '1': 'I',
    '3': 'E',
    '5': 'S',
  };

  /// Vrai si [name] ressemble au nom de l'association ou de l'application
  /// (TUTODECODE, T2DECODE, RNA, variantes avec caractère invisible, espaces,
  /// homoglyphes cyrilliques/grecs, chiffres à la place de lettres, pleine
  /// chasse). Sert à ne jamais laisser un cours importé se faire passer pour
  /// un cours officiel.
  static bool impersonatesBrand(String name) {
    final b = StringBuffer();
    for (final r in name.runes) {
      var c = r;
      if (c >= 0xFF01 && c <= 0xFF5E) c -= 0xFEE0; // pleine chasse
      var ch = String.fromCharCode(c).toUpperCase();
      ch = _confusables[ch] ?? ch;
      // On ne garde que les lettres/chiffres ASCII : espaces, ponctuation et
      // caractères invisibles (Cf) sont ignorés.
      if (RegExp(r'^[A-Z0-9]$').hasMatch(ch)) b.write(ch);
    }
    final t = b.toString();
    return t.contains('TUTODECODE') ||
        t.contains('TUTODEC0DE') ||
        t.contains('T2DECODE') ||
        t.contains('TTDECODE') ||
        t.contains('T2CPHANTOM') ||
        t.contains('WIE4OII896') || // W134011896 après repli des chiffres
        t.contains('ASSOCIATIONTUTO');
  }

  /// Cours lu dans un fichier de modules. Hors livraison vérifiée, le fichier
  /// n'est cru ni sur sa signature ni s'il se dit écrit par l'association.
  Course _courseFrom(Map<String, dynamic> data, String fileName) {
    if (fileName.startsWith(verifiedPrefix)) return Course.fromMap(data);
    final m = Map<String, dynamic>.from(data)
      ..remove('signedBy')
      ..remove('signed_by');
    if (impersonatesBrand('${m['author']} ${m['creator']}')) {
      m.remove('author');
      m.remove('creator');
    }
    m['keywords'] = {
      ...List<String>.from(m['keywords'] ?? const []),
      'EXTERNAL',
    }.toList();
    return Course.fromMap(m);
  }

  Map<String, dynamic>? _parseModuleData(String content) {
    if (TdcDslParser.isTdcDsl(content)) {
      return TdcDslParser.parse(content);
    }
    try {
      final decoded = json.decode(content);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  /// Imports a .tdc DSL or .json course string and saves it as an active external module.
  Future<Course> importModuleContent(String rawContent) async {
    final data = _parseModuleData(rawContent);
    if (data == null) {
      throw Exception('Format de module invalide (ni TDC DSL ni JSON valide)');
    }
    final validationError = _validateModuleMap(data);
    if (validationError != null) {
      throw Exception(validationError);
    }
    if (!_safeId.hasMatch(data['id'] as String)) {
      throw Exception('ID de module invalide');
    }
    final course = _courseFrom(data, '');
    if (!course.chapters.any((chapter) => chapter.content.trim().isNotEmpty)) {
      throw Exception('Contenu vide');
    }
    await saveModule('${course.id}.json', json.encode(data), '');
    return course;
  }

  /// True when [imported] is in [loaded] as a visible external course.
  ///
  /// The settings import action uses this so the success message is shown
  /// only when the course list actually contains the module title and text.
  static bool courseAppearsInList(List<Course> loaded, Course imported) {
    for (final course in loaded) {
      if (course.id != imported.id || course.title != imported.title) {
        continue;
      }
      if (!course.keywords.contains('EXTERNAL')) {
        continue;
      }
      if (course.title.trim().isEmpty) {
        continue;
      }
      if (course.chapters.any((chapter) => chapter.content.trim().isNotEmpty)) {
        return true;
      }
    }
    return false;
  }

  /// Returns the directory where external modules should be placed.
  Future<Directory> getModulesDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/$_moduleFolder');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> getBackupsDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/$_backupFolder');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Scans the modules directory for .json files and loads them as Courses.
  Future<List<Course>> loadExternalModules() async {
    final List<Course> externalCourses = [];
    try {
      final dir = await getModulesDirectory();
      if (!await dir.exists()) return [];

      final List<FileSystemEntity> files = dir.listSync();

      for (final file in files) {
        if (_isModuleFile(file)) {
          try {
            final len = await (file as File).length();
            if (len > _maxModuleBytes) {
              if (kDebugMode) {
                debugPrint(
                    'Skipping module (too large: $len bytes): ${file.path}');
              }
              continue;
            }
            final content = await file.readAsString();
            final data = _parseModuleData(content);
            if (data == null) continue;

            final fileName = file.path.split(Platform.pathSeparator).last;
            final meta = await getSavedMeta(fileName);
            if (meta != null && meta.sha256B64 != null) {
              final bytes = await file.readAsBytes();
              final actualB64 = await _sha256B64(bytes);
              if (actualB64 != meta.sha256B64) {
                if (kDebugMode) {
                  debugPrint(
                      'Skipping module (checksum mismatch): ${file.path}');
                }
                continue;
              }
            }

            // Étape de validation stricte avant parsing complet
            final validationError = _validateModuleMap(data);
            if (validationError != null) {
              if (kDebugMode) {
                debugPrint('Rejet du module ($validationError): ${file.path}');
              }
              continue;
            }

            final course = _courseFrom(data, fileName);
            if (!course.keywords.contains('EXTERNAL')) {
              course.keywords.add('EXTERNAL');
            }

            externalCourses.add(course);
          } catch (e) {
            if (kDebugMode) {
              debugPrint('Error loading module ${file.path}: $e');
            }
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error scanning modules directory: $e');
      }
    }
    return externalCourses;
  }

  /// Scans the modules directory for .json files and loads them as lightweight Courses (without full chapter content).
  Future<bool> _verifyChecksum(File file, String fileName) async {
    final meta = await getSavedMeta(fileName);
    if (meta == null || meta.sha256B64 == null) return true;
    final bytes = await file.readAsBytes();
    final actualB64 = await _sha256B64(bytes);
    if (actualB64 != meta.sha256B64) {
      if (kDebugMode)
        debugPrint('Skipping module (checksum mismatch): ${file.path}');
      return false;
    }
    return true;
  }

  void _applyLazyLoading(Map<String, dynamic> data) {
    if (data['content'] is! List) return;
    for (var chapter in data['content']) {
      if (chapter is Map) {
        chapter['content'] = ''; // Épargne la RAM
        chapter['codeBlocks'] = null;
        chapter['quiz'] = null;
      }
    }
  }

  Future<Course?> _processExternalModuleLight(File file) async {
    try {
      final len = await file.length();
      if (len > _maxModuleBytes) {
        if (kDebugMode)
          debugPrint('Skipping module (too large: $len bytes): ${file.path}');
        return null;
      }

      final fileName = file.path.split(Platform.pathSeparator).last;
      if (!await _verifyChecksum(file, fileName)) return null;

      final content = await file.readAsString();
      final data = _parseModuleData(content);
      if (data == null) return null;

      final validationError = _validateModuleMap(data);
      if (validationError != null) {
        if (kDebugMode)
          debugPrint('Rejet du module ($validationError): ${file.path}');
        return null;
      }

      _applyLazyLoading(data);

      final course = _courseFrom(data, fileName);
      if (!course.keywords.contains('EXTERNAL'))
        course.keywords.add('EXTERNAL');
      if (!course.keywords.contains('LAZY_LOADED'))
        course.keywords.add('LAZY_LOADED');

      return course;
    } catch (e) {
      if (kDebugMode) debugPrint('Error loading module ${file.path}: $e');
      return null;
    }
  }

  /// Scans the modules directory for .json and .tdc files and loads them as lightweight Courses.
  Future<List<Course>> loadExternalModulesLight() async {
    final List<Course> externalCourses = [];
    try {
      final dir = await getModulesDirectory();
      if (!await dir.exists()) return [];

      final List<FileSystemEntity> files = dir.listSync();

      for (final file in files) {
        if (_isModuleFile(file)) {
          final course = await _processExternalModuleLight(file as File);
          if (course != null) {
            externalCourses.add(course);
          }
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Error scanning modules directory: $e');
    }
    return externalCourses;
  }

  /// Loads a full course from an external module file, given its ID.
  Future<Course?> _processFullCourseFile(File file, String courseId) async {
    try {
      final content = await file.readAsString();
      final data = _parseModuleData(content);
      if (data == null) return null;

      if (data['id'] == courseId) {
        final validationError = _validateModuleMap(data);
        if (validationError != null) return null;

        final course =
            _courseFrom(data, file.path.split(Platform.pathSeparator).last);
        if (!course.keywords.contains('EXTERNAL')) {
          course.keywords.add('EXTERNAL');
        }
        return course;
      }
    } catch (_) {}
    return null;
  }

  /// Loads a full course from an external module file, given its ID.
  Future<Course?> loadFullCourse(String courseId) async {
    try {
      final dir = await getModulesDirectory();
      if (!await dir.exists()) return null;

      final List<FileSystemEntity> files = dir.listSync();

      for (final file in files) {
        if (_isModuleFile(file)) {
          final course = await _processFullCourseFile(file as File, courseId);
          if (course != null) return course;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Saves a module's content and its SHA hash.
  Future<void> saveModule(String fileName, String content, String sha) async {
    // Sécurité : Extraire uniquement le nom de fichier pour éviter le Path Traversal
    final safeFileName = fileName.split('/').last.split(r'\').last;
    // Un nom caché (« .module_shas.json ») écraserait les fichiers de contrôle.
    if (safeFileName.isEmpty || safeFileName.startsWith('.')) return;

    final dir = await getModulesDirectory();
    final file = File('${dir.path}/$safeFileName');

    // Backup before overwriting.
    if (await file.exists()) {
      await _backupExisting(file, safeFileName);
    }

    await file.writeAsString(content);
    final bytes = utf8.encode(content);
    final sha256B64 = await _sha256B64(bytes);
    await _updateMeta(
        safeFileName,
        ModuleMeta(
          sha: sha,
          sha256B64: sha256B64,
          size: bytes.length,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ));
  }

  /// Returns the saved SHA for a given module file.
  Future<String?> getSavedSha(String fileName) async {
    final meta = await getSavedMeta(fileName);
    return meta?.sha;
  }

  Future<ModuleMeta?> getSavedMeta(String fileName) async {
    final all = await _loadMetaMap();
    final v = all[fileName];
    if (v is String) {
      // Backward-compat: old format was fileName -> sha.
      return ModuleMeta(sha: v);
    }
    if (v is Map<String, dynamic>) {
      return ModuleMeta.fromMap(v);
    }
    return null;
  }

  Future<Map<String, dynamic>> _loadMetaMap() async {
    final dir = await getModulesDirectory();
    final file = File('${dir.path}/$_shaFile');
    if (await file.exists()) {
      final content = await file.readAsString();
      return json.decode(content);
    }
    return {};
  }

  Future<void> _updateMeta(String fileName, ModuleMeta meta) async {
    final shas = await _loadMetaMap();
    shas[fileName] = meta.toMap();
    final dir = await getModulesDirectory();
    final file = File('${dir.path}/$_shaFile');
    await file.writeAsString(json.encode(shas));
  }

  Future<void> _backupExisting(File existing, String safeFileName) async {
    try {
      final backupsDir = await getBackupsDirectory();
      final ts = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '');
      final backupName = '${safeFileName}_$ts.bak';
      final backupFile = File('${backupsDir.path}/$backupName');
      await existing.copy(backupFile.path);
      await _rotateBackups(safeFileName);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Backup failed for $safeFileName: $e');
      }
    }
  }

  Future<void> _rotateBackups(String safeFileName) async {
    final backupsDir = await getBackupsDirectory();
    final files = backupsDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('${safeFileName}_'))
        .toList();
    files
        .sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    if (files.length <= _maxBackupsPerModule) return;
    for (final f in files.skip(_maxBackupsPerModule)) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }

  Future<List<File>> listBackups(String safeFileName) async {
    final backupsDir = await getBackupsDirectory();
    final files = backupsDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('${safeFileName}_'))
        .toList();
    files
        .sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files;
  }

  Future<List<String>> listRollbackCandidates() async {
    final modulesDir = await getModulesDirectory();
    final moduleFiles = modulesDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith(_jsonExtension))
        .map((f) => f.path.split(Platform.pathSeparator).last)
        .toList();
    final out = <String>[];
    for (final name in moduleFiles) {
      final backups = await listBackups(name);
      if (backups.isNotEmpty) out.add(name);
    }
    out.sort();
    return out;
  }

  Future<bool> rollbackLatest(String safeFileName) async {
    final backups = await listBackups(safeFileName);
    if (backups.isEmpty) return false;
    final dir = await getModulesDirectory();
    final target = File('${dir.path}/$safeFileName');
    await backups.first.copy(target.path);
    return true;
  }

  Future<String> readLocalModule(String safeFileName) async {
    final dir = await getModulesDirectory();
    final file =
        File('${dir.path}/${safeFileName.split('/').last.split(r'\').last}');
    return file.readAsString();
  }

  Future<void> deleteModule(String fileName) async {
    final safeFileName = fileName.split('/').last.split(r'\').last;
    final dir = await getModulesDirectory();
    final file = File('${dir.path}/$safeFileName');
    if (await file.exists()) {
      await file.delete();
    }

    // Clean up meta
    final meta = await _loadMetaMap();
    if (meta.containsKey(safeFileName)) {
      meta.remove(safeFileName);
      final metaFile = File('${dir.path}/$_shaFile');
      await metaFile.writeAsString(json.encode(meta));
    }
  }

  Future<String> _sha256B64(List<int> bytes) async {
    final hash = await Sha256().hash(bytes);
    return base64Encode(hash.bytes);
  }

  /// Valide un module JSON reçu (null = valide), avant tout enregistrement.
  String? validateModuleJson(String content) {
    if (content.length > _maxModuleBytes) return 'Module trop volumineux';
    try {
      final data = json.decode(content);
      if (data is! Map<String, dynamic>) return 'Module invalide';
      return _validateModuleMap(data);
    } catch (_) {
      return 'JSON invalide';
    }
  }

  /// Validation stricte de la structure du module JSON.
  String? _validateModuleMap(Map<String, dynamic> m) {
    // 1. Champs obligatoires au niveau racine
    final requiredFields = [
      'id',
      'title',
      'description',
      'category',
      'content'
    ];
    for (final f in requiredFields) {
      if (m[f] == null) return 'Champ manquant: $f';
    }

    // 2. Types et tailles (Défense contre les débordements mémoire / UI)
    if (m['id'] is! String || (m['id'] as String).length > 64)
      return 'ID invalide ou trop long';
    if (m['title'] is! String || (m['title'] as String).length > 100)
      return 'Titre trop long (>100)';
    if (m['description'] is! String ||
        (m['description'] as String).length > maxDescriptionChars) {
      return 'Description trop longue (>$maxDescriptionChars)';
    }
    if (m['content'] is! List) return 'Le contenu doit être une liste';

    final content = m['content'] as List;
    if (content.isEmpty) return 'Contenu vide';
    if (content.length > 50) return 'Trop de chapitres (>50)';

    // 3. Validation des chapitres
    for (var i = 0; i < content.length; i++) {
      final chap = content[i];
      if (chap is! Map) return 'Chapitre $i invalide';
      if (chap['id'] == null ||
          chap['title'] == null ||
          chap['content'] == null) {
        return 'Chapitre $i: champs obligatoires manquants';
      }

      // Cap chapter markdown (100 KB) and reject a blank chapter body.
      final text = chap['content']?.toString() ?? '';
      if (text.trim().isEmpty) return 'Chapitre $i: contenu vide';
      if (text.length > 102400) {
        return 'Chapitre $i: texte trop volumineux (>100KB)';
      }

      // Sanitarisation basique additionnelle si nécessaire (Markdown hardened plus tard)
    }

    return null; // OK
  }
}

class ModuleMeta {
  final String sha;
  final String? sha256B64;
  final int? size;
  final String? updatedAt;

  const ModuleMeta({
    required this.sha,
    this.sha256B64,
    this.size,
    this.updatedAt,
  });

  factory ModuleMeta.fromMap(Map<String, dynamic> m) {
    return ModuleMeta(
      sha: m['sha']?.toString() ?? '',
      sha256B64: m['sha256_b64']?.toString(),
      size: (m['size'] is num)
          ? (m['size'] as num).toInt()
          : int.tryParse(m['size']?.toString() ?? ''),
      updatedAt: m['updatedAt']?.toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'sha': sha,
        if (sha256B64 != null) 'sha256_b64': sha256B64,
        if (size != null) 'size': size,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}
