// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// ============================================================
// GhostLink — Découverte LAN + messagerie chiffrée pair-à-pair
// Découverte : broadcast UDP port 54321
// Messages   : TCP socket     port 54322
// Protocole v4 (ghost_link_protocol.dart) : AES-256-GCM (clé PBKDF2 → HKDF,
// AAD liée à la salle), identité Ed25519 par appareil, paquets signés liés à
// la connexion (nonce `hello`) et au destinataire, anti-rejeu par
// horodatage + identifiants vus, annonces UDP authentifiées (HMAC).
// ============================================================
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart' show SecretKey;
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
const int _maxConcurrentTransfers = 4;
const int _maxTransfersPerSender = 2;
const Duration _transferIdleTimeout = Duration(seconds: 60);
// After this grace period a transfer must average at least the minimal rate.
const Duration _transferGrace = Duration(seconds: 30);
const int _minTransferBytesPerSecond = 8 * 1024;
const int _maxPeers = 64;
const int _maxConnections = 32;
const int _maxNameLength = 64;
const int _maxFileNameLength = 128;
const int _maxIdLength = 80;

// A connection that has not completed the v4 handshake by then is closed.
const Duration _authTimeout = Duration(seconds: 5);

// Rate-limiting UDP discovery : max annonces invalides par IP sur 10 s.
const int _maxUdpFailuresPerWindow = 15;
const Duration _udpRateLimitWindow = Duration(seconds: 10);

// Control characters and bidirectional formatting marks (they can disguise a
// name, e.g. U+202E reverses the text that follows).
final RegExp _unsafeNameChars = RegExp(
    '[\u0000-\u001F\u007F-\u009F\u200E\u200F\u202A-\u202E\u2066-\u2069]');

/// [value] without control or bidi formatting characters, cut to [maxLength]
/// UTF-16 units; [fallback] when nothing is left.
@visibleForTesting
String ghostCleanName(Object? value, int maxLength, String fallback) {
  if (value is! String) return fallback;
  var name = value.replaceAll(_unsafeNameChars, '').trim();
  if (name.length > maxLength) name = name.substring(0, maxLength);
  return name.isEmpty ? fallback : name;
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

  /// This name was first seen with another fingerprint (possible impostor).
  final bool fingerprintChanged;

  GhostPeer({
    required this.id,
    required this.name,
    required this.ip,
    required this.lastSeen,
    this.isManual = false,
    this.isPinned = false,
    this.protocolVersion = 1,
    this.fingerprintChanged = false,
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
    for (final ip in _connections.keys.toList()) {
      if ((await _allowedAddress(ip)) == null) {
        await _connections.remove(ip)?.socket.close();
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

  /// Name to show for a received message: the name the verified sender gave
  /// in its handshake (or first seen with its fingerprint), never the
  /// `fromName` of the message itself.
  String senderName(GhostMessage m) {
    final peer = _peers[m.fromId];
    if (peer != null) return peer.name;
    for (final e in _knownNames.entries) {
      if (e.value == m.fromId) return e.key;
    }
    final short = ghostShortFingerprint(m.fromId);
    return short.isEmpty ? m.fromName : short;
  }

  // Address of a peer that still speaks protocol v3 (shown to the user).
  String? _legacyPeerIp;
  String? get legacyPeerIp => _legacyPeerIp;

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
  final Map<String, _Conn> _connections = {};
  Timer? _announceTimer;
  Timer? _cleanupTimer;

  /// Mémoire gardée pour les messages reçus : par conversation (les plus
  /// anciens partent), et au total (les nouveaux sont refusés).
  static const int maxConversationMessages = 500;
  static const int maxConversationBytes = 40 * 1024 * 1024;
  static const int maxHeldBytes = 100 * 1024 * 1024;
  static const int maxConversations = 128;

  @visibleForTesting
  static int heldBytes(Iterable<GhostMessage> l) => l.fold(
      0,
      (n, m) =>
          n +
          (m.text.length + m.fromName.length + (m.fileName?.length ?? 0)) * 2 +
          (m.fileData?.length ?? 0));

  /// Conversation où ranger [size] octets reçus de [ip], ou null si pleine.
  List<GhostMessage>? _roomFor(String ip, int size) {
    if (!_conversations.containsKey(ip) &&
        _conversations.length >= maxConversations) {
      return null;
    }
    final conv = _conversations.putIfAbsent(ip, () => []);
    var held = heldBytes(conv);
    while (conv.isNotEmpty &&
        (conv.length >= maxConversationMessages ||
            held + size > maxConversationBytes)) {
      final old = conv.removeAt(0);
      held -= heldBytes([old]);
      _incomingFiles.remove(old.id);
      _fileProgress.remove(old.id);
    }
    final pending = _incomingFiles.values.fold(0, (n, f) => n + f.expected);
    final total =
        _conversations.values.fold(0, (n, c) => n + heldBytes(c)) + pending;
    return total + size > maxHeldBytes ? null : conv;
  }

  final GhostUdpLimiter _udpLimiter = GhostUdpLimiter();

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
      _announceTimer =
          Timer.periodic(_announceInterval, (_) => unawaited(_announce()));
      _cleanupTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
        // Fallback for _enforcePolicy: the settings may change without a signal.
        if (!(await NetworkPolicy.check(NetKind.local)).allowed) {
          await stop();
          return;
        }
        _cleanupPeers();
        _cleanupMessages();
        _cleanupTransfers();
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
    for (final c in _connections.values) {
      await c.socket.close();
    }
    _connections.clear();
    _incomingFiles.clear();
    _peers.removeWhere((key, value) => !value.isPinned); // Keep pinned peers
    _running = false;
    notifyListeners();
  }

  // ─── Persistence ──────────────────────────────────────────────
  static const String _prefKey = 'ghost_link_pinned_peers';
  // Trust on first use: name -> fingerprint first seen with that name.
  static const String _knownNamesKey = 'ghost_link_known_names_v1';
  static const int _maxKnownNames = 256;
  final Map<String, String> _knownNames = {};

  Future<void> _saveKnownNames() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_knownNamesKey, jsonEncode(_knownNames));
  }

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
    try {
      final known = jsonDecode(prefs.getString(_knownNamesKey) ?? '{}');
      _knownNames.addAll(Map<String, String>.from(known as Map));
    } catch (_) {
      // Corrupted value: start a new list.
    }
    notifyListeners();
  }

  // ─── Security ───────────────────────────────────────────────
  // La clé AES-256 est dérivée du mot de passe de la salle via PBKDF2-HMAC-SHA256.
  // Par défaut : salle privée à mot de passe aléatoire propre à l'appareil
  // (généré au premier lancement). Pour communiquer, les appareils doivent
  // partager le même mot de passe (QR ou copier-coller).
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
    // PBKDF2 takes about a second: run it off the UI thread.
    final keys = await GhostRoomKeys.fromMasterKey(
        SecretKey(await compute(ghostLinkMasterKeyBytes, password)));
    // A newer password was set while deriving: keep its keys.
    if (_roomPassword != password) return;
    _keys = keys;
    _codec = GhostLinkCodec(keys: keys, identity: _identity!);
    _announceCodec = GhostAnnounceCodec(keys: keys);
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
    stored ??=
        await _migratePlaintext(_kDeviceSeedFallbackPrefKey, _kDeviceSeedKey);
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
  /// Un mot de passe trop faible ([ghostLinkPasswordProblem]) est refusé.
  Future<void> setRoomPassword(String password) async {
    final p =
        password.trim().isEmpty ? _generateSecureId('room') : password.trim();
    final problem = ghostLinkPasswordProblem(p);
    if (problem != null) throw ArgumentError(problem);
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
    // Rate-limiting : seules les annonces invalides comptent, et l'adresse
    // d'un pair authentifié n'est jamais bloquée (l'IP source s'usurpe : des
    // paquets forgés ne doivent pas faire ignorer ses vraies annonces).
    final known = _peers.values.any((p) => p.ip == sourceIp && p.isOnline);
    if (!known && _udpLimiter.blocked(sourceIp)) return;

    unawaited(_handleAnnounce(dg.data, sourceIp));
  }

  Future<void> _handleAnnounce(List<int> bytes, String sourceIp) async {
    final codec = _announceCodec;
    if (codec == null) return;
    try {
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      // Other room, legacy, forged, stale or replayed announces: null.
      final announce = await codec.verify(data);
      if (announce == null) {
        _udpLimiter.fail(sourceIp);
        return;
      }
      // The address is the datagram's source, never a field of the payload.
      if (_registerNetworkPeer(
        announce.id,
        announce.name,
        sourceIp,
        version: ghostLinkProtocolVersion,
      )) {
        notifyListeners();
      }
    } catch (_) {
      _udpLimiter.fail(sourceIp);
    }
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
      // Pinning a peer trusts its fingerprint for its name.
      if (!p.isPinned && !p.isManual) {
        _knownNames[p.name] = p.id;
        await _saveKnownNames();
      }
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
      final socket = await NetworkPolicy.connect(addrs, _tcpPort,
          timeout: const Duration(seconds: 2));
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
  bool _registerNetworkPeer(String? id, String? name, String ip,
      {int version = 1}) {
    if (id == null || id.isEmpty || id.length > _maxIdLength) return false;
    if (id == _localId || id.startsWith('manual_')) return false;
    final existing = _peers[id];
    if (existing != null) {
      if (existing.ip == ip) existing.lastSeen = DateTime.now();
      return false;
    }
    if (_peers.length >= _maxPeers) return false;
    final display = ghostCleanName(name, _maxNameLength, 'Inconnu');
    final known = _knownNames[display];
    if (known == null && _knownNames.length < _maxKnownNames) {
      _knownNames[display] = id;
      unawaited(_saveKnownNames());
    }
    _peers[id] = GhostPeer(
      id: id,
      name: display,
      ip: ip,
      lastSeen: DateTime.now(),
      protocolVersion: version,
      fingerprintChanged: known != null && known != id,
    );
    return true;
  }

  Future<void> _onNewTcpConnection(Socket socket) async {
    // Ghost Link is a local-network service: Internet addresses are refused.
    if (NetworkPolicy.kindForAddress(socket.remoteAddress) != NetKind.local ||
        !(await NetworkPolicy.checkPeer(socket.remoteAddress)).allowed) {
      socket.destroy();
      return;
    }
    final remoteIp = socket.remoteAddress.address;
    if (_connections.length >= _maxConnections &&
        !_connections.containsKey(remoteIp)) {
      socket.destroy();
      return;
    }
    // The client speaks first: our handshake only answers a valid one.
    _setupSocket(socket, remoteIp, incoming: true);
  }

  _Conn _setupSocket(Socket socket, String remoteIp,
      {required bool incoming, String? expectedId}) {
    final conn = _Conn(socket, incoming, expectedId);
    // One connection per address: close the one it replaces.
    final previous = _connections[remoteIp];
    if (previous != null) previous.socket.destroy();
    _connections[remoteIp] = conn;
    // Write errors (peer reset) must not surface as unhandled errors.
    unawaited(socket.done.then((_) {}, onError: (_) {}));
    Timer(_authTimeout, () {
      if (!conn.ready.isCompleted) socket.destroy();
    });
    unawaited(_sendPacket(
        conn, {'type': 'hello', 'v': ghostLinkProtocolVersion, 'n': conn.nonce},
        encrypt: false));
    // Bytes since the last newline: a peer must not make us buffer an
    // unbounded line (the largest normal one is a 64 KB file chunk, encrypted
    // and base64-encoded, i.e. ~120 KB). Checked per read, so the
    // cap is about 1 MiB.
    var lineBytes = 0;
    socket
        .cast<List<int>>()
        .map((bytes) {
          final nl = bytes.lastIndexOf(0x0A);
          lineBytes =
              nl == -1 ? lineBytes + bytes.length : bytes.length - nl - 1;
          if (lineBytes <= _maxLineBytes) return bytes;
          socket.destroy();
          return const <int>[];
        })
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        // asyncMap handles one line at a time, in order.
        .asyncMap((line) => _handleIncomingPacket(line, remoteIp, conn))
        .listen(
          null,
          onDone: () {
            if (identical(_connections[remoteIp], conn)) {
              _connections.remove(remoteIp);
            }
          },
          onError: (_) {
            // Socket error or invalid UTF-8: drop the connection.
            if (identical(_connections[remoteIp], conn)) {
              _connections.remove(remoteIp);
            }
            socket.destroy();
          },
          cancelOnError: false,
        );
    return conn;
  }

  /// Sealed like every other packet: only room members can register.
  Future<void> _sendHandshake(_Conn conn) =>
      _sendPacket(conn, {'type': 'handshake', 'name': _localName});

  /// A verified handshake authenticates the peer of [conn] (once).
  Future<void> _onHandshake(
      _Conn conn, GhostOpened opened, Object? name, String senderIp) async {
    if (conn.ready.isCompleted) return;
    final expected = conn.peerId;
    // The server's answer always names us; a client dialled for a known id
    // must find that id.
    if ((expected != null && expected != opened.senderId) ||
        (!conn.incoming && opened.recipient != _localId)) {
      conn.socket.destroy();
      return;
    }
    conn.peerId = opened.senderId;
    conn.ready.complete();
    if (_registerNetworkPeer(
        opened.senderId, name is String ? name : null, senderIp,
        version: ghostLinkProtocolVersion)) {
      notifyListeners();
    }
    if (conn.incoming) await _sendHandshake(conn);
  }

  Future<void> _handleIncomingPacket(
      String raw, String senderIp, _Conn conn) async {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      switch (data['type']) {
        case 'hello':
          final nonce = data['n'];
          if (conn.peerNonce != null ||
              data['v'] != ghostLinkProtocolVersion ||
              !ghostLinkIsNonce(nonce)) {
            break;
          }
          conn.peerNonce = nonce as String;
          // The client sends its handshake once it has the server's nonce.
          if (!conn.incoming) await _sendHandshake(conn);
          break;
        case 'secure_msg':
          final codec = _codec;
          if (codec == null) break;
          final v = data['v'];
          if (v is int && v < ghostLinkProtocolVersion) {
            if (_legacyPeerIp != senderIp) {
              _legacyPeerIp = senderIp;
              notifyListeners();
            }
            break;
          }
          // Decrypts, checks the sender signature, the room, that it was
          // signed for this connection and this device, and replays.
          final result = await codec.open(data, chal: conn.nonce);
          final opened = result.message;
          if (opened == null) {
            if (kDebugMode) {
              debugPrint('[GhostLink] Packet rejected: ${result.rejection}');
            }
            break;
          }
          // The sender id comes from the verified key, never from the body.
          final inner = {
            ...opened.body,
            'fromId': opened.senderId,
            'ts': opened.timestampMs,
          };
          if (inner['type'] == 'handshake') {
            await _onHandshake(conn, opened, inner['name'], senderIp);
            break;
          }
          // Nothing else before the handshake, and only from that peer.
          if (!conn.ready.isCompleted ||
              opened.senderId != conn.peerId ||
              opened.recipient != _localId) {
            break;
          }
          switch (inner['type']) {
            // File packets are not ACKed (the sender never waits for one).
            case 'file_meta':
              _handleFileMeta(inner, senderIp);
              break;
            case 'file_chunk':
              _handleFileChunk(inner, senderIp);
              break;
            case null:
              _handleDecryptedMessage(inner, senderIp);
              final msgId = inner['id'];
              if (msgId is String) {
                unawaited(_sendPacket(conn, {'type': 'ack', 'id': msgId}));
              }
              break;
          }
          break;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[GhostLink] Packet error: $e');
    }
  }

  void _handleFileMeta(Map<String, dynamic> data, String senderIp) {
    final msgId = data['id'];
    final size = data['size'];
    final fileName = data['name'];
    if (msgId is! String || msgId.isEmpty || msgId.length > _maxIdLength) {
      return;
    }
    if (size is! int || size < 0 || size > maxGhostFileBytes) return;
    if (fileName is! String || fileName.isEmpty) return;
    // A known id is never reset (replayed or duplicated meta).
    if (_incomingFiles.containsKey(msgId) ||
        getConversation(senderIp).any((m) => m.id == msgId)) {
      return;
    }
    if (_incomingFiles.length >= _maxConcurrentTransfers ||
        _incomingFiles.values.where((f) => f.senderIp == senderIp).length >=
            _maxTransfersPerSender) {
      return;
    }
    final name = ghostCleanName(fileName, _maxFileNameLength, 'fichier');
    final fromName = ghostCleanName(data['fromName'], _maxNameLength, '');
    final text =
        'Fichier entrant : $name (${(size / 1024).toStringAsFixed(1)} KB)';
    final conv = _roomFor(
        senderIp, size + (text.length + fromName.length + name.length) * 2);
    if (conv == null) return;

    final fromId = data['fromId'];
    _incomingFiles[msgId] = _IncomingFile(senderIp, size);
    _fileProgress[msgId] = 0.0;

    conv.add(GhostMessage(
      id: msgId,
      fromId: fromId is String ? fromId : '',
      fromName: fromName,
      peerIp: senderIp,
      text: text,
      timestamp: DateTime.now(),
      isOwn: false,
      fileName: name,
    ));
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
    _conversations[senderIp]
        ?.removeWhere((m) => m.id == msgId && !m.isOwn && m.fileData == null);
    notifyListeners();
  }

  /// Drops transfers that stopped sending data or send it too slowly.
  void _cleanupTransfers() {
    final now = DateTime.now();
    final stale = _incomingFiles.entries.where((e) {
      final f = e.value;
      final elapsed = now.difference(f.started);
      return now.difference(f.lastActivity) > _transferIdleTimeout ||
          (elapsed > _transferGrace &&
              f.bytes.length < elapsed.inSeconds * _minTransferBytesPerSecond);
    }).toList();
    for (final e in stale) {
      _dropTransfer(e.key, e.value.senderIp);
    }
  }

  void _handleDecryptedMessage(Map<String, dynamic> data, String senderIp) {
    try {
      final fileName = data['fileName'];
      final msg = GhostMessage(
        id: data['id'] as String,
        fromId: data['fromId'] as String,
        fromName: ghostCleanName(data['fromName'], _maxNameLength, ''),
        peerIp: senderIp,
        text: data['text'] as String,
        timestamp: DateTime.fromMillisecondsSinceEpoch(data['ts'] as int),
        isOwn: false,
        expiry: data.containsKey('expiry')
            ? DateTime.fromMillisecondsSinceEpoch(data['expiry'] as int)
            : null,
        fileName: fileName == null
            ? null
            : ghostCleanName(fileName, _maxFileNameLength, 'fichier'),
      );
      // Éviter les doublons
      if (msg.id.length > _maxIdLength) return;
      if (!getConversation(senderIp).any((m) => m.id == msg.id)) {
        final conv = _roomFor(senderIp, heldBytes([msg]));
        if (conv == null) return;
        conv.add(msg);
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Writes [packet] on [conn]; sealed packets are signed for the peer's
  /// hello nonce and (once known) its device id.
  Future<void> _sendPacket(_Conn conn, Map<String, dynamic> packet,
      {bool encrypt = true}) async {
    final socket = conn.socket;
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
      final chal = conn.peerNonce;
      if (codec == null || chal == null) return;
      final sealed =
          await codec.seal(packet, chal: chal, to: conn.peerId ?? '');
      socket.write('${sealed.wire}\n');
    } else {
      socket.write('${jsonEncode(packet)}\n');
    }
  }

  Future<bool> sendMessage(GhostPeer peer, String text,
      {Duration? expiry}) async {
    try {
      final addrs = await _allowedAddress(peer.ip);
      if (addrs == null) return false;
      final expectedId = peer.id.startsWith('ghost_') ? peer.id : null;
      var conn = _connections[peer.ip];
      if (conn == null) {
        final socket = await NetworkPolicy.connect(addrs, _tcpPort,
            timeout: const Duration(seconds: 4));
        conn = _setupSocket(socket, peer.ip,
            incoming: false, expectedId: expectedId);
      }
      await conn.ready.future.timeout(const Duration(seconds: 4));
      // Never send to another identity than the chosen peer.
      if (expectedId != null && conn.peerId != expectedId) return false;

      // ID cryptographiquement aléatoire — évite l'énumération et les replays.
      final rand = Random.secure();
      final msgId = List.generate(16, (_) => rand.nextInt(256))
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final packet = {
        'id': msgId,
        'fromId': _localId,
        'fromName': _localName,
        'text': text,
        'ts': DateTime.now().millisecondsSinceEpoch,
        if (expiry != null)
          'expiry': DateTime.now().add(expiry).millisecondsSinceEpoch,
      };

      await _sendPacket(conn, packet);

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

  Future<void> sendFile(GhostPeer peer) async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    if (file.bytes == null) return;

    final conn = _connections[peer.ip];
    if (conn == null ||
        !conn.ready.isCompleted ||
        (peer.id.startsWith('ghost_') && conn.peerId != peer.id)) {
      return;
    }

    final rand2 = Random.secure();
    final msgId = List.generate(16, (_) => rand2.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    final fileBytes = file.bytes!;
    final fileSize = fileBytes.length;
    // The receiver refuses larger files (GHSA-gr75-ggjr-v7rj).
    if (fileSize > maxGhostFileBytes) return;

    // Ajouter le message en local
    _conversations.putIfAbsent(peer.ip, () => []).add(GhostMessage(
          id: msgId,
          fromId: _localId,
          fromName: _localName,
          peerIp: peer.ip,
          text: 'Envoi du fichier : ${file.name}',
          timestamp: DateTime.now(),
          isOwn: true,
          fileName: file.name,
          fileData: fileBytes,
        ));

    _fileProgress[msgId] = 0.0;
    notifyListeners();

    // 1. Send metadata
    await _sendPacket(conn, {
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

      await _sendPacket(conn, {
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
  final DateTime started = DateTime.now();
  DateTime lastActivity = DateTime.now();
}

/// One TCP connection and its v4 handshake state.
class _Conn {
  _Conn(this.socket, this.incoming, this.peerId);

  final Socket socket;

  /// Accepted by our server (the peer sends its handshake first).
  final bool incoming;

  /// Nonce of our hello: the peer signs it (`chal`) in every packet.
  final String nonce = ghostLinkRandomHex(16);

  /// Nonce of the peer's hello, signed in every packet we send.
  String? peerNonce;

  /// Expected id (outgoing to a known peer), then the verified one.
  String? peerId;

  /// Completed once the peer's handshake is verified on this connection.
  final Completer<void> ready = Completer<void>();
}

/// Counts the announces that fail verification, per source IP. Valid ones
/// never count: the source IP can be spoofed, so forged packets must not use
/// up a real peer's quota.
@visibleForTesting
class GhostUdpLimiter {
  GhostUdpLimiter({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  static const int _maxSources = 1024;
  final Map<String, List<DateTime>> _failures = {};

  void _purge(List<DateTime> log, DateTime now) =>
      log.removeWhere((t) => now.difference(t) > _udpRateLimitWindow);

  /// True when [ip] sent too many invalid announces in the window.
  bool blocked(String ip) {
    final now = _now();
    final log = _failures[ip];
    if (log == null) return false;
    _purge(log, now);
    return log.length >= _maxUdpFailuresPerWindow;
  }

  /// Records an announce from [ip] that failed verification.
  void fail(String ip) {
    final now = _now();
    if (!_failures.containsKey(ip) && _failures.length >= _maxSources) {
      _failures.removeWhere((_, l) {
        _purge(l, now);
        return l.isEmpty;
      });
      if (_failures.length >= _maxSources) return;
    }
    final log = _failures.putIfAbsent(ip, () => []);
    _purge(log, now);
    log.add(now);
  }
}
