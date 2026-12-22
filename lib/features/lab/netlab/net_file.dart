// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
//
// Format ouvert .tdcnet (JSON) : un schéma réseau et, s'il y en a, sa mission.
// Écrit par TDC Studio ou par l'atelier (export), lu par l'atelier.
//
// {
//   "format": "tdcnet", "version": 1,
//   "id": "routes-statiques", "title": "...", "goal": "...",
//   "course": "routage-ip", "hints": ["..."],
//   "devices": [
//     {"name": "R1", "kind": "router", "x": 280, "y": 160,
//      "addr": {"eth0": "10.0.1.1/24"},
//      "routes": [{"to": "10.0.3.0/24", "via": "10.0.12.2"}]}
//   ],
//   "links": [{"a": "PC1:eth0", "b": "R1"}],   // sans port : premier port libre
//   "check": [{"ping": ["PC1", "PC2"]}, {"via": ["PC1", "PC2", "R1"]}]
// }
import 'dart:convert';

import 'net_engine.dart';
import 'net_missions.dart';

const String tdcnetFormat = 'tdcnet';
const int tdcnetVersion = 1;

/// Bornes d'un schéma : au-delà, chaque action de l'élève gèle l'atelier.
const int tdcnetMaxChars = 256 * 1024;
const int tdcnetMaxDevices = 100;
const int tdcnetMaxLinks = 400;
const int tdcnetMaxChecks = 50;

const Map<String, NetKind> _kinds = {
  'pc': NetKind.pc,
  'switch': NetKind.sw,
  'router': NetKind.router,
};

String _kindName(NetKind k) =>
    _kinds.entries.firstWhere((e) => e.value == k).key;

/// Erreur de lecture d'un fichier .tdcnet, avec un message pour l'élève ou l'auteur.
class TdcnetException implements Exception {
  const TdcnetException(this.message);
  final String message;
  @override
  String toString() => 'Schéma .tdcnet invalide : $message';
}

T _as<T>(Object? v, String where) {
  if (v is T) return v;
  throw TdcnetException('$where : type inattendu.');
}

List<Object?> _list(Map<String, Object?> m, String key) =>
    m[key] == null ? const [] : _as<List<Object?>>(m[key], key);

/// Lit un .tdcnet. La topologie est reconstruite à chaque appel de `build`,
/// pour que « Recommencer » reparte de l'état fourni.
NetMission parseTdcnet(String source) {
  if (source.length > tdcnetMaxChars) {
    throw const TdcnetException('fichier trop volumineux (256 Ko au plus).');
  }
  final Object? root;
  try {
    root = jsonDecode(source);
  } on FormatException catch (e) {
    throw TdcnetException('JSON illisible (${e.message}).');
  }
  final m = _as<Map<String, Object?>>(root, 'racine');
  if (m['format'] != tdcnetFormat) {
    throw const TdcnetException(
        'champ "format" absent ou différent de "tdcnet".');
  }
  final version = m['version'];
  if (version is! int || version > tdcnetVersion) {
    throw TdcnetException('version $version non prise en charge '
        '(cette application lit la version $tdcnetVersion).');
  }
  final devices = [
    for (final d in _list(m, 'devices'))
      _as<Map<String, Object?>>(d, 'devices'),
  ];
  final links = [
    for (final l in _list(m, 'links')) _as<Map<String, Object?>>(l, 'links'),
  ];
  final checks = [
    for (final c in _list(m, 'check')) _as<Map<String, Object?>>(c, 'check'),
  ];

  void cap(String key, int n, int max) {
    if (n > max) throw TdcnetException('$key : $n éléments, $max au plus.');
  }

  cap('devices', devices.length, tdcnetMaxDevices);
  cap('links', links.length, tdcnetMaxLinks);
  cap('check', checks.length, tdcnetMaxChecks);

  // Construit une première fois : toute erreur du schéma apparaît à l'ouverture.
  NetTopology build() => _build(devices, links);
  build();
  for (final c in checks) {
    _checkOf(c);
  }

  return NetMission(
    id: m['id'] is String ? m['id'] as String : 'schema',
    title: m['title'] is String ? m['title'] as String : 'Schéma importé',
    goal: m['goal'] is String ? m['goal'] as String : '',
    courseId: m['course'] is String ? m['course'] as String : '',
    hints: [for (final h in _list(m, 'hints')) _as<String>(h, 'hints')],
    build: build,
    done: (t) => checks.isNotEmpty && checks.every((c) => _checkOf(c)(t)),
  );
}

double _coord(Object? v) =>
    v is num && v.isFinite ? v.toDouble().clamp(-1e5, 1e5) : 0;

NetTopology _build(
  List<Map<String, Object?>> devices,
  List<Map<String, Object?>> links,
) {
  final t = NetTopology();
  for (final d in devices) {
    final name = _as<String>(d['name'], 'devices.name');
    if (t.byName(name) != null) {
      throw TdcnetException('$name est défini deux fois.');
    }
    final kind = _kinds[d['kind']];
    if (kind == null) {
      throw TdcnetException('$name : kind doit être pc, switch ou router.');
    }
    final dev = t.add(
      kind,
      name: name,
      x: _coord(d['x']),
      y: _coord(d['y']),
    );
    final addr = d['addr'] == null
        ? const <String, Object?>{}
        : _as<Map<String, Object?>>(d['addr'], '$name.addr');
    addr.forEach((ifName, cidr) {
      final i = dev.iface(ifName);
      if (i == null) throw TdcnetException('$name n\'a pas de port $ifName.');
      final a = parseCidr(_as<String>(cidr, '$name.addr'));
      if (a == null) {
        throw TdcnetException('$name/$ifName : adresse « $cidr » invalide.');
      }
      i.addr = a;
    });
    for (final r in _list(d, 'routes')) {
      final route = _as<Map<String, Object?>>(r, '$name.routes');
      final to = _as<String>(route['to'], '$name.routes.to');
      final via = parseIp(_as<String>(route['via'], '$name.routes.via'));
      final dest = to == 'default' ? const IfaceAddr(0, 0) : parseCidr(to);
      if (dest == null || via == null) {
        throw TdcnetException(
            '$name : route « $to via ${route['via']} » invalide.');
      }
      dev.routes.add(NetRoute(dest.network, dest.prefix, via));
    }
  }
  for (final l in links) {
    final a = _end(t, _as<String>(l['a'], 'links.a'));
    final b = _end(t, _as<String>(l['b'], 'links.b'));
    final err = a[1] != null && b[1] != null
        ? t.connectPorts(a[0]!, a[1]!, b[0]!, b[1]!)
        : t.connect(a[0]!, b[0]!);
    if (err != null) throw TdcnetException(err);
  }
  return t;
}

/// « R1:eth0 » → [id, port] ; « R1 » → [id, null].
List<String?> _end(NetTopology t, String spec) {
  final parts = spec.split(':');
  final d = t.byName(parts.first);
  if (d == null) throw TdcnetException('câble vers $spec : appareil inconnu.');
  return [d.id, parts.length > 1 ? parts[1] : null];
}

bool Function(NetTopology) _checkOf(Map<String, Object?> c) {
  if (c['ping'] != null) {
    final n = _names(c['ping'], 'ping', 2);
    return (t) {
      final a = t.byName(n[0]), b = t.byName(n[1]);
      return a != null && b != null && t.reachable(a, b);
    };
  }
  if (c['via'] != null) {
    final n = _names(c['via'], 'via', 3);
    return (t) {
      final a = t.byName(n[0]), b = t.byName(n[1]);
      if (a == null || b == null) return false;
      for (final i in b.ifaces.where((i) => i.addr != null)) {
        final tr = t.trace(a, i.addr!.ip);
        if (tr.reached && tr.hops.any((h) => h.device.name == n[2])) {
          return true;
        }
      }
      return false;
    };
  }
  throw const TdcnetException('check : seuls "ping" et "via" sont connus.');
}

List<String> _names(Object? v, String key, int n) {
  final l = _as<List<Object?>>(v, key);
  if (l.length != n) throw TdcnetException('$key attend $n noms d\'appareils.');
  return [for (final x in l) _as<String>(x, key)];
}

/// Écrit l'état courant de la topologie en .tdcnet (sans vérifications : un
/// export sert de point de départ, l'auteur ajoute l'objectif dans TDC Studio).
String exportTdcnet(NetTopology t, {NetMission? mission}) {
  String end(String dev, String port) => '${t.devices[dev]!.name}:$port';
  final out = <String, Object?>{
    'format': tdcnetFormat,
    'version': tdcnetVersion,
    if (mission != null) ...{
      'id': mission.id,
      'title': mission.title,
      'goal': mission.goal,
      if (mission.courseId.isNotEmpty) 'course': mission.courseId,
      if (mission.hints.isNotEmpty) 'hints': mission.hints,
    },
    'devices': [
      for (final d in t.devices.values)
        {
          'name': d.name,
          'kind': _kindName(d.kind),
          'x': d.x.round(),
          'y': d.y.round(),
          if (d.ifaces.any((i) => i.addr != null))
            'addr': {
              for (final i in d.ifaces.where((i) => i.addr != null))
                i.name: '${i.addr}',
            },
          if (d.routes.isNotEmpty)
            'routes': [
              for (final r in d.routes) {'to': r.target, 'via': fmtIp(r.via)},
            ],
        },
    ],
    'links': [
      for (final l in t.links)
        {'a': end(l.devA, l.ifA), 'b': end(l.devB, l.ifB)},
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(out);
}
