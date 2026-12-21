// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/lab/netlab/net_engine.dart';
import 'package:tutodecode/features/lab/netlab/net_file.dart';
import 'package:tutodecode/features/lab/netlab/net_missions.dart';

void main() {
  test('export puis import : même topologie, même comportement', () {
    final m = netMissions.firstWhere((m) => m.id == 'routes-statiques');
    final t = m.build();
    final c = NetConsole(t);
    c.run(t.byName('R1')!, 'ip route add 10.0.3.0/24 via 10.0.12.2');
    c.run(t.byName('R2')!, 'ip route add 10.0.1.0/24 via 10.0.12.1');
    final copie = parseTdcnet(exportTdcnet(t, mission: m)).build();
    expect(copie.devices.length, 4);
    expect(copie.links.length, 3);
    expect(copie.reachable(copie.byName('PC1')!, copie.byName('PC2')!), isTrue);
    expect(
      NetConsole(copie).run(copie.byName('R1')!, 'ip route'),
      contains('10.0.3.0/24 via 10.0.12.2 dev eth1'),
    );
  });

  test('schéma minimal avec vérification ping', () {
    final m = parseTdcnet('''
{"format": "tdcnet", "version": 1, "title": "Test",
 "devices": [{"name": "A", "kind": "pc", "addr": {"eth0": "10.0.0.1/24"}},
             {"name": "B", "kind": "pc"}],
 "links": [{"a": "A", "b": "B"}],
 "check": [{"ping": ["A", "B"]}]}''');
    final t = m.build();
    expect(m.done(t), isFalse);
    NetConsole(t).run(t.byName('B')!, 'ip addr add 10.0.0.2/24 dev eth0');
    expect(m.done(t), isTrue);
    expect(m.done(m.build()), isFalse, reason: 'build repart de zéro');
  });

  test('erreurs lisibles', () {
    void bad(String src, String msg) => expect(
          () => parseTdcnet(src),
          throwsA(isA<TdcnetException>()
              .having((e) => e.message, 'message', contains(msg))),
        );
    bad('{', 'JSON illisible');
    bad('{"format": "autre"}', '"format"');
    bad('{"format": "tdcnet", "version": 9}', 'version 9');
    bad(
      '{"format": "tdcnet", "version": 1, "devices": [{"name": "A", "kind": "hub"}]}',
      'kind doit être',
    );
    bad(
      '{"format": "tdcnet", "version": 1, "devices": [{"name": "A", "kind": "pc", "addr": {"eth0": "10.0.0.300/24"}}]}',
      'invalide',
    );
    bad(
      '{"format": "tdcnet", "version": 1, "devices": [{"name": "A", "kind": "pc"}], "links": [{"a": "A", "b": "Z"}]}',
      'appareil inconnu',
    );
    bad('{"format": "tdcnet", "version": 1, "check": [{"dns": 1}]}', 'check');
  });
}
