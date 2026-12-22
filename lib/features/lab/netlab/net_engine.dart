// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
//
// Atelier réseau : moteur L2/L3 déterministe. Ping, traceroute et tables sont
// calculés à partir de la topologie (segments, ARP, préfixe le plus long, TTL,
// chemin retour) : aucune sortie n'est écrite d'avance.

enum NetKind { pc, sw, router }

int? parseIp(String s) {
  final parts = s.split('.');
  if (parts.length != 4) return null;
  var ip = 0;
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255 || p.isEmpty) return null;
    ip = (ip << 8) | v;
  }
  return ip;
}

String fmtIp(int ip) =>
    '${(ip >> 24) & 255}.${(ip >> 16) & 255}.${(ip >> 8) & 255}.${ip & 255}';

int maskOf(int prefix) =>
    prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;

/// `10.0.0.1/24` → adresse et préfixe, ou null si invalide.
IfaceAddr? parseCidr(String s) {
  final i = s.indexOf('/');
  if (i < 0) return null;
  final ip = parseIp(s.substring(0, i));
  final prefix = int.tryParse(s.substring(i + 1));
  if (ip == null || prefix == null || prefix < 0 || prefix > 32) return null;
  return IfaceAddr(ip, prefix);
}

class IfaceAddr {
  const IfaceAddr(this.ip, this.prefix);
  final int ip;
  final int prefix;
  int get network => ip & maskOf(prefix);
  bool contains(int other) => (other & maskOf(prefix)) == network;
  @override
  String toString() => '${fmtIp(ip)}/$prefix';
}

class NetIface {
  NetIface(this.name);
  final String name;
  IfaceAddr? addr;
}

class NetRoute {
  const NetRoute(this.dest, this.prefix, this.via);
  final int dest;
  final int prefix;
  final int via;
  String get target => prefix == 0 ? 'default' : '${fmtIp(dest)}/$prefix';
}

class NetDevice {
  NetDevice(
    this.id,
    this.kind,
    this.name,
    this.ifaces, {
    this.x = 0,
    this.y = 0,
  });
  final String id;
  final NetKind kind;
  final String name;
  final List<NetIface> ifaces;
  final List<NetRoute> routes = [];
  double x;
  double y;

  bool get forwards => kind == NetKind.router;
  NetIface? iface(String n) {
    for (final i in ifaces) {
      if (i.name == n) return i;
    }
    return null;
  }

  bool owns(int ip) => ifaces.any((i) => i.addr?.ip == ip);
}

class NetLink {
  const NetLink(this.devA, this.ifA, this.devB, this.ifB);
  final String devA;
  final String ifA;
  final String devB;
  final String ifB;
  bool touches(String dev) => devA == dev || devB == dev;
}

/// Un saut de traceroute : l'appareil atteint et l'adresse qui a répondu à l'ARP.
class NetHop {
  const NetHop(this.device, this.ip);
  final NetDevice device;
  final int ip;
}

/// Parcours d'un paquet : sauts franchis, puis livré ou arrêté (avec la raison).
class NetTrace {
  const NetTrace(this.hops, {this.error, this.errorAt, this.srcIp});
  final List<NetHop> hops;
  final String? error;
  final NetDevice? errorAt;

  /// Adresse source choisie par l'émetteur (interface de sortie).
  final int? srcIp;
  bool get reached => error == null;
}

class _Decision {
  const _Decision(this.out, this.nextHop);
  final NetIface out;
  final int nextHop;
}

class NetTopology {
  final Map<String, NetDevice> devices = {};
  final List<NetLink> links = [];
  final Map<NetKind, int> _count = {};
  int _seq = 0;

  /// Ajoute un appareil ; sans [name], il est nommé PCn, SWn ou Rn.
  NetDevice add(NetKind kind, {double x = 0, double y = 0, String? name}) {
    final n = (_count[kind] ?? 0) + 1;
    _count[kind] = n;
    final String prefix;
    final List<String> ports;
    switch (kind) {
      case NetKind.pc:
        prefix = 'PC';
        ports = ['eth0'];
        break;
      case NetKind.sw:
        prefix = 'SW';
        ports = [for (var i = 1; i <= 8; i++) 'p$i'];
        break;
      case NetKind.router:
        prefix = 'R';
        ports = [for (var i = 0; i < 4; i++) 'eth$i'];
        break;
    }
    final d = NetDevice(
      'd${_seq++}',
      kind,
      name ?? '$prefix$n',
      [for (final p in ports) NetIface(p)],
      x: x,
      y: y,
    );
    devices[d.id] = d;
    return d;
  }

  NetDevice? byName(String name) {
    for (final d in devices.values) {
      if (d.name.toLowerCase() == name.toLowerCase()) return d;
    }
    return null;
  }

  NetLink? linkOf(String dev, String iface) {
    for (final l in links) {
      if ((l.devA == dev && l.ifA == iface) ||
          (l.devB == dev && l.ifB == iface)) {
        return l;
      }
    }
    return null;
  }

  NetIface? _free(NetDevice d) {
    for (final i in d.ifaces) {
      if (linkOf(d.id, i.name) == null) return i;
    }
    return null;
  }

  /// Relie deux appareils sur leurs premiers ports libres. Renvoie une erreur
  /// lisible, ou null si le câble est posé.
  String? connect(String a, String b) {
    final da = devices[a], db = devices[b];
    if (da == null || db == null) return 'Appareil inconnu.';
    if (a == b) return 'Un appareil ne se relie pas à lui-même.';
    if (links.any((l) => l.touches(a) && l.touches(b))) {
      return '${da.name} et ${db.name} sont déjà reliés.';
    }
    final ia = _free(da), ib = _free(db);
    if (ia == null) return '${da.name} n\'a plus de port libre.';
    if (ib == null) return '${db.name} n\'a plus de port libre.';
    links.add(NetLink(a, ia.name, b, ib.name));
    return null;
  }

  /// Relie deux ports précis. Renvoie une erreur lisible, ou null.
  String? connectPorts(String a, String ifA, String b, String ifB) {
    final da = devices[a], db = devices[b];
    if (da == null || db == null) return 'Appareil inconnu.';
    if (a == b) return 'Un appareil ne se relie pas à lui-même.';
    if (da.iface(ifA) == null) return '${da.name} n\'a pas de port $ifA.';
    if (db.iface(ifB) == null) return '${db.name} n\'a pas de port $ifB.';
    if (linkOf(a, ifA) != null) return '${da.name}/$ifA est déjà câblé.';
    if (linkOf(b, ifB) != null) return '${db.name}/$ifB est déjà câblé.';
    links.add(NetLink(a, ifA, b, ifB));
    return null;
  }

  void remove(String id) {
    devices.remove(id);
    links.removeWhere((l) => l.touches(id));
  }

  // ── Couche 2 : domaines de diffusion ───────────────────────

  Map<String, String> _segments() {
    final parent = <String, String>{};
    String find(String k) {
      var r = parent.putIfAbsent(k, () => k);
      while (r != parent[r]) {
        r = parent[r]!;
      }
      parent[k] = r;
      return r;
    }

    void union(String a, String b) => parent[find(a)] = find(b);
    for (final d in devices.values) {
      for (final i in d.ifaces) {
        find('${d.id}/${i.name}');
      }
      if (d.kind == NetKind.sw) {
        for (final i in d.ifaces.skip(1)) {
          union('${d.id}/${d.ifaces.first.name}', '${d.id}/${i.name}');
        }
      }
    }
    for (final l in links) {
      union('${l.devA}/${l.ifA}', '${l.devB}/${l.ifB}');
    }
    return {for (final k in parent.keys) k: find(k)};
  }

  /// Requête ARP : l'appareil (hors émetteur) qui porte [ip] sur le même
  /// segment que l'interface [out] de [from].
  NetDevice? _arp(
    NetDevice from,
    NetIface out,
    int ip,
    Map<String, String> seg,
  ) {
    if (linkOf(from.id, out.name) == null) return null;
    final s = seg['${from.id}/${out.name}'];
    for (final d in devices.values) {
      if (d.id == from.id || d.kind == NetKind.sw) continue;
      for (final i in d.ifaces) {
        if (i.addr?.ip == ip && seg['${d.id}/${i.name}'] == s) return d;
      }
    }
    return null;
  }

  // ── Couche 3 : table de routage ───────────────────────────

  _Decision? _connectedFor(NetDevice d, int ip) {
    _Decision? best;
    var bestLen = -1;
    for (final i in d.ifaces) {
      final a = i.addr;
      if (a != null && a.contains(ip) && a.prefix > bestLen) {
        best = _Decision(i, ip);
        bestLen = a.prefix;
      }
    }
    return best;
  }

  _Decision? _lookup(NetDevice d, int dst) {
    _Decision? best;
    var bestLen = -1;
    for (final i in d.ifaces) {
      final a = i.addr;
      if (a != null && a.contains(dst) && a.prefix > bestLen) {
        best = _Decision(i, dst);
        bestLen = a.prefix;
      }
    }
    for (final r in d.routes) {
      if ((dst & maskOf(r.prefix)) == r.dest && r.prefix > bestLen) {
        final via = _connectedFor(d, r.via);
        if (via == null) continue;
        best = _Decision(via.out, r.via);
        bestLen = r.prefix;
      }
    }
    return best;
  }

  /// Fait voyager un paquet de [from] vers [dst], saut par saut.
  NetTrace trace(NetDevice from, int dst, {int ttl = 64}) {
    final seg = _segments();
    final hops = <NetHop>[];
    int? srcIp;
    var cur = from;
    for (var t = 0; t <= ttl; t++) {
      if (cur.owns(dst)) return NetTrace(hops, srcIp: srcIp ?? dst);
      if (cur != from && !cur.forwards) {
        return NetTrace(
          hops,
          error: '${cur.name} n\'est pas un routeur : il ne relaie pas.',
          errorAt: cur,
          srcIp: srcIp,
        );
      }
      final dec = _lookup(cur, dst);
      if (dec == null) {
        return NetTrace(
          hops,
          error: 'Destination Net Unreachable',
          errorAt: cur,
          srcIp: srcIp,
        );
      }
      srcIp ??= dec.out.addr!.ip;
      final next = _arp(cur, dec.out, dec.nextHop, seg);
      if (next == null) {
        return NetTrace(
          hops,
          error: 'Destination Host Unreachable',
          errorAt: cur,
          srcIp: srcIp,
        );
      }
      hops.add(NetHop(next, dec.nextHop));
      cur = next;
    }
    return NetTrace(
      hops,
      error: 'Time to live exceeded',
      errorAt: cur,
      srcIp: srcIp,
    );
  }

  /// Un aller-retour réussit si l'écho arrive et si la réponse revient.
  bool canPing(NetDevice from, int dst) {
    final go = trace(from, dst);
    if (!go.reached || go.srcIp == null) return false;
    final target = go.hops.isEmpty ? from : go.hops.last.device;
    return trace(target, go.srcIp!).reached;
  }

  /// Vrai si une adresse de [b] répond au ping depuis [a].
  bool reachable(NetDevice a, NetDevice b) =>
      b.ifaces.where((i) => i.addr != null).any((i) => canPing(a, i.addr!.ip));
}

/// Console d'un appareil : commandes `ip`, `ping`, `traceroute`.
class NetConsole {
  NetConsole(this.topo);
  final NetTopology topo;

  static const _help = '''Commandes :
  ip addr                              interfaces et adresses
  ip addr add 192.168.1.10/24 dev eth0 attribuer une adresse
  ip addr flush dev eth0               retirer l'adresse
  ip route                             table de routage
  ip route add 10.0.2.0/24 via 10.0.1.1
  ip route add default via 10.0.1.1   passerelle par défaut
  ip route del 10.0.2.0/24 | default
  ping [-c N] 10.0.2.10
  traceroute 10.0.2.10
  hostname''';

  String run(NetDevice d, String line) {
    final a = line.trim().split(RegExp(r'\s+'));
    if (a.isEmpty || a.first.isEmpty) return '';
    if (d.kind == NetKind.sw) return _switch(d, a);
    switch (a.first) {
      case 'help':
        return _help;
      case 'hostname':
        return d.name;
      case 'ip':
        return _ip(d, a.skip(1).toList());
      case 'ping':
        return _ping(d, a.skip(1).toList());
      case 'traceroute':
        return a.length < 2
            ? 'usage : traceroute <adresse>'
            : _traceroute(d, a[1]);
      default:
        return '${a.first}: commande introuvable (help pour la liste)';
    }
  }

  String _switch(NetDevice d, List<String> a) {
    if (a.first == 'help') {
      return 'Commutateur non administrable : il relaie les trames entre ses ports.\n'
          '  bridge link   état des ports';
    }
    if (a.length >= 2 && a[0] == 'bridge' && a[1] == 'link') {
      return [
        for (final i in d.ifaces) '${i.name}: ${_peer(d, i) ?? 'aucun câble'}',
      ].join('\n');
    }
    return '${a.first}: commande introuvable (help pour la liste)';
  }

  String? _peer(NetDevice d, NetIface i) {
    final l = topo.linkOf(d.id, i.name);
    if (l == null) return null;
    final other = l.devA == d.id ? l.devB : l.devA;
    final oi = l.devA == d.id ? l.ifB : l.ifA;
    return 'relié à ${topo.devices[other]?.name}/$oi';
  }

  String _ip(NetDevice d, List<String> a) {
    final obj = a.isEmpty ? 'addr' : a.first;
    final rest = a.skip(1).toList();
    if ('address'.startsWith(obj)) return _addr(d, rest);
    if ('route'.startsWith(obj)) return _route(d, rest);
    return 'Object "$obj" is unknown, try "ip help".';
  }

  String _addr(NetDevice d, List<String> a) {
    if (a.isEmpty || a.first == 'show') {
      final out = <String>[];
      var n = 1;
      for (final i in d.ifaces) {
        final up = topo.linkOf(d.id, i.name) != null;
        out.add(
          '${n++}: ${i.name}: <${up ? 'UP' : 'NO-CARRIER'}> state ${up ? 'UP' : 'DOWN'}',
        );
        if (i.addr != null) out.add('    inet ${i.addr}');
      }
      return out.join('\n');
    }
    final devAt = a.indexOf('dev');
    final iface =
        devAt >= 0 && devAt + 1 < a.length ? d.iface(a[devAt + 1]) : null;
    if (iface == null) {
      return 'Cannot find device "${devAt >= 0 && devAt + 1 < a.length ? a[devAt + 1] : ''}"';
    }
    if (a.first == 'flush') {
      iface.addr = null;
      _dropDeadRoutes(d);
      return '';
    }
    if (a.first == 'add' && a.length >= 2) {
      final c = parseCidr(a[1]);
      if (c == null) {
        return 'Error: any valid prefix is expected rather than "${a[1]}".';
      }
      if (iface.addr != null) {
        return 'Error: ipv4: Address already assigned (ip addr flush dev ${iface.name} d\'abord).';
      }
      iface.addr = c;
      return '';
    }
    return 'usage : ip addr add <adresse/préfixe> dev <interface>';
  }

  void _dropDeadRoutes(NetDevice d) =>
      d.routes.removeWhere((r) => topo._connectedFor(d, r.via) == null);

  String _route(NetDevice d, List<String> a) {
    if (a.isEmpty || a.first == 'show') {
      final out = <String>[];
      for (final r in d.routes.where((r) => r.prefix == 0)) {
        out.add(
          'default via ${fmtIp(r.via)} dev ${topo._connectedFor(d, r.via)!.out.name}',
        );
      }
      for (final i in d.ifaces) {
        final ad = i.addr;
        if (ad == null) continue;
        out.add(
          '${fmtIp(ad.network)}/${ad.prefix} dev ${i.name} proto kernel scope link src ${fmtIp(ad.ip)}',
        );
      }
      for (final r in d.routes.where((r) => r.prefix > 0)) {
        out.add(
          '${r.target} via ${fmtIp(r.via)} dev ${topo._connectedFor(d, r.via)!.out.name}',
        );
      }
      return out.join('\n');
    }
    if (a.length < 2) {
      return 'usage : ip route add|del <réseau/préfixe|default> [via <passerelle>]';
    }
    final target = a[1] == 'default' ? const IfaceAddr(0, 0) : parseCidr(a[1]);
    if (target == null) {
      return 'Error: any valid prefix is expected rather than "${a[1]}".';
    }
    final net = target.network;
    if (a.first == 'del') {
      final before = d.routes.length;
      d.routes.removeWhere((r) => r.dest == net && r.prefix == target.prefix);
      return d.routes.length == before
          ? 'RTNETLINK answers: No such process'
          : '';
    }
    if (a.first != 'add') return 'usage : ip route add|del ...';
    final viaAt = a.indexOf('via');
    final via =
        viaAt >= 0 && viaAt + 1 < a.length ? parseIp(a[viaAt + 1]) : null;
    if (via == null) return 'Error: a gateway is required ("via <adresse>").';
    if (topo._connectedFor(d, via) == null) {
      return 'Error: Nexthop has invalid gateway.';
    }
    if (d.routes.any((r) => r.dest == net && r.prefix == target.prefix)) {
      return 'RTNETLINK answers: File exists';
    }
    d.routes.add(NetRoute(net, target.prefix, via));
    return '';
  }

  String _ping(NetDevice d, List<String> a) {
    var count = 4;
    String? host;
    for (var i = 0; i < a.length; i++) {
      if (a[i] == '-c' && i + 1 < a.length) {
        count = (int.tryParse(a[++i]) ?? 4).clamp(1, 10);
      } else {
        host = a[i];
      }
    }
    final dst = host == null ? null : parseIp(host);
    if (dst == null) return 'ping: ${host ?? ''}: Name or service not known';
    final go = topo.trace(d, dst);
    if (go.srcIp == null) return 'ping: connect: Network is unreachable';
    final out = <String>['PING $host ($host) 56(84) bytes of data.'];
    var received = 0;
    if (go.reached) {
      final target = go.hops.isEmpty ? d : go.hops.last.device;
      final back = topo.trace(target, go.srcIp!);
      if (back.reached) {
        final routers = back.hops.isEmpty ? 0 : back.hops.length - 1;
        for (var s = 1; s <= count; s++) {
          out.add('64 bytes from $host: icmp_seq=$s ttl=${64 - routers}');
        }
        received = count;
      }
    } else {
      final at = go.errorAt!;
      // Un hôte qui reçoit un paquet qui ne lui est pas destiné le jette en
      // silence ; un routeur renvoie une erreur ICMP, affichée seulement si
      // elle peut revenir jusqu'à l'émetteur.
      final reporter = at == d ? go.srcIp! : go.hops.last.ip;
      final heard =
          at == d || (at.forwards && topo.trace(at, go.srcIp!).reached);
      if (heard) {
        for (var s = 1; s <= count; s++) {
          out.add('From ${fmtIp(reporter)} icmp_seq=$s ${go.error}');
        }
      }
    }
    final loss = ((count - received) * 100 / count).round();
    out.add('');
    out.add('--- $host ping statistics ---');
    out.add(
      '$count packets transmitted, $received received, $loss% packet loss',
    );
    return out.join('\n');
  }

  String _traceroute(NetDevice d, String host) {
    final dst = parseIp(host);
    if (dst == null) return '$host: Name or service not known';
    final go = topo.trace(d, dst, ttl: 30);
    if (go.srcIp == null) return 'connect: Network is unreachable';
    final out = <String>[
      'traceroute to $host ($host), 30 hops max, 60 byte packets',
    ];
    var n = 1;
    for (final h in go.hops) {
      final back = topo.trace(h.device, go.srcIp!).reached;
      out.add(' ${n++}  ${back ? fmtIp(h.ip) : '* * *'}');
    }
    if (!go.reached) {
      final flag = go.error == 'Destination Net Unreachable'
          ? ' !N'
          : go.error == 'Destination Host Unreachable'
              ? ' !H'
              : '';
      out.add(' $n  * * *$flag  (${go.errorAt!.name} : ${go.error})');
    }
    return out.join('\n');
  }
}
