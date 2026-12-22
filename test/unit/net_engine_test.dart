// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/lab/netlab/net_engine.dart';
import 'package:tutodecode/features/lab/netlab/net_missions.dart';

NetMission _mission(String id) => netMissions.firstWhere((m) => m.id == id);

void main() {
  group('adresses', () {
    test('parse et formate', () {
      expect(fmtIp(parseIp('192.168.1.10')!), '192.168.1.10');
      expect(parseIp('256.1.1.1'), isNull);
      expect(parseIp('1.2.3'), isNull);
      expect(parseCidr('10.0.0.1/33'), isNull);
      expect(const IfaceAddr(0x0A000105, 24).network, 0x0A000100);
    });
  });

  group('couche 2', () {
    test('sans adresse, pas de ping', () {
      final t = _mission('meme-reseau').build();
      final c = NetConsole(t);
      expect(
        c.run(t.byName('PC1')!, 'ping 10.0.0.2'),
        'ping: connect: Network is unreachable',
      );
      expect(_mission('meme-reseau').done(t), isFalse);
    });

    test('même réseau via un switch : le ping passe', () {
      final t = _mission('meme-reseau').build();
      final c = NetConsole(t);
      c.run(t.byName('PC1')!, 'ip addr add 192.168.1.10/24 dev eth0');
      c.run(t.byName('PC2')!, 'ip addr add 192.168.1.20/24 dev eth0');
      final out = c.run(t.byName('PC1')!, 'ping -c 2 192.168.1.20');
      expect(out, contains('icmp_seq=2 ttl=64'));
      expect(
        out,
        contains('2 packets transmitted, 2 received, 0% packet loss'),
      );
      expect(_mission('meme-reseau').done(t), isTrue);
    });

    test('réseaux différents sans routeur : échec', () {
      final t = _mission('meme-reseau').build();
      final c = NetConsole(t);
      c.run(t.byName('PC1')!, 'ip addr add 192.168.1.10/24 dev eth0');
      c.run(t.byName('PC2')!, 'ip addr add 192.168.2.20/24 dev eth0');
      expect(
        c.run(t.byName('PC1')!, 'ping 192.168.2.20'),
        'ping: connect: Network is unreachable',
      );
      expect(_mission('meme-reseau').done(t), isFalse);
    });

    test('câble retiré : hôte injoignable (ARP sans réponse)', () {
      final t = _mission('meme-reseau').build();
      final c = NetConsole(t);
      c.run(t.byName('PC1')!, 'ip addr add 192.168.1.10/24 dev eth0');
      c.run(t.byName('PC2')!, 'ip addr add 192.168.1.20/24 dev eth0');
      t.links.removeWhere((l) => l.touches(t.byName('PC2')!.id));
      final out = c.run(t.byName('PC1')!, 'ping -c 1 192.168.1.20');
      expect(
        out,
        contains('From 192.168.1.10 icmp_seq=1 Destination Host Unreachable'),
      );
      expect(out, contains('100% packet loss'));
    });
  });

  group('couche 3', () {
    test('passerelle : passe par R1, TTL décrémenté', () {
      final m = _mission('passerelle');
      final t = m.build();
      final c = NetConsole(t);
      final pc1 = t.byName('PC1')!, pc2 = t.byName('PC2')!;
      c.run(pc1, 'ip addr add 10.0.1.10/24 dev eth0');
      c.run(pc2, 'ip addr add 10.0.2.10/24 dev eth0');
      // Sans passerelle : le poste ne sait pas où envoyer.
      expect(
        c.run(pc1, 'ping 10.0.2.10'),
        'ping: connect: Network is unreachable',
      );
      expect(
        c.run(pc1, 'ip route add default via 10.0.9.1'),
        'Error: Nexthop has invalid gateway.',
      );
      c.run(pc1, 'ip route add default via 10.0.1.1');
      // Aller possible mais PC2 ne sait pas répondre.
      expect(c.run(pc1, 'ping -c 1 10.0.2.10'), contains('100% packet loss'));
      expect(m.done(t), isFalse);
      c.run(pc2, 'ip route add default via 10.0.2.1');
      expect(c.run(pc1, 'ping -c 1 10.0.2.10'), contains('ttl=63'));
      expect(
        c.run(pc1, 'traceroute 10.0.2.10'),
        allOf(contains(' 1  10.0.1.1'), contains(' 2  10.0.2.10')),
      );
      expect(m.done(t), isTrue);
    });

    test('routes statiques : !N puis succès, préfixe le plus long', () {
      final m = _mission('routes-statiques');
      final t = m.build();
      final c = NetConsole(t);
      final pc1 = t.byName('PC1')!;
      final out = c.run(pc1, 'ping -c 1 10.0.3.10');
      expect(
        out,
        contains('From 10.0.1.1 icmp_seq=1 Destination Net Unreachable'),
      );
      expect(c.run(pc1, 'traceroute 10.0.3.10'), contains('!N'));
      c.run(t.byName('R1')!, 'ip route add 10.0.3.0/24 via 10.0.12.2');
      // L'aller arrive, le retour n'a pas de route sur R2.
      expect(m.done(t), isFalse);
      c.run(t.byName('R2')!, 'ip route add 10.0.1.0/24 via 10.0.12.1');
      expect(c.run(pc1, 'ping -c 1 10.0.3.10'), contains('ttl=62'));
      expect(m.done(t), isTrue);
      expect(
        c.run(t.byName('R1')!, 'ip route'),
        contains('10.0.3.0/24 via 10.0.12.2 dev eth1'),
      );
    });

    test('boucle de routage : TTL dépassé', () {
      final t = _mission('routes-statiques').build();
      final c = NetConsole(t);
      c.run(t.byName('R1')!, 'ip route add 10.0.3.0/24 via 10.0.12.2');
      c.run(t.byName('R2')!, 'ip route del 10.0.3.0/24');
      c.run(t.byName('PC2')!, 'ip addr flush dev eth0');
      c.run(t.byName('R2')!, 'ip addr flush dev eth1');
      c.run(t.byName('R2')!, 'ip route add 10.0.3.0/24 via 10.0.12.1');
      final tr = t.trace(t.byName('PC1')!, parseIp('10.0.3.10')!);
      expect(tr.error, 'Time to live exceeded');
    });

    test('dépannage : la passerelle de PC2 est fausse', () {
      final m = _mission('depannage');
      final t = m.build();
      final c = NetConsole(t);
      expect(m.done(t), isFalse);
      expect(
        c.run(t.byName('PC2')!, 'ping -c 1 10.0.1.10'),
        contains('Destination Host Unreachable'),
      );
      c.run(t.byName('PC2')!, 'ip route del default');
      c.run(t.byName('PC2')!, 'ip route add default via 10.0.2.1');
      expect(m.done(t), isTrue);
    });
  });

  group('console', () {
    test('commande inconnue et adresse déjà attribuée', () {
      final t = _mission('meme-reseau').build();
      final c = NetConsole(t);
      final pc1 = t.byName('PC1')!;
      expect(c.run(pc1, 'ifconfig'), contains('commande introuvable'));
      c.run(pc1, 'ip addr add 10.0.0.1/24 dev eth0');
      expect(
        c.run(pc1, 'ip addr add 10.0.0.2/24 dev eth0'),
        contains('Address already assigned'),
      );
      expect(c.run(pc1, 'ip a'), contains('inet 10.0.0.1/24'));
      expect(
        c.run(t.byName('SW1')!, 'bridge link'),
        contains('p1: relié à PC1/eth0'),
      );
    });

    test('câblage : ports libres et doublons', () {
      final t = NetTopology();
      final a = t.add(NetKind.pc), b = t.add(NetKind.pc), s = t.add(NetKind.sw);
      expect(t.connect(a.id, s.id), isNull);
      expect(t.connect(a.id, s.id), contains('déjà reliés'));
      expect(t.connect(a.id, b.id), contains('plus de port libre'));
      t.remove(s.id);
      expect(t.links, isEmpty);
    });
  });
}
