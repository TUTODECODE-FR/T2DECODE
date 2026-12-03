// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// One network policy for every path that opens a socket or sends a request.
//
// Policy table (setting x kind):
//
//                      internet   local
//   no setting         allow      allow
//   Offline mode       deny       allow
//   Zero Network       deny       deny
//
// - `internet`: any destination that is not loopback / private / link-local
//   (GitHub, NetKit probes and DNS lookups, Phantom proxy).
// - `local`: loopback and local-network destinations (Ollama on localhost or
//   LAN/VPN, Ghost Link, education server and client, NetKit to private IPs).
//   "local" is a local address class, not a physical location: VPN overlays
//   (100.64.0.0/10, RFC 1918 ranges reached through a VPN) count as local.
//
// Remote content (images in course markdown) is never loaded at all, so it
// has no kind; see `lib/widgets/blocked_markdown_image.dart`.
//
// New code that opens a socket or sends a request must call this policy;
// `test/unit/egress_guard_test.dart` fails on network calls it does not gate.
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:tutodecode/core/services/storage_service.dart';

enum NetKind { internet, local }

class NetDecision {
  const NetDecision.allow()
      : allowed = true,
        message = '';
  const NetDecision.deny(this.message) : allowed = false;

  final bool allowed;

  /// User-facing refusal message (empty when allowed).
  final String message;
}

/// Thrown by [NetworkPolicy.ensure] when a network path is refused.
class NetworkBlockedException implements Exception {
  const NetworkBlockedException(this.decision);
  final NetDecision decision;

  @override
  String toString() => decision.message;
}

class NetworkPolicy {
  /// Pure decision from the two settings.
  static NetDecision decide(
    NetKind kind, {
    required bool zeroNetwork,
    required bool offline,
  }) {
    if (zeroNetwork) {
      return const NetDecision.deny('Réseau désactivé (mode zéro réseau)');
    }
    if (offline && kind == NetKind.internet) {
      return const NetDecision.deny('Mode hors-ligne activé');
    }
    return const NetDecision.allow();
  }

  /// Decision from the persisted settings (for code without a BuildContext).
  static Future<NetDecision> check(NetKind kind) async {
    final storage = StorageService();
    return decide(
      kind,
      zeroNetwork: await storage.getZeroNetworkMode(),
      offline: await storage.getOfflineMode(),
    );
  }

  /// Throws [NetworkBlockedException] when [kind] is refused.
  static Future<void> ensure(NetKind kind) async {
    final d = await check(kind);
    if (!d.allowed) throw NetworkBlockedException(d);
  }

  /// Decision for the other side of a connection (an incoming client or an
  /// open socket). An unknown address is judged as `internet`.
  static Future<NetDecision> checkPeer(InternetAddress? remote) =>
      check(remote == null ? NetKind.internet : kindForAddress(remote));

  /// Bumped after a network setting has been saved, so that running services
  /// can apply it at once instead of waiting for their next check.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static void notifyChanged() => changes.value++;

  /// Removes brackets, a trailing dot and surrounding spaces from a host, and
  /// unescapes the zone id of an IPv6 address taken from a URI
  /// (`fe80::1%25eth0` -> `fe80::1%eth0`).
  static String _normalizeHost(String host) {
    var h = host.trim().toLowerCase();
    if (h.startsWith('[') && h.endsWith(']')) {
      h = h.substring(1, h.length - 1);
    }
    if (h.contains(':')) h = h.replaceFirst('%25', '%');
    if (h.endsWith('.')) h = h.substring(0, h.length - 1);
    return h;
  }

  /// Parses an address literal (IPv4, IPv6, optionally with a zone id), or
  /// returns null when [host] is a name or an unusual spelling.
  static InternetAddress? _literal(String host) {
    final h = _normalizeHost(host);
    return InternetAddress.tryParse(h) ??
        InternetAddress.tryParse(h.split('%').first);
  }

  /// Kind of a host typed by the user. Only address literals can be judged
  /// without a lookup: any name (including `localhost` and `*.local`) is
  /// `internet` here. Use [resolve] to connect to a name.
  ///
  /// "local" is an address class, not a physical location: loopback, private
  /// ranges, link-local and ULA. VPN overlays (100.64.0.0/10, RFC 1918 ranges
  /// reached through a VPN) therefore count as local.
  static NetKind kindForHost(String host) {
    final addr = _literal(host);
    return addr == null ? NetKind.internet : kindForAddress(addr);
  }

  /// Kind of one resolved address (or of a peer's remote address).
  static NetKind kindForAddress(InternetAddress addr) {
    var b = addr.rawAddress;
    if (b.length == 16) {
      // IPv4-mapped (::ffff:a.b.c.d): judge the embedded IPv4 address.
      final mapped = b.sublist(0, 10).every((x) => x == 0) &&
          b[10] == 0xff &&
          b[11] == 0xff;
      if (mapped) {
        b = b.sublist(12);
      } else {
        final loopback = b.sublist(0, 15).every((x) => x == 0) && b[15] == 1;
        final ula = (b[0] & 0xfe) == 0xfc; // fc00::/7
        final linkLocal = b[0] == 0xfe && (b[1] & 0xc0) == 0x80; // fe80::/10
        return loopback || ula || linkLocal ? NetKind.local : NetKind.internet;
      }
    }
    final local = b[0] == 127 ||
        b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
    return local ? NetKind.local : NetKind.internet;
  }

  /// Address(es) to connect to for [host]. Callers connect to the returned
  /// addresses, never to the typed string, so that what is checked is what
  /// is reached.
  ///
  /// - A literal address is classified and returned as is.
  /// - Zero Network refuses any name before a lookup.
  /// - Offline mode looks up only names answered on this machine or the local
  ///   network (`localhost`, mDNS `*.local`) and refuses any other name
  ///   without a DNS query.
  /// - Every address a name resolves to must be allowed (under Offline mode:
  ///   all local).
  ///
  /// Throws [NetworkBlockedException] when refused. [lookup] is for tests.
  static Future<List<InternetAddress>> resolve(
    String host, {
    Future<List<InternetAddress>> Function(String host)? lookup,
  }) async {
    final literal = _literal(host);
    if (literal != null) {
      await ensure(kindForAddress(literal));
      return [literal];
    }
    await ensure(NetKind.local); // Zero Network: no lookup at all
    final name = _normalizeHost(host);
    if (name != 'localhost' && !name.endsWith('.local')) {
      await ensure(NetKind.internet); // Offline mode: no DNS query
    }
    final addrs = await (lookup ?? InternetAddress.lookup)(name);
    if (addrs.isEmpty) throw SocketException('No address for $name');
    final allLocal = addrs.every((a) => kindForAddress(a) == NetKind.local);
    await ensure(allLocal ? NetKind.local : NetKind.internet);
    return addrs;
  }

  /// Connects to the first of [addrs] that answers (a name may resolve to
  /// several addresses, e.g. `localhost` to ::1 and 127.0.0.1). Pass the
  /// result of [resolve]; throws the last error when none works.
  static Future<Socket> connect(
    List<InternetAddress> addrs,
    int port, {
    Duration? timeout,
  }) async {
    Object? last;
    for (final addr in addrs) {
      try {
        return await Socket.connect(addr, port, timeout: timeout);
      } on SocketException catch (e) {
        last = e;
      }
    }
    throw last ?? const SocketException('No address to connect to');
  }

  /// An HTTP client whose connections go only to the addresses [addrs]
  /// returns when the connection is opened (pass the result of [resolve]):
  /// the first that answers, each tried for at most [connectTimeout]. The
  /// request URI keeps its host: it is sent in the `Host` header and, for
  /// https, the certificate is checked against it. No proxy is used.
  static HttpClient httpClient(
    List<InternetAddress> Function() addrs, {
    Duration connectTimeout = const Duration(seconds: 3),
  }) =>
      HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (uri, proxyHost, proxyPort) async {
          var cancelled = false;
          final socket = connect(addrs(), uri.port, timeout: connectTimeout)
              .then<Socket>((s) {
            if (cancelled) {
              s.destroy();
              throw const SocketException('Connection cancelled');
            }
            if (uri.isScheme('https')) {
              return SecureSocket.secure(s, host: uri.host);
            }
            return s;
          });
          // HttpClient listens to the socket only after this returns: an
          // error that comes at once must not count as unhandled meanwhile.
          // HttpClient still receives it.
          socket.ignore();
          return ConnectionTask.fromSocket(socket, () => cancelled = true);
        };

  /// Opens an HTTP POST to [path] on the first of [addrs] that accepts a
  /// connection. Pass the result of [resolve].
  static Future<HttpClientRequest> post(
    HttpClient client,
    List<InternetAddress> addrs,
    int port,
    String path,
  ) async {
    Object? last;
    for (final addr in addrs) {
      try {
        return await client.postUrl(
          Uri(scheme: 'http', host: addr.address, port: port, path: path),
        );
      } on SocketException catch (e) {
        last = e;
      }
    }
    throw last ?? const SocketException('No address to connect to');
  }
}
