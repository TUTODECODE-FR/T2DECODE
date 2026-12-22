// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
//
// Missions de l'atelier réseau : une topologie de départ et un objectif
// vérifié par le moteur (vrai aller-retour), jamais par la saisie attendue.
import 'net_engine.dart';
import 'net_file.dart';

class NetMission {
  const NetMission({
    required this.id,
    required this.title,
    required this.goal,
    required this.courseId,
    required this.hints,
    required this.build,
    required this.done,
  });
  final String id;
  final String title;
  final String goal;

  /// Identifiant du cours .tdc qui enseigne la notion.
  final String courseId;
  final List<String> hints;
  final NetTopology Function() build;
  final bool Function(NetTopology) done;
}

/// Missions intégrées, écrites dans le format ouvert .tdcnet (le même que
/// celui produit par TDC Studio).
final List<NetMission> netMissions = [
  parseTdcnet(r'''
{
  "format": "tdcnet",
  "version": 1,
  "id": "meme-reseau",
  "title": "1. Deux postes, un switch",
  "goal": "Donnez une adresse à PC1 et à PC2 pour que PC1 réponde au ping de PC2.",
  "course": "ipv4-adressage-sous-reseaux",
  "hints": [
    "Dans la console de PC1 : ip addr add 192.168.1.10/24 dev eth0",
    "Les deux adresses doivent être dans le même réseau (même préfixe)."
  ],
  "devices": [
    {
      "name": "PC1",
      "kind": "pc",
      "x": 80,
      "y": 160
    },
    {
      "name": "SW1",
      "kind": "switch",
      "x": 360,
      "y": 160
    },
    {
      "name": "PC2",
      "kind": "pc",
      "x": 640,
      "y": 160
    }
  ],
  "links": [
    {
      "a": "PC1",
      "b": "SW1"
    },
    {
      "a": "SW1",
      "b": "PC2"
    }
  ],
  "check": [
    {
      "ping": [
        "PC1",
        "PC2"
      ]
    }
  ]
}
'''),
  parseTdcnet(r'''
{
  "format": "tdcnet",
  "version": 1,
  "id": "passerelle",
  "title": "2. Traverser un routeur",
  "goal": "R1 relie 10.0.1.0/24 et 10.0.2.0/24. Configurez PC1 et PC2 (adresse + passerelle) pour qu'ils se joignent à travers R1.",
  "course": "routage-ip",
  "hints": [
    "Regardez la table de R1 : ip route",
    "Sur PC1 : ip route add default via 10.0.1.1"
  ],
  "devices": [
    {
      "name": "PC1",
      "kind": "pc",
      "x": 60,
      "y": 160
    },
    {
      "name": "SW1",
      "kind": "switch",
      "x": 220,
      "y": 160
    },
    {
      "name": "R1",
      "kind": "router",
      "x": 380,
      "y": 160,
      "addr": {
        "eth0": "10.0.1.1/24",
        "eth1": "10.0.2.1/24"
      }
    },
    {
      "name": "SW2",
      "kind": "switch",
      "x": 540,
      "y": 160
    },
    {
      "name": "PC2",
      "kind": "pc",
      "x": 700,
      "y": 160
    }
  ],
  "links": [
    {
      "a": "PC1",
      "b": "SW1"
    },
    {
      "a": "SW1",
      "b": "R1"
    },
    {
      "a": "R1",
      "b": "SW2"
    },
    {
      "a": "SW2",
      "b": "PC2"
    }
  ],
  "check": [
    {
      "ping": [
        "PC1",
        "PC2"
      ]
    },
    {
      "via": [
        "PC1",
        "PC2",
        "R1"
      ]
    }
  ]
}
'''),
  parseTdcnet(r'''
{
  "format": "tdcnet",
  "version": 1,
  "id": "routes-statiques",
  "title": "3. Deux routeurs, routes statiques",
  "goal": "Les postes et les interfaces sont configurés, mais R1 ne connaît pas 10.0.3.0/24 et R2 ne connaît pas 10.0.1.0/24. Ajoutez les routes.",
  "course": "routage-ip",
  "hints": [
    "traceroute 10.0.3.10 depuis PC1 montre où le paquet s'arrête.",
    "Sur R1 : ip route add 10.0.3.0/24 via 10.0.12.2"
  ],
  "devices": [
    {
      "name": "PC1",
      "kind": "pc",
      "x": 60,
      "y": 160,
      "addr": {
        "eth0": "10.0.1.10/24"
      },
      "routes": [
        {
          "to": "default",
          "via": "10.0.1.1"
        }
      ]
    },
    {
      "name": "R1",
      "kind": "router",
      "x": 280,
      "y": 160,
      "addr": {
        "eth0": "10.0.1.1/24",
        "eth1": "10.0.12.1/30"
      }
    },
    {
      "name": "R2",
      "kind": "router",
      "x": 500,
      "y": 160,
      "addr": {
        "eth0": "10.0.12.2/30",
        "eth1": "10.0.3.1/24"
      }
    },
    {
      "name": "PC2",
      "kind": "pc",
      "x": 720,
      "y": 160,
      "addr": {
        "eth0": "10.0.3.10/24"
      },
      "routes": [
        {
          "to": "default",
          "via": "10.0.3.1"
        }
      ]
    }
  ],
  "links": [
    {
      "a": "PC1:eth0",
      "b": "R1:eth0"
    },
    {
      "a": "R1:eth1",
      "b": "R2:eth0"
    },
    {
      "a": "R2:eth1",
      "b": "PC2:eth0"
    }
  ],
  "check": [
    {
      "ping": [
        "PC1",
        "PC2"
      ]
    }
  ]
}
'''),
  parseTdcnet(r'''
{
  "format": "tdcnet",
  "version": 1,
  "id": "depannage",
  "title": "4. Dépannage",
  "goal": "Tout semble configuré, pourtant PC1 ne joint pas PC2. Trouvez la panne avec ping et traceroute, puis corrigez-la.",
  "course": "networking-fundamentals",
  "hints": [
    "Le paquet aller arrive-t-il ? Testez aussi depuis PC2.",
    "Comparez la passerelle de PC2 (ip route) aux adresses de R1."
  ],
  "devices": [
    {
      "name": "PC1",
      "kind": "pc",
      "x": 60,
      "y": 160,
      "addr": {
        "eth0": "10.0.1.10/24"
      },
      "routes": [
        {
          "to": "default",
          "via": "10.0.1.1"
        }
      ]
    },
    {
      "name": "SW1",
      "kind": "switch",
      "x": 220,
      "y": 160
    },
    {
      "name": "R1",
      "kind": "router",
      "x": 380,
      "y": 160,
      "addr": {
        "eth0": "10.0.1.1/24",
        "eth1": "10.0.2.1/24"
      }
    },
    {
      "name": "SW2",
      "kind": "switch",
      "x": 540,
      "y": 160
    },
    {
      "name": "PC2",
      "kind": "pc",
      "x": 700,
      "y": 160,
      "addr": {
        "eth0": "10.0.2.10/24"
      },
      "routes": [
        {
          "to": "default",
          "via": "10.0.2.254"
        }
      ]
    }
  ],
  "links": [
    {
      "a": "PC1",
      "b": "SW1"
    },
    {
      "a": "SW1",
      "b": "R1"
    },
    {
      "a": "R1",
      "b": "SW2"
    },
    {
      "a": "SW2",
      "b": "PC2"
    }
  ],
  "check": [
    {
      "ping": [
        "PC1",
        "PC2"
      ]
    }
  ]
}
'''),
];
