// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
//
// Atelier réseau : topologie à glisser-déposer, une console par appareil,
// missions vérifiées par le moteur et reliées aux cours.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/navigation/nav_keys.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';

import 'net_engine.dart';
import 'net_file.dart';
import 'net_missions.dart';

const double _nodeSize = 64;

class NetLabScreen extends StatefulWidget {
  const NetLabScreen({super.key, this.shellTitle});

  /// Titre de l'en-tête quand l'atelier est ouvert seul (route /t2net) ;
  /// null quand il est intégré à T2C LAB, qui gère l'en-tête.
  final String? shellTitle;

  @override
  State<NetLabScreen> createState() => _NetLabScreenState();
}

class _NetLabScreenState extends State<NetLabScreen> {
  NetMission? _mission = netMissions.first;
  late NetTopology _topo;
  late NetConsole _console;
  String? _selected;
  String? _linkFrom;
  bool _linkMode = false;
  bool _done = false;
  int _hints = 0;
  final Map<String, List<String>> _logs = {};

  /// Schémas .tdcnet ouverts pendant la session (TDC Studio, exports).
  final List<NetMission> _imported = [];
  List<NetMission> get _all => [...netMissions, ..._imported];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load(_mission);
    final title = widget.shellTitle;
    if (title != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<ShellProvider>().updateShell(
          title: title,
          showBackButton: false,
          actions: [],
        );
      });
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _load(NetMission? m) {
    _mission = m;
    _topo = m?.build() ?? NetTopology();
    _console = NetConsole(_topo);
    _logs.clear();
    _hints = 0;
    _linkFrom = null;
    _linkMode = false;
    _selected = _topo.devices.isEmpty ? null : _topo.devices.keys.first;
    _done = m?.done(_topo) ?? false;
  }

  void _snack(String msg) => ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _open() async {
    final r = await FilePicker.platform.pickFiles(withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    try {
      var m = parseTdcnet(utf8.decode(bytes));
      if (_all.any((x) => x.id == m.id)) {
        m = NetMission(
          id: '${m.id}-${_imported.length + 1}',
          title: m.title,
          goal: m.goal,
          courseId: m.courseId,
          hints: m.hints,
          build: m.build,
          done: m.done,
        );
      }
      setState(() {
        _imported.add(m);
        _load(m);
      });
    } on TdcnetException catch (e) {
      _snack(e.toString());
    } on FormatException {
      _snack('Ce fichier n\'est pas du texte UTF-8.');
    }
  }

  Future<void> _export() async {
    final bytes = utf8.encode(exportTdcnet(_topo, mission: _mission));
    final name = '${_mission?.id ?? 'topologie'}.tdcnet';
    final path = await FilePicker.platform.saveFile(
      fileName: name,
      bytes: Uint8List.fromList(bytes),
    );
    if (path == null) return;
    // Sur ordinateur, le sélecteur renvoie seulement le chemin choisi.
    if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
      try {
        await File(path).writeAsBytes(bytes);
      } on FileSystemException catch (e) {
        _snack('Écriture impossible : ${e.message}');
        return;
      }
    }
    _snack('Schéma enregistré : $path');
  }

  void _refreshGoal() => _done = _mission?.done(_topo) ?? false;

  void _add(NetKind kind) {
    final n = _topo.devices.length;
    setState(() {
      final d = _topo.add(kind,
          x: 40.0 + (n % 5) * 140, y: 40.0 + ((n ~/ 5) % 3) * 110);
      _selected = d.id;
      _refreshGoal();
    });
  }

  void _tapNode(String id) {
    if (!_linkMode) {
      setState(() => _selected = id);
      return;
    }
    if (_linkFrom == null) {
      setState(() => _linkFrom = id);
      return;
    }
    final err = _topo.connect(_linkFrom!, id);
    setState(() {
      _linkFrom = null;
      _refreshGoal();
    });
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  void _deleteSelected() {
    final id = _selected;
    if (id == null) return;
    setState(() {
      _topo.remove(id);
      _logs.remove(id);
      _selected = _topo.devices.isEmpty ? null : _topo.devices.keys.first;
      _refreshGoal();
    });
  }

  void _run() {
    final d = _topo.devices[_selected];
    final line = _input.text.trim();
    if (d == null || line.isEmpty) return;
    _input.clear();
    setState(() {
      final log = _logs.putIfAbsent(d.id, () => []);
      if (line == 'clear') {
        log.clear();
      } else {
        log.add('${d.name}\$ $line');
        final out = _console.run(d, line);
        if (out.isNotEmpty) log.add(out);
      }
      _refreshGoal();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _openCourse(String courseId) {
    final prov = context.read<CoursesProvider>();
    for (final c in prov.courses) {
      if (c.id == courseId && c.chapters.isNotEmpty) {
        prov.selectChapter(c.id, c.chapters.first.id);
        AppNavigator.pushNamed('/chapter');
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canvas = _buildCanvas();
    final console = _buildConsole();
    final top = <Widget>[
      _buildHeader(),
      const SizedBox(height: 12),
      if (_mission != null) _buildMission(_mission!),
      const SizedBox(height: 12),
      _buildToolbar(),
      const SizedBox(height: 8),
    ];
    return Container(
      color: TdcColors.surfaceElevated,
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 900
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...top,
                  Expanded(
                    child: Row(children: [
                      Expanded(flex: 3, child: canvas),
                      const SizedBox(width: 12),
                      Expanded(flex: 2, child: console),
                    ]),
                  ),
                ],
              )
            // Téléphone : tout défile, la zone et la console gardent une
            // hauteur utilisable quelle que soit la taille de la mission.
            : ListView(children: [
                ...top,
                SizedBox(height: 380, child: canvas),
                const SizedBox(height: 8),
                SizedBox(height: 340, child: console),
              ]),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const Icon(Icons.hub, color: TdcColors.network, size: 24),
        const SizedBox(width: 12),
        const Expanded(
          child: Text('T2NET',
              style: TextStyle(
                  color: TdcColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold)),
        ),
        Flexible(
          flex: 2,
          child: DropdownButton<String>(
            key: const Key('netlab-mission'),
            isExpanded: true,
            value: _mission?.id ?? '',
            dropdownColor: TdcColors.surfaceAlt,
            style: const TextStyle(color: TdcColors.textPrimary, fontSize: 13),
            items: [
              const DropdownMenuItem(value: '', child: Text('Topologie libre')),
              for (final m in _all)
                DropdownMenuItem(
                  value: m.id,
                  child: Text(m.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => _load(id == null || id.isEmpty
                ? null
                : _all.firstWhere((m) => m.id == id))),
          ),
        ),
        IconButton(
          key: const Key('netlab-open'),
          tooltip: 'Ouvrir un schéma .tdcnet',
          icon: const Icon(Icons.folder_open, color: TdcColors.textSecondary),
          onPressed: _open,
        ),
        IconButton(
          key: const Key('netlab-export'),
          tooltip: 'Exporter la topologie (.tdcnet)',
          icon: const Icon(Icons.save_alt, color: TdcColors.textSecondary),
          onPressed: _export,
        ),
      ],
    );
  }

  Widget _buildMission(NetMission m) {
    final course = context
        .watch<CoursesProvider>()
        .courses
        .where((c) => c.id == m.courseId)
        .toList();
    final color = _done ? TdcColors.success : TdcColors.warning;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TdcColors.surfaceAlt,
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(_done ? Icons.check_circle : Icons.flag,
                color: color, size: 18),
            const SizedBox(width: 8),
            Text(_done ? 'Objectif atteint' : 'Objectif',
                key: const Key('netlab-status'),
                style: TextStyle(color: color, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 6),
          Text(m.goal, style: const TextStyle(color: TdcColors.textSecondary)),
          for (final h in m.hints.take(_hints))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Indice : $h',
                  style: const TextStyle(
                      color: TdcColors.textMuted, fontSize: 12)),
            ),
          Wrap(spacing: 8, children: [
            if (_hints < m.hints.length)
              TextButton(
                  onPressed: () => setState(() => _hints++),
                  child: const Text('Indice')),
            if (course.isNotEmpty)
              TextButton.icon(
                onPressed: () => _openCourse(m.courseId),
                icon: const Icon(Icons.menu_book, size: 16),
                label: Text('Cours : ${course.first.title}'),
              ),
          ]),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _toolButton(Icons.computer, 'PC', () => _add(NetKind.pc)),
        _toolButton(Icons.device_hub, 'Switch', () => _add(NetKind.sw)),
        _toolButton(Icons.router, 'Routeur', () => _add(NetKind.router)),
        FilterChip(
          key: const Key('netlab-link'),
          selected: _linkMode,
          label: Text(_linkMode
              ? (_linkFrom == null
                  ? 'Câble : choisir le 1er appareil'
                  : 'Câble : choisir le 2e appareil')
              : 'Câble'),
          avatar: const Icon(Icons.cable, size: 16),
          onSelected: (v) => setState(() {
            _linkMode = v;
            _linkFrom = null;
          }),
        ),
        _toolButton(Icons.delete_outline, 'Supprimer', _deleteSelected),
      ],
    );
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap) =>
      OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label),
      );

  Widget _buildCanvas() {
    return Container(
      decoration: BoxDecoration(
        color: TdcColors.surface,
        border: Border.all(color: TdcColors.border),
      ),
      child: LayoutBuilder(builder: (context, box) {
        // Garde chaque appareil (et son étiquette) visible quand la zone est
        // plus étroite que la topologie prévue ; les câbles suivent d.x/d.y.
        final maxX = box.maxWidth - _nodeSize - 56;
        final maxY = box.maxHeight - _nodeSize - 40;
        for (final d in _topo.devices.values) {
          if (maxX > 0 && d.x > maxX) d.x = maxX;
          if (maxY > 0 && d.y > maxY) d.y = maxY;
        }
        return ClipRect(
          child: Stack(children: [
            Positioned.fill(
              child: CustomPaint(painter: _LinkPainter(_topo)),
            ),
            for (final d in _topo.devices.values) _buildNode(d, box),
          ]),
        );
      }),
    );
  }

  Widget _buildNode(NetDevice d, BoxConstraints box) {
    final selected = d.id == _selected || d.id == _linkFrom;
    final icon = d.kind == NetKind.pc
        ? Icons.computer
        : d.kind == NetKind.sw
            ? Icons.device_hub
            : Icons.router;
    final addrs = d.ifaces.where((i) => i.addr != null).map((i) => '${i.addr}');
    return Positioned(
      left: d.x,
      top: d.y,
      child: GestureDetector(
        key: Key('netlab-node-${d.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _tapNode(d.id),
        onPanUpdate: (u) => setState(() {
          d.x = (d.x + u.delta.dx).clamp(0, box.maxWidth - _nodeSize);
          d.y = (d.y + u.delta.dy).clamp(0, box.maxHeight - _nodeSize);
        }),
        child: SizedBox(
          width: _nodeSize + 56,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: _nodeSize,
                height: _nodeSize - 16,
                decoration: BoxDecoration(
                  color: TdcColors.surfaceAlt,
                  border: Border.all(
                      color: selected ? TdcColors.network : TdcColors.border,
                      width: selected ? 2 : 1),
                ),
                child: Icon(icon, color: TdcColors.textPrimary),
              ),
              Text(d.name,
                  style: const TextStyle(
                      color: TdcColors.textPrimary, fontSize: 12)),
              for (final a in addrs)
                Text(a,
                    style: const TextStyle(
                        color: TdcColors.textMuted, fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConsole() {
    final d = _topo.devices[_selected];
    final log = d == null ? const <String>[] : (_logs[d.id] ?? const []);
    return Container(
      decoration: BoxDecoration(
        color: TdcColors.bg,
        border: Border.all(color: TdcColors.border),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              d == null
                  ? 'Ajoutez un appareil pour ouvrir sa console.'
                  : 'Console de ${d.name} — help pour les commandes',
              style: const TextStyle(color: TdcColors.textMuted, fontSize: 12)),
          const Divider(color: TdcColors.border),
          Expanded(
            child: ListView(
              controller: _scroll,
              children: [
                for (final l in log)
                  SelectableText(l,
                      style: TdcType.mono.copyWith(
                          color: TdcColors.textSecondary, fontSize: 12)),
              ],
            ),
          ),
          TextField(
            key: const Key('netlab-input'),
            controller: _input,
            enabled: d != null,
            style: TdcType.mono
                .copyWith(color: TdcColors.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              prefixText: d == null ? null : '${d.name}\$ ',
              hintText: 'ip addr add 192.168.1.10/24 dev eth0',
            ),
            onSubmitted: (_) => _run(),
          ),
        ],
      ),
    );
  }
}

class _LinkPainter extends CustomPainter {
  _LinkPainter(this.topo);
  final NetTopology topo;

  @override
  void paint(Canvas canvas, Size size) {
    final up = Paint()
      ..color = TdcColors.network
      ..strokeWidth = 2;
    const half = Offset(_nodeSize / 2, (_nodeSize - 16) / 2);
    for (final l in topo.links) {
      final a = topo.devices[l.devA], b = topo.devices[l.devB];
      if (a == null || b == null) continue;
      final pa = Offset(a.x, a.y) + half, pb = Offset(b.x, b.y) + half;
      canvas.drawLine(pa, pb, up);
      _label(canvas, pa + (pb - pa) * 0.2, l.ifA);
      _label(canvas, pa + (pb - pa) * 0.8, l.ifB);
    }
  }

  void _label(Canvas canvas, Offset at, String text) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: const TextStyle(color: TdcColors.textMuted, fontSize: 10)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height + 2));
  }

  // La topologie est modifiée en place : on repeint à chaque reconstruction.
  @override
  bool shouldRepaint(covariant _LinkPainter old) => true;
}
