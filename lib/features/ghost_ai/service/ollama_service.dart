// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as http;
import 'package:tutodecode/core/security/network_policy.dart';
import 'package:tutodecode/core/services/storage_service.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/ghost_ai/security/ai_safety_guard.dart';

const List<Map<String, String>> kRecommendedModels = [
  {
    'id': 'phi3',
    'label': 'Phi-3 Mini',
    'desc': 'Microsoft — ultra rapide, 2.3 GB',
    'size': '2.3 GB'
  },
  {
    'id': 'llama3.2',
    'label': 'Llama 3.2 3B',
    'desc': 'Meta — léger et efficace, 2.0 GB',
    'size': '2.0 GB'
  },
  {
    'id': 'qwen3:4b',
    'label': 'Qwen3 4B',
    'desc': 'Alibaba — raisonnement, 2.6 GB',
    'size': '2.6 GB'
  },
  {
    'id': 'mistral',
    'label': 'Mistral 7B',
    'desc': 'Polyvalent, bonne qualité, 4.1 GB',
    'size': '4.1 GB'
  },
  {
    'id': 'codellama',
    'label': 'CodeLlama 7B',
    'desc': 'Spécialisé code, 3.8 GB',
    'size': '3.8 GB'
  },
];

// ─── Statut Ollama ─────────────────────────────────────────────────────────
class OllamaStatus {
  final bool running;
  final String? version;
  final List<String> models;
  final String? error;
  const OllamaStatus(
      {required this.running,
      this.version,
      this.models = const [],
      this.error});
}

// ─── Chunk de streaming ─────────────────────────────────────────────────────
class OllamaChunk {
  final String text; // texte à afficher
  final bool isThinking; // est-ce que c'est du raisonnement interne ?
  const OllamaChunk({required this.text, this.isThinking = false});
}

// ─── Service ────────────────────────────────────────────────────────────────
class OllamaService {
  static Future<String> get _base async =>
      await StorageService().getOllamaHost();

  static Future<List<InternetAddress>> _ensureAllowed() async {
    final storage = StorageService();
    if (await storage.getZeroNetworkMode()) {
      throw Exception('Réseau désactivé (mode zéro réseau)');
    }
    // Offline mode: Ollama runs on loopback or on the local network (see
    // OllamaHost); check what its host resolves to, not only the typed name.
    // Requests go to the addresses returned here, so the name is not looked
    // up a second time.
    return NetworkPolicy.resolve(Uri.parse(await _base).host);
  }

  // An HTTP client that connects only to [addrs] (from _ensureAllowed).
  static http.Client _client(List<InternetAddress> addrs) =>
      http.IOClient(NetworkPolicy.httpClient(() => addrs));

  /// Taille maximale d'une réponse de sonde (/api/version, /api/tags).
  static const int maxProbeBytes = 256 * 1024;

  /// Lit [stream] en s'arrêtant (erreur) au-delà de [max] octets, pour qu'un
  /// serveur local malveillant ne puisse pas remplir la mémoire.
  @visibleForTesting
  static Future<List<int>> readCapped(Stream<List<int>> stream, int max) async {
    final out = <int>[];
    await for (final chunk in stream) {
      out.addAll(chunk);
      if (out.length > max) {
        throw const FormatException('Réponse Ollama trop volumineuse');
      }
    }
    return out;
  }

  // GET without following redirects: a 3xx answer is reported as an error.
  static Future<http.Response> _get(
      Uri uri, List<InternetAddress> addrs) async {
    final client = _client(addrs);
    try {
      final req = http.Request('GET', uri)..followRedirects = false;
      final streamed = await client.send(req);
      final body = await readCapped(streamed.stream, maxProbeBytes);
      return http.Response.bytes(body, streamed.statusCode,
          headers: streamed.headers, request: req);
    } finally {
      client.close();
    }
  }

  // Vérifie si Ollama tourne
  static Future<OllamaStatus> checkStatus({
    bool includeModels = true,
    Duration versionTimeout = const Duration(seconds: 5),
    Duration tagsTimeout = const Duration(seconds: 7),
  }) async {
    try {
      final addrs = await _ensureAllowed();
      final baseUrl = await _base;
      // Timeout plus long pour les réseaux distants/VPN
      final res = await _get(Uri.parse('$baseUrl/api/version'), addrs)
          .timeout(versionTimeout);

      if (res.statusCode != 200) {
        return OllamaStatus(
            running: false, error: 'Erreur Serveur (HTTP ${res.statusCode})');
      }

      String? version;
      try {
        version = (jsonDecode(res.body) as Map)['version']?.toString();
      } catch (_) {}

      List<String> models = [];
      if (includeModels) {
        final mRes = await _get(Uri.parse('$baseUrl/api/tags'), addrs)
            .timeout(tagsTimeout);
        if (mRes.statusCode == 200) {
          final list =
              ((jsonDecode(mRes.body) as Map)['models'] as List?) ?? [];
          models = list
              .map((m) => m['name']?.toString() ?? '')
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList();
        }
      }

      return OllamaStatus(running: true, version: version, models: models);
    } on SocketException {
      return const OllamaStatus(
          running: false,
          error: 'Connexion refusée (Vérifiez l\'IP/Port ou le VPN)');
    } on TimeoutException {
      return const OllamaStatus(
          running: false,
          error:
              'Délai d\'attente dépassé (Réseau trop lent ou Serveur injoignable)');
    } catch (e) {
      return OllamaStatus(running: false, error: 'Erreur : ${e.toString()}');
    }
  }

  /// Stream de chunks — gère les modèles "thinking" (qwen3, deepseek-r1...).
  /// Émets des [OllamaChunk] avec isThinking=true pendant la réflexion,
  /// puis isThinking=false pour la réponse finale.
  static Stream<OllamaChunk> stream(
    String model,
    List<Map<String, String>> messages, {
    String system = '',
    String? context,
  }) async* {
    final addrs = await _ensureAllowed();
    final msgs = <Map<String, String>>[];
    String fullSystem = system;
    if (context != null && context.isNotEmpty) {
      fullSystem += """

CONTEXTE ACTUEL DU COURS :
$context

L'utilisateur étudie ce contenu. Utilise ces informations pour répondre de manière précise et personnalisée.""";
    }

    if (fullSystem.isNotEmpty) {
      msgs.add({'role': 'system', 'content': fullSystem});
    }
    for (final m in messages) {
      final role = m['role'] ?? 'user';
      final content = m['content'] ?? '';
      final sanitizedContent =
          role == 'user' ? AISafetyGuard.sanitizePrompt(content) : content;
      msgs.add({'role': role, 'content': sanitizedContent});
    }

    final body = jsonEncode({
      'model': model,
      'messages': msgs,
      'stream': true,
      'options': {
        'num_predict': 600, // Reponses courtes
        'temperature': 0.5, // Moins creatif, plus direct
        'top_k': 20,
        'top_p': 0.8,
      },
    });

    final baseUrl = await _base;
    final req = http.Request('POST', Uri.parse('$baseUrl/api/chat'));
    req.headers['Content-Type'] = 'application/json';
    req.followRedirects = false;
    req.body = body;

    final client = _client(addrs);
    try {
      // Timeout étendu à 60s pour permettre le chargement du modèle en RAM la première fois
      final response = await client.send(req).timeout(
            const Duration(seconds: 60),
            onTimeout: () => throw TimeoutException(
                'Ollama ne répond pas (timeout 60s). Le modèle est peut-être trop lourd ou en cours de chargement.'),
          );
      if (response.statusCode != 200) {
        // Lire le corps d'erreur
        final errBody = await response.stream.bytesToString();
        throw Exception('HTTP ${response.statusCode}: $errBody');
      }

      // État du parsing thinking
      bool inThink = false;

      await for (final line in response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        // Protection contre les flux malveillants sans saut de ligne (DoS)
        if (line.length > 50000) {
          throw Exception(
              'Buffer overflow: Réponse du serveur trop longue sans saut de ligne.');
        }

        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;

        Map<String, dynamic> data;
        try {
          data = jsonDecode(trimmed) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }

        final done = data['done'] as bool? ?? false;
        final content = data['message']?['content']?.toString() ?? '';

        if (content.isNotEmpty) {
          // Traitement token par token des balises <think>
          var buf = content;

          while (buf.isNotEmpty) {
            if (!inThink) {
              final tOpen = buf.indexOf('<think>');
              if (tOpen == -1) {
                // Pas de balise — tout est réponse finale
                if (buf.isNotEmpty) {
                  yield OllamaChunk(text: buf, isThinking: false);
                }
                buf = '';
              } else {
                // Texte avant <think>
                if (tOpen > 0) {
                  yield OllamaChunk(
                      text: buf.substring(0, tOpen), isThinking: false);
                }
                inThink = true;
                buf = buf.substring(tOpen + 7);
              }
            } else {
              // On est dans <think>
              final tClose = buf.indexOf('</think>');
              if (tClose == -1) {
                // Tout le contenu est du thinking
                yield OllamaChunk(text: buf, isThinking: true);
                buf = '';
              } else {
                // Thinking jusqu'à </think>
                if (tClose > 0) {
                  yield OllamaChunk(
                      text: buf.substring(0, tClose), isThinking: true);
                }
                inThink = false;
                buf = buf.substring(tClose + 8);
              }
            }
          }
        }

        if (done) return;
      }
    } finally {
      client.close();
    }
  }

  static Future<List<QuizQuestion>?> generateQcm(
      String model, String content) async {
    try {
      final addrs = await _ensureAllowed();
      final baseUrl = await _base;
      final body = jsonEncode({
        'model': model,
        'messages': [
          {
            'role': 'system',
            'content':
                'Génère un QCM de 3 questions basé sur le texte fourni. Format JSON STRICT : [{"question": "...", "choices": ["...", "..."], "correctIndex": 0, "explanation": "..."}]. Ne renvoie RIEN d\'autre que du JSON valide.'
          },
          {'role': 'user', 'content': content},
        ],
        'stream': false,
        'options': {
          'temperature': 0.1
        }, // Faible créativité pour respecter le format JSON
      });

      final req = http.Request('POST', Uri.parse('$baseUrl/api/chat'));
      req.headers['Content-Type'] = 'application/json';
      req.followRedirects = false;
      req.body = body;

      final client = _client(addrs);
      try {
        final res = await client.send(req).timeout(const Duration(seconds: 30));
        final str = await res.stream.bytesToString();
        final data = jsonDecode(str);
        final msg = data['message']['content'].toString();

        String jsonStr = msg.trim();
        if (jsonStr.contains('```json')) {
          jsonStr = jsonStr.split('```json')[1].split('```')[0].trim();
        } else if (jsonStr.contains('```')) {
          jsonStr = jsonStr.split('```')[1].split('```')[0].trim();
        }

        final arr = jsonDecode(jsonStr) as List;
        return arr
            .map((e) => QuizQuestion.fromMap(e as Map<String, dynamic>))
            .toList();
      } finally {
        client.close();
      }
    } catch (e) {
      return null;
    }
  }
}
