// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// ============================================================
// GhostLink — Découverte LAN + messagerie chiffrée pair-à-pair
// Découverte : broadcast UDP port 54321
// Messages   : TCP socket     port 54322
// Protocole v3 (ghost_link_protocol.dart) : AES-256-GCM (clé PBKDF2 → HKDF,
// AAD liée à la salle), identité Ed25519 par appareil, anti-rejeu par
// horodatage + identifiants vus, annonces UDP authentifiées (HMAC).
// ============================================================
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:tutodecode/core/security/network_policy.dart';
import 'ghost_link_protocol.dart';

const int _discoveryPort = 54321;
const int _tcpPort = 54322;
const String _broadcastAddr = '255.255.255.255';
const Duration _announceInterval = Duration(seconds: 3);
const Duration _peerTimeout = Duration(seconds: 10);

// Max length of one incoming TCP line (a packet), about 1 MiB.
const int _maxLineBytes = 1024 * 1024;

// Receive-side limits (GHSA-gr75-ggjr-v7rj).
/// Largest file accepted (and sent) over Ghost Link.
const int maxGhostFileBytes = 20 * 1024 * 1024;
const int _maxConcurrentTransfers = 8;
// Un expéditeur ne peut pas occuper toutes les places ni tout le quota.
const int _maxTransfersPerSender = 1;
const Duration _transferIdleTimeout = Duration(seconds: 60);
const Duration _transferMaxDuration = Duration(minutes: 5);
const int _maxPeers = 64;
const int _maxNameLength = 64;
const int _maxFileNameLength = 128;
const int _maxIdLength = 80;

// Connexions TCP : seules celles qui ont prouvé la clé du salon comptent dans
// _maxConnections ; les autres ont peu de place, peu de temps et peu d'octets.
const int _maxConnections = 32;
const int _maxPendingConnections = 16;
const int _maxPendingLineBytes = 16 * 1024;
const Duration _authDeadline = Duration(seconds: 5);
const Duration _connIdleTimeout = Duration(minutes: 3);
const Duration _challengeWait = Duration(seconds: 3);

// Annonces UDP : budget de datagrammes examinés par seconde. L'adresse source
// est usurpable, donc rien n'est compté par IP avant le HMAC ; les sources
// d'un pair déjà vu en ligne ont leur propre budget.
const int _udpUnknownPerSecond = 100;
const int _udpKnownPerSecond = 400;

// Durée pendant laquelle une IP reste liée à l'empreinte qui l'a utilisée.
const Duration _bindingTtl = Duration(minutes: 30);
const int _maxBindings = 256;

/// Texte venant d'un pair, prêt à être affiché : sans caractères de contrôle
/// ni marques de direction, tronqué à [max] caractères.
String ghostLinkCleanText(String s, int max) {
  bool keep(int r) {
    if (r < 0x20 || (r >= 0x7F && r <= 0x9F)) return false; // contrôles
    if (r >= 0x200B && r <= 0x200F) return false; // zéro-largeur, LRM/RLM
    if (r >= 0x202A && r <= 0x202E) return false; // embeddings bidi
    if (r >= 0x2060 && r <= 0x206F) return false; // isolats bidi, invisibles
    return r != 0xFEFF && r != 0x2028 && r != 0x2029;
  }

  return String.fromCharCodes(s.runes.where(keep).take(max)).trim();
}

/// Empreinte lisible à voix haute : « ghost_ » retiré, groupes de 4.
String ghostLinkFormatFingerprint(String id) {
  final hex = id.startsWith('ghost_') ? id.substring(6) : id;
  return [
    for (var i = 0; i < hex.length; i += 4)
      hex.substring(i, i + 4 > hex.length ? hex.length : i + 4),
  ].join(' ');
}

/// Génère un ID hexadécimal de 32 chars cryptographiquement aléatoire.
String _generateSecureId(String prefix) {
  final rand = Random.secure();
  final bytes = Uint8List.fromList(List.generate(16, (_) => rand.nextInt(256)));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${prefix}_$hex';
}

// ─── Modèles ─────────────────────────────────────────────────
class GhostPeer {
  final String id;
  final String name;
  final String ip;
  final bool isManual;
  DateTime lastSeen;
  bool get isOnline => isManual
      ? _isManualOnline
      : DateTime.now().difference(lastSeen) < _peerTimeout;
  bool _isManualOnline = false;
  final bool isPinned;
  final int protocolVersion;

  GhostPeer({
    required this.id,
    required this.name,
    required this.ip,
    required this.lastSeen,
    this.isManual = false,
    this.isPinned = false,
    this.protocolVersion = 1,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'ip': ip,
        'isManual': isManual,
        'isPinned': isPinned,
        'v': protocolVersion,
      };

  factory GhostPeer.fromMap(Map<String, dynamic> map) => GhostPeer(
        id: map['id'],
        name: map['name'],
        ip: map['ip'],
        lastSeen: DateTime.now(),
        isManual: map['isManual'] ?? false,
        isPinned: map['isPinned'] ?? false,
        protocolVersion: map['v'] ?? 1,
      );
}

class GhostMessage {
  final String id;
  final String fromId;
  final String fromName;
  final String peerIp; // IP de l'autre côté (pour grouper par pair)
  final String text;
  final DateTime timestamp;
  final bool isOwn;

  GhostMessage({
    required this.id,
    required this.fromId,
    required this.fromName,
    required this.peerIp,
    required this.text,
    required this.timestamp,
    required this.isOwn,
    this.expiry,
    this.fileData,
    this.fileName,
  });

  final DateTime? expiry;
  final String? fileName;
  final Uint8List? fileData;

  bool get isExpired => expiry != null && DateTime.now().isAfter(expiry!);
}

// ─── Service ─────────────────────────────────────────────────
class GhostLinkService extends ChangeNotifier {
  static final GhostLinkService _instance = GhostLinkService._();
  factory GhostLinkService() => _instance;
  GhostLinkService._() {
    NetworkPolicy.changes.addListener(_enforcePolicy);
  }

  // Cached Internet decision for the synchronous UDP handler; refreshed at
  // start and on every setting change. Open by default: with no setting on,
  // discovery behaves as before.
  bool _internetAllowed = true;

  Future<void> _refreshInternetAllowed() async {
    _internetAllowed = (await NetworkPolicy.check(NetKind.internet)).allowed;
  }

  /// Whether an announce from [source] is accepted.
  @visibleForTesting
  static bool udpSourceAllowed(
    InternetAddress source, {
    required bool internetAllowed,
  }) =>
      internetAllowed || NetworkPolicy.kindForAddress(source) == NetKind.local;

  /// Applies a changed network setting at once: Zero Network stops the
  /// service; Offline mode closes the connections to Internet addresses.
  Future<void> _enforcePolicy() async {
    await _refreshInternetAllowed();
    if (_running && !(await NetworkPolicy.check(NetKind.local)).allowed) {
      await stop();
      return;
    }
    for (final ip in _activeSockets.keys.toList()) {
      if ((await _allowedAddress(ip)) == null) {
        await _activeSockets.remove(ip)?.close();
      }
    }
    // Connections still waiting to authenticate are not in _activeSockets.
    for (final e in _conns.entries.toList()) {
      if (e.value.authed) continue;
      if ((await _allowedAddress(e.value.ip)) == null) {
        _conns.remove(e.key);
        e.key.destroy();
      }
    }
  }

  // State
  bool _running = false;
  bool get isRunning => _running;
  String? _lastStartError;
  String? get lastStartError => _lastStartError;

  bool _stealthMode = true;
  bool get stealthMode => _stealthMode;

  String _localIp = '';
  String _localId = '';
  String _localName = 'Ghost';
  String get localIp => _localIp;
  String get localName => _localName;

  void setStealthMode(bool val) {
    _stealthMode = val;
    notifyListeners();
  }

  final Map<String, GhostPeer> _peers = {};
  List<GhostPeer> get peers =>
      _peers.values.toList()..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

  // Messages groupés par IP du pair
  final Map<String, List<GhostMessage>> _conversations = {};
  List<GhostMessage> getConversation(String peerIp) =>
      _conversations[peerIp] ?? [];

  // Progression des transferts de fichiers (clé = msgId)
  final Map<String, double> _fileProgress = {};
  double getFileProgress(String msgId) => _fileProgress[msgId] ?? 0.0;

  // Buffers de réception pour les fichiers (clé = msgId)
  final Map<String, _IncomingFile> _incomingFiles = {};

  @visibleForTesting
  int get incomingTransferCount => _incomingFiles.length;

  @visibleForTesting
  int get conversationCount => _conversations.length;

  // Sockets
  RawDatagramSocket? _udpSocket;
  ServerSocket? _tcpServer;
  final Map<String, Socket> _activeSockets = {};
  Timer? _announceTimer;
  Timer? _cleanupTimer;

  /// Mémoire gardée pour les messages reçus : par conversation (les plus
  /// anciens partent), et au total (les nouveaux sont refusés).
  static const int maxConversationMessages = 500;
  static const int maxConversationBytes = 40 * 1024 * 1024;
  static const int maxHeldBytes = 100 * 1024 * 1024;
  static const int maxConversations = 128;

  static int _heldBytes(Iterable<GhostMessage> l) =>
      l.fold(0, (n, m) => n + m.text.length * 2 + (m.fileData?.length ?? 0));

  /// Conversation où ranger [size] octets reçus de [ip], ou null si pleine.
  List<GhostMessage>? _roomFor(String ip, int size) {
    if (!_conversations.containsKey(ip) &&
        _conversations.length >= maxConversations) {
      return null;
    }
    final conv = _conversations.putIfAbsent(ip, () => []);
    var held = _heldBytes(conv);
    while (conv.isNotEmpty &&
        (conv.length >= maxConversationMessages ||
            held + size > maxConversationBytes)) {
      final old = conv.removeAt(0);
      held -= _heldBytes([old]);
      _incomingFiles.remove(old.id);
      _fileProgress.remove(old.id);
    }
    final pending = _incomingFiles.values.fold(0, (n, f) => n + f.expected);
    final total =
        _conversations.values.fold(0, (n, c) => n + _heldBytes(c)) + pending;
    return total + size > maxHeldBytes ? null : conv;
  }

  // Budget UDP par seconde (voir udpBudgetAllows)
  int _udpWindowStartMs = 0;
  int _udpUnknownCount = 0;
  int _udpKnownCount = 0;

  // Connexions TCP (état par socket) et IP ↔ empreinte vérifiée.
  final Map<Socket, _Conn> _conns = {};
  final Map<String, _Binding> _boundIds = {};
  final Set<String> _identityConflicts = {};
  // Gardes anti-rejeu des annonces, gardées d'un start() à l'autre.
  final Map<String, GhostReplayGuard> _announceGuards = {};
  final Set<String> _verifiedIds = {};
  static const String _verifiedPrefKey = 'ghost_link_verified_ids';

  /// Une autre empreinte que celle déjà vue a parlé depuis [ip] : ses
  /// messages sont écartés.
  bool identityConflict(String ip) => _identityConflicts.contains(ip);

  /// Empreinte vérifiée (par signature) du pair, ou null tant qu'elle est
  /// inconnue (pair manuel jamais contacté).
  String? peerFingerprint(GhostPeer peer) {
    if (!peer.id.startsWith('manual_')) return peer.id;
    return _boundIds[peer.ip]?.id;
  }

  bool isVerified(String? fingerprint) =>
      fingerprint != null && _verifiedIds.contains(fingerprint);

  /// L'utilisateur a comparé l'empreinte avec celle affichée sur l'autre appareil.
  Future<void> setVerified(String fingerprint, bool value) async {
    if (value) {
      _verifiedIds.add(fingerprint);
    } else {
      _verifiedIds.remove(fingerprint);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_verifiedPrefKey, _verifiedIds.toList());
    } catch (_) {}
  }

  /// Un autre pair porte le même nom (casse ignorée) : le nom ne prouve rien.
  bool hasDuplicateName(GhostPeer peer) {
    final n = peer.name.toLowerCase();
    return _peers.values.any(
      (p) =>
          p.id != peer.id &&
          p.name.toLowerCase() == n &&
          !p.id.startsWith('manual_'),
    );
  }

  bool _bindIdentity(String ip, String id) {
    final now = DateTime.now();
    final bound = _boundIds[ip];
    if (bound == null || now.difference(bound.lastSeen) > _bindingTtl) {
      if (bound == null && _boundIds.length >= _maxBindings) {
        _boundIds.removeWhere(
          (_, b) => now.difference(b.lastSeen) > _bindingTtl,
        );
        if (_boundIds.length >= _maxBindings) return false;
      }
      _boundIds[ip] = _Binding(id, now);
      return true;
    }
    if (bound.id == id) {
      bound.lastSeen = now;
      return true;
    }
    if (_identityConflicts.add(ip)) notifyListeners();
    return false;
  }

  // ─── Démarrage ──────────────────────────────────────────────
  Future<bool> start({String? name}) async {
    if (_running) return true;
    _lastStartError = null;
    final policy = await NetworkPolicy.check(NetKind.local);
    if (!policy.allowed) {
      _lastStartError = policy.message;
      return false;
    }
    await _refreshInternetAllowed();
    try {
      _localIp = await _resolveLocalIp();
      _localName = await _resolveLocalName(name);

      // Identité Ed25519 propre à l'appareil : l'identifiant annoncé est
      // l'empreinte de la clé publique, il ne peut donc pas être usurpé.
      _identity = await _loadIdentity();
      _localId = _identity!.deviceId;
      await _loadPeers();
      try {
        final prefs = await SharedPreferences.getInstance();
        _verifiedIds.addAll(prefs.getStringList(_verifiedPrefKey) ?? []);
      } catch (_) {}

      // Charger le mot de passe de salle depuis le stockage sécurisé.
      // Si aucun mot de passe n'a jamais été défini, générer un mot de passe
      // aléatoire unique par appareil et le persister (évite le mot de passe
      // partagé entre tous les appareils).
      var savedPassword = await _readRoomPassword();
      if (_secretsInMemoryOnly) savedPassword ??= _roomPassword;
      if (savedPassword == null || savedPassword.isEmpty) {
        savedPassword = _generateSecureId('room');
        await _persistRoomPassword(savedPassword);
      }
      await _applyRoomPassword(savedPassword);

      // Socket UDP pour discovery (optionnel selon OS/politiques réseau).
      try {
        _udpSocket = await _bindDiscoverySocket();
        _udpSocket!.broadcastEnabled = true;
        _udpSocket!.listen(_onUdpData);
      } catch (e) {
        _udpSocket = null;
        _lastStartError =
            'Découverte LAN limitée sur cet OS. Ajoutez des pairs via IP manuelle.';
        if (kDebugMode) debugPrint('[GhostLink] UDP discovery disabled: $e');
      }

      // Serveur TCP pour recevoir les messages
      _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, _tcpPort);
      _tcpServer!.listen(_onNewTcpConnection, onError: (_) {});

      _running = true;
      notifyListeners();

      // Annoncer périodiquement
      unawaited(_announce());
      _announceTimer = Timer.periodic(
        _announceInterval,
        (_) => unawaited(_announce()),
      );
      _cleanupTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
        // Fallback for _enforcePolicy: the settings may change without a signal.
        if (!(await NetworkPolicy.check(NetKind.local)).allowed) {
          await stop();
          return;
        }
        _cleanupPeers();
        _cleanupMessages();
        _cleanupTransfers();
        _cleanupConnections();
      });

      if (kDebugMode) {
        debugPrint('[GhostLink] Started. IP=$_localIp Name=$_localName');
      }
      return true;
    } catch (e) {
      await stop();
      _lastStartError = _formatStartupError(e);
      if (kDebugMode) debugPrint('[GhostLink] Start failed: $_lastStartError');
      notifyListeners();
      return false;
    }
  }

  Future<void> stop() async {
    _announceTimer?.cancel();
    _cleanupTimer?.cancel();
    _udpSocket?.close();
    await _tcpServer?.close();
    for (final s in _activeSockets.values) {
      await s.close();
    }
    for (final s in _conns.keys.toList()) {
      s.destroy();
    }
    _activeSockets.clear();
    _conns.clear();
    _boundIds.clear();
    _identityConflicts.clear();
    _incomingFiles.clear();
    _peers.removeWhere((key, value) => !value.isPinned); // Keep pinned peers
    _running = false;
    notifyListeners();
  }

  // ─── Persistence ──────────────────────────────────────────────
  static const String _prefKey = 'ghost_link_pinned_peers';

  Future<void> _savePeers() async {
    final prefs = await SharedPreferences.getInstance();
    final pinned = _peers.values
        .where((p) => p.isPinned)
        .map((p) => jsonEncode(p.toMap()))
        .toList();
    await prefs.setStringList(_prefKey, pinned);
  }

  Future<void> _loadPeers() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_prefKey) ?? [];
    for (final it in list) {
      try {
        final peer = GhostPeer.fromMap(jsonDecode(it));
        _peers[peer.id] = peer;
      } catch (_) {}
    }
    notifyListeners();
  }

  // ─── Security ───────────────────────────────────────────────
  // La clé AES-256 est dérivée du mot de passe de la salle via PBKDF2-HMAC-SHA256.
  // Par défaut : salle publique TUTODECODE (toutes les instances communiquent).
  // L'utilisateur peut rejoindre une salle privée avec un mot de passe personnalisé.
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _kRoomPasswordKey = 'ghost_link_room_password_v1';
  static const String _kRoomPasswordFallbackPrefKey =
      'ghost_link_room_password_fallback_v1';

  static const String _kDeviceSeedKey = 'ghost_link_device_seed_v1';
  static const String _kDeviceSeedFallbackPrefKey =
      'ghost_link_device_seed_fallback_v1';

  String _roomPassword =
      ''; // Initialisé dans start() depuis le stockage sécurisé
  GhostDeviceIdentity? _identity;
  GhostRoomKeys? _keys;
  GhostLinkCodec? _codec;
  GhostAnnounceCodec? _announceCodec;

  /// Fingerprint of this device (its id), to compare out of band.
  String get localId => _localId;

  String get roomPassword => _roomPassword;

  /// Public room id, derived by HKDF from the PBKDF2 key (never directly
  /// from the password, so it gives no shortcut to guess it).
  String get roomHash => _keys?.roomId ?? '';

  /// Derives the room keys and resets the codecs (and their replay guards:
  /// ids are per key).
  Future<void> _applyRoomPassword(String password) async {
    _roomPassword = password;
    final keys = await GhostRoomKeys.derive(password);
    // A newer password was set while deriving: keep its keys.
    if (_roomPassword != password) return;
    _keys = keys;
    _codec = GhostLinkCodec(keys: keys, identity: _identity!);
    // The announce replay guard outlives restarts and password re-applies:
    // an announce seen in the last minute stays refused.
    if (_announceGuards.length >= 4 &&
        !_announceGuards.containsKey(keys.roomId)) {
      _announceGuards.remove(_announceGuards.keys.first);
    }
    _announceCodec = GhostAnnounceCodec(
      keys: keys,
      replayGuard: _announceGuards.putIfAbsent(
        keys.roomId,
        () => GhostReplayGuard(
          window: ghostLinkAnnounceWindow,
          skew: ghostLinkAnnounceSkew,
          maxEntries: 1024,
        ),
      ),
    );
  }

  bool _secretsInMemoryOnly = false;

  /// Vrai si le trousseau du système refuse l'écriture : le mot de passe de la
  /// salle et l'identité ne sont alors jamais écrits en clair, et changent au
  /// prochain lancement.
  bool get secretsInMemoryOnly => _secretsInMemoryOnly;

  /// Reprend un secret que les versions ≤ 1.0.16 écrivaient en clair, le range
  /// dans le trousseau et efface la copie en clair. Sans trousseau, la copie
  /// reste : l'effacer ferait perdre le salon et l'identité de l'utilisateur.
  Future<String?> _migratePlaintext(String prefKey, String secureKey) async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(prefKey);
    if (value == null) return null;
    try {
      await _secureStorage.write(key: secureKey, value: value);
      await prefs.remove(prefKey);
    } catch (_) {
      // Pas de trousseau : rien n'est réécrit.
    }
    return value;
  }

  Future<GhostDeviceIdentity> _loadIdentity() async {
    final current = _identity;
    if (current != null) return current; // stable tant que l'app tourne
    String? stored;
    try {
      stored = await _secureStorage.read(key: _kDeviceSeedKey);
    } catch (_) {
      // Linux/Windows peuvent ne pas avoir de keychain configurée.
    }
    stored ??= await _migratePlaintext(
      _kDeviceSeedFallbackPrefKey,
      _kDeviceSeedKey,
    );
    if (stored != null) {
      try {
        final seed = base64Decode(stored);
        if (seed.length == 32) return GhostDeviceIdentity.fromSeed(seed);
      } catch (_) {
        // Corrupted value: regenerate below.
      }
    }
    final seed = GhostDeviceIdentity.newSeed();
    final value = base64Encode(seed);
    try {
      await _secureStorage.write(key: _kDeviceSeedKey, value: value);
    } catch (_) {
      _secretsInMemoryOnly = true;
    }
    return GhostDeviceIdentity.fromSeed(seed);
  }

  /// Change le mot de passe de la salle et re-dérive la clé.
  /// Si le champ est laissé vide, un nouveau mot de passe aléatoire est généré.
  Future<void> setRoomPassword(String password) async {
    final p =
        password.trim().isEmpty ? _generateSecureId('room') : password.trim();
    _roomPassword = p;
    // No packet goes out with the old room keys while the new ones derive.
    _keys = null;
    _codec = null;
    _announceCodec = null;
    notifyListeners();
    await _persistRoomPassword(p);
    if (_identity != null) await _applyRoomPassword(p);
    notifyListeners();
  }

  Future<String> _resolveLocalIp() async {
    try {
      final info = NetworkInfo();
      final wifiIp = await info.getWifiIP();
      if (wifiIp != null && wifiIp.isNotEmpty) return wifiIp;
    } catch (_) {
      // Fallback via interfaces réseau natives si plugin indisponible.
    }

    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback &&
              !addr.address.startsWith('169.254.') &&
              addr.address.isNotEmpty) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  Future<String> _resolveLocalName(String? preferredName) async {
    if (preferredName != null && preferredName.trim().isNotEmpty) {
      return preferredName.trim();
    }
    try {
      final di = DeviceInfoPlugin();
      if (Platform.isMacOS) return (await di.macOsInfo).computerName;
      if (Platform.isWindows) return (await di.windowsInfo).computerName;
      if (Platform.isIOS) return (await di.iosInfo).name;
      if (Platform.isAndroid) return (await di.androidInfo).model;
    } catch (_) {
      // Fallback si plugin non disponible sur la cible.
    }
    return Platform.localHostname;
  }

  Future<String?> _readRoomPassword() async {
    try {
      final value = await _secureStorage.read(key: _kRoomPasswordKey);
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {
      // Linux/Windows peuvent ne pas avoir de keychain configurée.
    }
    return _migratePlaintext(_kRoomPasswordFallbackPrefKey, _kRoomPasswordKey);
  }

  Future<void> _persistRoomPassword(String value) async {
    try {
      await _secureStorage.write(key: _kRoomPasswordKey, value: value);
    } catch (_) {
      _secretsInMemoryOnly = true;
    }
    // L'ancienne copie en clair ne vaut plus rien.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kRoomPasswordFallbackPrefKey);
  }

  Future<RawDatagramSocket> _bindDiscoverySocket() async {
    Object? lastError;
    final attempts = <Map<String, bool>>[
      {'reuseAddress': true, 'reusePort': true},
      {'reuseAddress': true, 'reusePort': false},
      {'reuseAddress': false, 'reusePort': false},
    ];

    for (final options in attempts) {
      try {
        return await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          _discoveryPort,
          reuseAddress: options['reuseAddress']!,
          reusePort: options['reusePort']!,
        );
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? Exception('Impossible de créer le socket UDP');
  }

  String _formatStartupError(Object error) {
    if (error is SocketException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('address already in use')) {
        return 'Port Ghost Link déjà utilisé (UDP $_discoveryPort / TCP $_tcpPort).';
      }
      if (msg.contains('operation not permitted') ||
          msg.contains('permission denied')) {
        return 'Permission réseau refusée par le système.';
      }
      return 'Erreur socket: ${error.message}';
    }
    return error.toString();
  }

  // ─── Discovery UDP ───────────────────────────────────────────
  Future<void> _announce() async {
    final codec = _announceCodec;
    if (_udpSocket == null || _stealthMode || codec == null) return;
    // HMAC-authenticated with the room key: only members of the same room
    // can announce themselves, and announces cannot be replayed.
    final msg = await codec.build(
      identity: _identity!,
      name: _localName,
      ip: _localIp,
    );
    _udpSocket?.send(
      utf8.encode(msg),
      InternetAddress(_broadcastAddr),
      _discoveryPort,
    );
  }

  /// Budget de datagrammes examinés par seconde. Compter par adresse source
  /// ne protège de rien (elle est usurpable, et le HMAC n'est pas encore
  /// vérifié) : le plafond est global, avec un budget à part pour les sources
  /// d'un pair déjà vu en ligne.
  @visibleForTesting
  bool udpBudgetAllows({required bool known}) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _udpWindowStartMs >= 1000) {
      _udpWindowStartMs = nowMs;
      _udpUnknownCount = 0;
      _udpKnownCount = 0;
    }
    return known
        ? ++_udpKnownCount <= _udpKnownPerSecond
        : ++_udpUnknownCount <= _udpUnknownPerSecond;
  }

  void _onUdpData(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final dg = _udpSocket?.receive();
    if (dg == null) return;
    // Limite de taille : un paquet de découverte ne dépasse pas 512 octets.
    if (dg.data.length > 512) return;

    // A refused Internet class (Offline mode) drops announces from public sources.
    if (!udpSourceAllowed(dg.address, internetAllowed: _internetAllowed)) {
      return;
    }
    final sourceIp = dg.address.address;
    final known = _peers.values.any((p) => p.ip == sourceIp && p.isOnline);
    if (!udpBudgetAllows(known: known)) return;

    unawaited(_handleAnnounce(dg.data, sourceIp));
  }

  Future<void> _handleAnnounce(List<int> bytes, String sourceIp) async {
    final codec = _announceCodec;
    if (codec == null) return;
    try {
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      // Other room, legacy, forged, stale or replayed announces: null.
      // The authenticated ip field must be the datagram's source: a captured
      // announce re-sent from another host is refused.
      final announce = await codec.verify(data, sourceIp: sourceIp);
      if (announce == null) return;
      if (!_bindIdentity(sourceIp, announce.id)) return;
      // The address is the datagram's source, never a field of the payload.
      if (_registerNetworkPeer(
        announce.id,
        announce.name,
        sourceIp,
        version: ghostLinkProtocolVersion,
      )) {
        notifyListeners();
      }
    } catch (_) {}
  }

  // ─── Manual Peers ───────────────────────────────────────────
  Future<void> addManualPeer(String ip, String name) async {
    final id = 'manual_$ip';
    final peer = GhostPeer(
      id: id,
      name: name.isEmpty ? 'Peer ($ip)' : name,
      ip: ip,
      lastSeen: DateTime.now(),
      isManual: true,
      isPinned: true, // Auto-pin manual IPs for stability
    );
    _peers[id] = peer;
    await _savePeers();
    notifyListeners();
    await verifyPeerConnection(ip);
  }

  Future<void> togglePin(String peerId) async {
    if (_peers.containsKey(peerId)) {
      final p = _peers[peerId]!;
      _peers[peerId] = GhostPeer(
        id: p.id,
        name: p.name,
        ip: p.ip,
        lastSeen: p.lastSeen,
        isManual: p.isManual,
        isPinned: !p.isPinned,
      );
      await _savePeers();
      notifyListeners();
    }
  }

  /// The addresses to connect to for the peer [ip], or null when the policy
  /// refuses it (or it cannot be resolved).
  Future<List<InternetAddress>?> _allowedAddress(String ip) async {
    try {
      return await NetworkPolicy.resolve(ip);
    } catch (_) {
      return null;
    }
  }

  Future<bool> verifyPeerConnection(String ip) async {
    final id = 'manual_$ip';
    if (!_peers.containsKey(id)) return false;

    final addrs = await _allowedAddress(ip);
    if (addrs == null) {
      _peers[id]!._isManualOnline = false;
      notifyListeners();
      return false;
    }

    try {
      final socket = await NetworkPolicy.connect(
        addrs,
        _tcpPort,
        timeout: const Duration(seconds: 2),
      );
      await socket.close();
      _peers[id]!._isManualOnline = true;
      _peers[id]!.lastSeen = DateTime.now();
      notifyListeners();
      return true;
    } catch (_) {
      _peers[id]!._isManualOnline = false;
      notifyListeners();
      return false;
    }
  }

  void _cleanupPeers() {
    final before = _peers.length;
    _peers.removeWhere((_, peer) => !peer.isManual && !peer.isOnline);
    // For manual peers, we just update status periodically
    for (final p in _peers.values.where((p) => p.isManual)) {
      verifyPeerConnection(p.ip);
    }
    if (_peers.length != before) notifyListeners();
  }

  void _cleanupMessages() {
    bool changed = false;
    for (final ip in _conversations.keys) {
      final list = _conversations[ip]!;
      final count = list.length;
      list.removeWhere((m) => m.isExpired);
      if (list.length != count) changed = true;
    }
    // Une conversation vidée rend sa place (voir [maxConversations]).
    _conversations.removeWhere((_, l) => l.isEmpty);
    if (changed) notifyListeners();
  }

  // ─── Messaging TCP ───────────────────────────────────────────
  /// Adds a peer seen on the network (UDP announce or TCP handshake).
  /// Returns true when the peer list changed.
  ///
  /// Ids are fingerprints of Ed25519 keys, checked by the codecs. A known id
  /// still never gets overwritten:
  /// an existing id only refreshes `lastSeen` when it comes from the same
  /// address. `manual_` ids belong to the user, and the list is capped.
  bool _registerNetworkPeer(
    String? id,
    String? name,
    String ip, {
    int version = 1,
  }) {
    if (id == null || id.isEmpty || id.length > _maxIdLength) return false;
    if (id == _localId || id.startsWith('manual_')) return false;
    final existing = _peers[id];
    if (existing != null) {
      if (existing.ip == ip) existing.lastSeen = DateTime.now();
      return false;
    }
    if (_peers.length >= _maxPeers) return false;
    var display = ghostLinkCleanText(name ?? '', _maxNameLength);
    if (display.isEmpty) display = 'Inconnu';
    _peers[id] = GhostPeer(
      id: id,
      name: display,
      ip: ip,
      lastSeen: DateTime.now(),
      protocolVersion: version,
    );
    return true;
  }

  Future<void> _onNewTcpConnection(Socket socket) async {
    if (!(await NetworkPolicy.checkPeer(socket.remoteAddress)).allowed) {
      socket.destroy();
      return;
    }
    final remoteIp = socket.remoteAddress.address;
    _makeRoomForPending();
    // Nothing sealed is sent before the client has proved it knows the room
    // key (see _handleIncomingPacket): only a random challenge goes out.
    _setupSocket(socket, remoteIp, outbound: false);
  }

  /// Keeps the number of unauthenticated connections bounded: when full, the
  /// oldest connection of the address holding the most of them is dropped.
  void _makeRoomForPending() {
    final pending = _conns.entries.where((e) => !e.value.authed).toList();
    if (pending.length < _maxPendingConnections) return;
    final perIp = <String, int>{};
    for (final e in pending) {
      perIp[e.value.ip] = (perIp[e.value.ip] ?? 0) + 1;
    }
    final worstIp =
        perIp.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final victims = pending.where((e) => e.value.ip == worstIp).toList()
      ..sort((a, b) => a.value.opened.compareTo(b.value.opened));
    victims.first.key.destroy();
    _conns.remove(victims.first.key);
  }

  /// Drops connections that never authenticated in time and idle ones.
  void _cleanupConnections() {
    final now = DateTime.now();
    for (final e in _conns.entries.toList()) {
      final c = e.value;
      final tooOld = !c.authed
          ? now.difference(c.opened) > _authDeadline
          : now.difference(c.lastActivity) > _connIdleTimeout;
      if (tooOld) {
        e.key.destroy();
        _conns.remove(e.key);
      }
    }
  }

  /// Marks [conn] as having proved the room key and signed with [senderId].
  /// Returns false (and drops the socket) when the authenticated quota is full.
  bool _authenticate(Socket socket, _Conn conn, String senderId) {
    final authed = _conns.values.where((c) => c.authed).length;
    if (authed >= _maxConnections && !_activeSockets.containsKey(conn.ip)) {
      socket.destroy();
      return false;
    }
    conn.authed = true;
    conn.peerId = senderId;
    final previous = _activeSockets[conn.ip];
    if (previous != null && !identical(previous, socket)) previous.destroy();
    _activeSockets[conn.ip] = socket;
    if (!conn.handshakeSent) {
      conn.handshakeSent = true;
      unawaited(_sendHandshake(socket));
    }
    return true;
  }

  void _setupSocket(Socket socket, String remoteIp, {required bool outbound}) {
    final conn = _Conn(remoteIp);
    _conns[socket] = conn;
    if (outbound) {
      // One connection per address: close the one it replaces.
      final previous = _activeSockets[remoteIp];
      if (previous != null && !identical(previous, socket)) previous.destroy();
      _activeSockets[remoteIp] = socket;
      conn.handshakeSent = true; // we speak first, see sendMessage
    }
    // Write errors (peer reset) must not surface as unhandled errors.
    unawaited(socket.done.then((_) {}, onError: (_) {}));
    // Channel nonce for this connection: whatever the peer seals for us must
    // carry it, so a packet cannot be replayed on another connection.
    try {
      socket.write(
        '${jsonEncode({'type': 'challenge', 'nonce': conn.ownNonce})}\n',
      );
    } catch (_) {}
    void forget() {
      _conns.remove(socket);
      if (identical(_activeSockets[remoteIp], socket)) {
        _activeSockets.remove(remoteIp);
      }
    }

    // Bytes since the last newline: a peer must not make us buffer an
    // unbounded line (the largest normal one is a 64 KB file chunk, encrypted
    // and base64-encoded, i.e. ~120 KB). Checked per read, so the
    // cap is about 1 MiB, and 16 KiB until the peer has authenticated.
    var lineBytes = 0;
    socket
        .cast<List<int>>()
        .map((bytes) {
          final nl = bytes.lastIndexOf(0x0A);
          lineBytes =
              nl == -1 ? lineBytes + bytes.length : bytes.length - nl - 1;
          final cap = conn.authed ? _maxLineBytes : _maxPendingLineBytes;
          if (lineBytes <= cap) return bytes;
          socket.destroy();
          return const <int>[];
        })
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        // asyncMap handles one line at a time, in order.
        .asyncMap((line) => _handleIncomingPacket(line, remoteIp, socket))
        .listen(
          null,
          onDone: forget,
          onError: (_) {
            // Socket error or invalid UTF-8: drop the connection.
            forget();
            socket.destroy();
          },
          cancelOnError: false,
        );
  }

  /// Sealed like every other packet: only room members can register. Sent by
  /// the connecting side first, by the accepting side only once the other has
  /// authenticated (nobody gets a sealed packet without knowing the key).
  Future<void> _sendHandshake(Socket socket) =>
      _sendPacket(socket, {'type': 'handshake', 'name': _localName});

  Future<void> _handleIncomingPacket(
    String raw,
    String senderIp,
    Socket socket,
  ) async {
    try {
      final conn = _conns[socket];
      if (conn == null) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final type = data['type'] as String;

      switch (type) {
        case 'challenge':
          final nonce = data['nonce'];
          if (ghostLinkIsId32(nonce) && !conn.peerNonce.isCompleted) {
            conn.peerNonce.complete(nonce as String);
          }
          break;
        case 'secure_msg':
          final codec = _codec;
          if (codec == null) break;
          // Decrypts, checks the sender signature, the room, replays and that
          // the packet was made for this very connection.
          final result = await codec.open(data, expectedChannel: conn.ownNonce);
          final opened = result.message;
          if (opened == null) {
            if (kDebugMode) {
              debugPrint('[GhostLink] Packet rejected: ${result.rejection}');
            }
            break;
          }
          // One identity per connection, and one per source address.
          if (conn.peerId != null && conn.peerId != opened.senderId) break;
          if (!_bindIdentity(senderIp, opened.senderId)) break;
          if (!conn.authed && !_authenticate(socket, conn, opened.senderId)) {
            break;
          }
          conn.lastActivity = DateTime.now();
          // The sender id comes from the verified key, never from the body.
          final inner = {
            ...opened.body,
            'fromId': opened.senderId,
            'ts': opened.timestampMs,
          };
          switch (inner['type']) {
            case 'handshake':
              final name = inner['name'];
              if (_registerNetworkPeer(
                opened.senderId,
                name is String ? name : null,
                senderIp,
                version: ghostLinkProtocolVersion,
              )) {
                notifyListeners();
              }
              break;
            // File packets are not ACKed (the sender never waits for one).
            case 'file_meta':
              _handleFileMeta(inner, senderIp);
              break;
            case 'file_chunk':
              _handleFileChunk(inner, senderIp);
              break;
            // System info: only between room members (key required).
            case 'req_info':
              _sendSystemInfo(socket);
              break;
            case 'info_res':
              _handleSystemInfoResponse(inner['data'], senderIp);
              break;
            case null:
              _handleDecryptedMessage(inner, senderIp);
              final msgId = inner['id'];
              if (msgId is String) {
                unawaited(
                  _sendPacket(
                      socket,
                      {
                        'type': 'ack',
                        'id': msgId,
                      },
                      encrypt: false),
                );
              }
              break;
          }
          break;
        case 'ack':
          if (kDebugMode) {
            debugPrint('[GhostLink] ACK received for msg ${data['id']}');
          }
          break;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[GhostLink] Packet error: $e');
    }
  }

  void _sendSystemInfo(Socket socket) {
    final info = {
      'os': Platform.operatingSystem,
      'version': Platform.operatingSystemVersion,
      'cpuCount': Platform.numberOfProcessors,
      'mem': 'Local device stats', // Placeholder for more advanced metrics
      'ts': DateTime.now().millisecondsSinceEpoch,
    };
    _sendPacket(socket, {'type': 'info_res', 'data': info});
  }

  void _handleSystemInfoResponse(dynamic data, String senderIp) {
    // Notify UI with system info
    if (kDebugMode) debugPrint('[GhostLink] System info from $senderIp: $data');
  }

  void _handleFileMeta(Map<String, dynamic> data, String senderIp) {
    final msgId = data['id'];
    final size = data['size'];
    final fileName = data['name'];
    if (msgId is! String || msgId.isEmpty || msgId.length > _maxIdLength) {
      return;
    }
    if (size is! int || size < 0 || size > maxGhostFileBytes) return;
    if (fileName is! String) return;
    // A known id is never reset (replayed or duplicated meta).
    if (_incomingFiles.containsKey(msgId) ||
        getConversation(senderIp).any((m) => m.id == msgId)) {
      return;
    }
    if (_incomingFiles.length >= _maxConcurrentTransfers) return;
    // One sender cannot take every slot nor the whole memory quota.
    if (_incomingFiles.values.where((f) => f.senderIp == senderIp).length >=
        _maxTransfersPerSender) {
      return;
    }
    final name = ghostLinkCleanText(fileName, _maxFileNameLength);
    if (name.isEmpty) return;
    final conv = _roomFor(senderIp, size);
    if (conv == null) return;

    final fromId = data['fromId'];
    _incomingFiles[msgId] = _IncomingFile(senderIp, size);
    _fileProgress[msgId] = 0.0;

    conv.add(
      GhostMessage(
        id: msgId,
        fromId: fromId is String ? fromId : '',
        fromName: _displayName(fromId, data['fromName']),
        peerIp: senderIp,
        text:
            'Fichier entrant : $name (${(size / 1024).toStringAsFixed(1)} KB)',
        timestamp: DateTime.now(),
        isOwn: false,
        fileName: name,
      ),
    );
    notifyListeners();
  }

  void _handleFileChunk(Map<String, dynamic> data, String senderIp) {
    final msgId = data['id'];
    final chunkB64 = data['data'];
    final isDone = data['done'] == true;
    if (msgId is! String || chunkB64 is! String) return;

    final transfer = _incomingFiles[msgId];
    // Chunks only count from the address that announced the transfer.
    if (transfer == null || transfer.senderIp != senderIp) return;

    final bytes = base64Decode(chunkB64);
    if (transfer.bytes.length + bytes.length > transfer.expected) {
      _dropTransfer(msgId, senderIp); // more data than announced
      return;
    }
    transfer.bytes.add(bytes);
    transfer.lastActivity = DateTime.now();

    final expected = transfer.expected == 0 ? 1 : transfer.expected;
    _fileProgress[msgId] = transfer.bytes.length / expected;
    notifyListeners();

    if (isDone || transfer.bytes.length >= transfer.expected) {
      if (kDebugMode) debugPrint('[GhostLink] File transfer complete: $msgId');

      // Trouver le message et lui attacher les bytes
      final conv = _conversations[senderIp];
      if (conv != null) {
        final index = conv.indexWhere((m) => m.id == msgId);
        if (index != -1) {
          final oldMsg = conv[index];
          conv[index] = GhostMessage(
            id: oldMsg.id,
            fromId: oldMsg.fromId,
            fromName: oldMsg.fromName,
            peerIp: oldMsg.peerIp,
            text: 'Fichier reçu : ${oldMsg.fileName}',
            timestamp: oldMsg.timestamp,
            isOwn: oldMsg.isOwn,
            fileName: oldMsg.fileName,
            fileData: transfer.bytes.takeBytes(),
          );
        }
      }

      _incomingFiles.remove(msgId);
      notifyListeners();
    }
  }

  /// Abandons an incoming transfer and removes its pending entry.
  void _dropTransfer(String msgId, String senderIp) {
    _incomingFiles.remove(msgId);
    _fileProgress.remove(msgId);
    _conversations[senderIp]?.removeWhere(
      (m) => m.id == msgId && !m.isOwn && m.fileData == null,
    );
    notifyListeners();
  }

  /// Drops transfers that stopped sending data.
  void _cleanupTransfers() {
    final now = DateTime.now();
    final stale = _incomingFiles.entries
        .where(
          (e) =>
              now.difference(e.value.lastActivity) > _transferIdleTimeout ||
              now.difference(e.value.startedAt) > _transferMaxDuration,
        )
        .toList();
    for (final e in stale) {
      _dropTransfer(e.key, e.value.senderIp);
    }
  }

  /// Name shown for a sender: the one registered for its verified id when we
  /// have it, otherwise the one it announced, cleaned and bounded. It is a
  /// label chosen by the peer, never an identity (the fingerprint is).
  String _displayName(Object? fromId, Object? claimed) {
    final known = fromId is String ? _peers[fromId] : null;
    if (known != null) return known.name;
    final clean =
        claimed is String ? ghostLinkCleanText(claimed, _maxNameLength) : '';
    return clean.isEmpty ? 'Inconnu' : clean;
  }

  void _handleDecryptedMessage(Map<String, dynamic> data, String senderIp) {
    try {
      final fileName = data['fileName'];
      final msg = GhostMessage(
        id: data['id'] as String,
        fromId: data['fromId'] as String,
        fromName: _displayName(data['fromId'], data['fromName']),
        peerIp: senderIp,
        text: data['text'] as String,
        timestamp: DateTime.fromMillisecondsSinceEpoch(data['ts'] as int),
        isOwn: false,
        expiry: data.containsKey('expiry')
            ? DateTime.fromMillisecondsSinceEpoch(data['expiry'] as int)
            : null,
        fileName: fileName is String
            ? ghostLinkCleanText(fileName, _maxFileNameLength)
            : null,
      );
      // Éviter les doublons
      if (msg.id.length > _maxIdLength) return;
      if (!getConversation(senderIp).any((m) => m.id == msg.id)) {
        final conv = _roomFor(senderIp, _heldBytes([msg]));
        if (conv == null) return;
        conv.add(msg);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _sendPacket(
    Socket socket,
    Map<String, dynamic> packet, {
    bool encrypt = true,
  }) async {
    // Never write on a socket the policy no longer allows.
    final InternetAddress remote;
    try {
      remote = socket.remoteAddress;
    } catch (_) {
      return; // closed socket
    }
    if (!(await NetworkPolicy.checkPeer(remote)).allowed) {
      socket.destroy();
      return;
    }
    if (encrypt) {
      final codec = _codec;
      final conn = _conns[socket];
      if (codec == null || conn == null) return;
      final String nonce;
      try {
        nonce = await conn.peerNonce.future.timeout(_challengeWait);
      } catch (_) {
        socket.destroy(); // the peer never sent its challenge
        return;
      }
      socket.write('${(await codec.seal(packet, channel: nonce)).wire}\n');
    } else {
      socket.write('${jsonEncode(packet)}\n');
    }
  }

  Future<bool> sendMessage(
    GhostPeer peer,
    String text, {
    Duration? expiry,
  }) async {
    try {
      final addrs = await _allowedAddress(peer.ip);
      if (addrs == null) return false;
      Socket? socket = _activeSockets[peer.ip];
      if (socket == null) {
        socket = await NetworkPolicy.connect(
          addrs,
          _tcpPort,
          timeout: const Duration(seconds: 4),
        );
        _setupSocket(socket, peer.ip, outbound: true);
        await _sendHandshake(socket);
        await Future.delayed(const Duration(milliseconds: 200));
      }

      // ID cryptographiquement aléatoire — évite l'énumération et les replays.
      final rand = Random.secure();
      final msgId = List.generate(
        16,
        (_) => rand.nextInt(256),
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final packet = {
        'id': msgId,
        'fromId': _localId,
        'fromName': _localName,
        'text': text,
        'ts': DateTime.now().millisecondsSinceEpoch,
        if (expiry != null)
          'expiry': DateTime.now().add(expiry).millisecondsSinceEpoch,
      };

      await _sendPacket(socket, packet);

      final msg = GhostMessage(
        id: msgId,
        fromId: _localId,
        fromName: _localName,
        peerIp: peer.ip,
        text: text,
        timestamp: DateTime.now(),
        isOwn: true,
        expiry: expiry != null ? DateTime.now().add(expiry) : null,
      );
      _conversations.putIfAbsent(peer.ip, () => []).add(msg);
      notifyListeners();
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[GhostLink] Send failed: $e');
      return false;
    }
  }

  Future<void> requestRemoteInfo(GhostPeer peer) async {
    final socket = _activeSockets[peer.ip];
    if (socket != null) {
      await _sendPacket(socket, {'type': 'req_info'});
    }
  }

  Future<void> sendFile(GhostPeer peer) async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    if (file.bytes == null) return;

    final socket = _activeSockets[peer.ip];
    if (socket == null) return;

    final rand2 = Random.secure();
    final msgId = List.generate(
      16,
      (_) => rand2.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    final fileBytes = file.bytes!;
    final fileSize = fileBytes.length;
    // The receiver refuses larger files (GHSA-gr75-ggjr-v7rj).
    if (fileSize > maxGhostFileBytes) return;

    // Ajouter le message en local
    _conversations.putIfAbsent(peer.ip, () => []).add(
          GhostMessage(
            id: msgId,
            fromId: _localId,
            fromName: _localName,
            peerIp: peer.ip,
            text: 'Envoi du fichier : ${file.name}',
            timestamp: DateTime.now(),
            isOwn: true,
            fileName: file.name,
            fileData: fileBytes,
          ),
        );

    _fileProgress[msgId] = 0.0;
    notifyListeners();

    // 1. Send metadata
    await _sendPacket(socket, {
      'type': 'file_meta',
      'id': msgId,
      'name': file.name,
      'size': fileSize,
      'fromId': _localId,
      'fromName': _localName,
    });

    // 2. Send in chunks (64 KB)
    const chunkSize = 64 * 1024;
    int offset = 0;

    while (offset < fileSize) {
      final end =
          (offset + chunkSize < fileSize) ? offset + chunkSize : fileSize;
      final chunk = fileBytes.sublist(offset, end);
      final isDone = end >= fileSize;

      await _sendPacket(socket, {
        'type': 'file_chunk',
        'id': msgId,
        'data': base64Encode(chunk),
        'done': isDone,
      });

      offset = end;
      _fileProgress[msgId] = offset / fileSize;
      notifyListeners();

      // Pause to avoid flooding the socket/UI
      await Future.delayed(const Duration(milliseconds: 50));
    }
  }
}

/// State of one file being received (GHSA-gr75-ggjr-v7rj limits).
class _IncomingFile {
  _IncomingFile(this.senderIp, this.expected);

  final String senderIp;
  final int expected;
  final BytesBuilder bytes = BytesBuilder(copy: false);
  final DateTime startedAt = DateTime.now();
  DateTime lastActivity = DateTime.now();
}

/// State of one TCP connection. [ownNonce] is the channel nonce we issued:
/// every sealed packet received here must be signed over it.
class _Conn {
  _Conn(this.ip);

  final String ip;
  final String ownNonce = ghostLinkRandomHex(16);
  final Completer<String> peerNonce = Completer<String>();
  final DateTime opened = DateTime.now();
  DateTime lastActivity = DateTime.now();
  bool authed = false;
  bool handshakeSent = false;
  String? peerId;
}

/// Verified id last seen at an address.
class _Binding {
  _Binding(this.id, this.lastSeen);
  final String id;
  DateTime lastSeen;
}
