// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// Feature: marketplace — UI
// Cours .tdc de la communauté publiés sur cours.t2c, accessibles via T2C Phantom.

import 'package:flutter/material.dart';

import '../../core/widgets/skeleton.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/services/module_service.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';

import 'marketplace_service.dart';

class MarketplaceScreen extends StatefulWidget {
  /// Injectable pour les tests.
  final MarketplaceService Function(int port)? serviceFactory;
  final Future<void> Function(String tdc)? installer;

  const MarketplaceScreen({super.key, this.serviceFactory, this.installer});

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  List<MarketplaceEntry>? _entries;
  String? _error;
  bool _loading = false;
  final Set<String> _installing = {};
  final Set<String> _installed = {};
  int? _loadedPort;

  MarketplaceService _service(int port) =>
      widget.serviceFactory?.call(port) ?? MarketplaceService(proxyPort: port);

  Future<void> _refresh(int port) async {
    setState(() {
      _loading = true;
      _error = null;
      _loadedPort = port;
    });
    try {
      final entries = await _service(port).fetchIndex();
      if (!mounted) return;
      setState(() => _entries = entries);
    } on MarketplaceException catch (e) {
      if (!mounted) return;
      setState(() {
        _entries = null;
        _error = e.message;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _install(MarketplaceEntry e, int port) async {
    setState(() => _installing.add(e.id));
    final messenger = ScaffoldMessenger.of(context);
    final courses = context.read<CoursesProvider?>();
    try {
      final tdc = await _service(port).download(e);
      final clash = MarketplaceService.builtinCollision(
          tdc, courses?.courses ?? const <Course>[]);
      if (clash != null) {
        throw MarketplaceException(
            "ce cours reprend l'id d'un cours intégré (« $clash ») : refusé.");
      }
      if (widget.installer != null) {
        await widget.installer!(tdc);
      } else {
        await ModuleService().importModuleContent(tdc);
        await courses?.reload();
      }
      if (!mounted) return;
      setState(() => _installed.add(e.id));
      messenger.showSnackBar(SnackBar(
        backgroundColor: TdcColors.success,
        content: Text('« ${e.title} » ajouté à tes cours.',
            style: const TextStyle(color: Colors.black)),
      ));
    } catch (err) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        backgroundColor: TdcColors.danger,
        content: Text('Installation impossible : $err',
            style: const TextStyle(color: Colors.black)),
      ));
    } finally {
      if (mounted) setState(() => _installing.remove(e.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final port = settings.phantomProxyPort;
    final blocked = settings.zeroNetworkMode || settings.offlineMode;
    final active = settings.marketplaceEnabled && !blocked;
    if (active && !_loading && _loadedPort != port) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh(port);
      });
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Marketplace communautaire',
            style: TextStyle(
                color: TdcColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text(
          'Cours .tdc publiés par la communauté sur cours.t2c. Contenu NON VÉRIFIÉ : '
          "le catalogue n'est pas signé, rien ne garantit l'auteur ni le contenu. "
          "Relis un cours avant de t'y fier et n'exécute jamais une commande sans "
          "la comprendre. Accès uniquement via T2C Phantom : sans Phantom, "
          "rien ne sort de ton appareil.",
          style: TextStyle(color: TdcColors.textSecondary, height: 1.4),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          key: const Key('marketplace-toggle'),
          contentPadding: EdgeInsets.zero,
          value: settings.marketplaceEnabled,
          onChanged: blocked
              ? null
              : (v) {
                  _loadedPort = null;
                  settings.setMarketplaceEnabled(v);
                },
          title: const Text('Activer la marketplace (via T2C Phantom)',
              style: TextStyle(color: TdcColors.textPrimary)),
          subtitle: Text(
              blocked
                  ? 'Indisponible : mode hors-ligne ou « zéro réseau » activé.'
                  : 'Proxy Phantom : 127.0.0.1:$port',
              style: const TextStyle(color: TdcColors.textSecondary)),
        ),
        const Divider(color: TdcColors.border),
        if (!active)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Text(
              'Marketplace désactivée. Active-la ci-dessus si T2C Phantom est installé.',
              style: TextStyle(color: TdcColors.textSecondary),
            ),
          )
        else ...[
          Row(children: [
            Expanded(
              child: Text(
                _loading
                    ? 'Connexion à cours.t2c…'
                    : _error != null
                        ? 'Hors ligne'
                        : '${_entries?.length ?? 0} cours disponibles',
                style: const TextStyle(color: TdcColors.textSecondary),
              ),
            ),
            IconButton(
              tooltip: 'Actualiser',
              icon: const Icon(Icons.refresh, color: TdcColors.textSecondary),
              onPressed: _loading ? null : () => _refresh(port),
            ),
          ]),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: TdcColors.warningDim,
                  borderRadius: BorderRadius.circular(8)),
              child: Text(_error!,
                  style: const TextStyle(color: TdcColors.warning)),
            ),
          if (_loading && _entries == null) const SkeletonList(count: 3),
          for (final e in _entries ?? const <MarketplaceEntry>[])
            _entryCard(e, port),
        ],
      ],
    );
  }

  Widget _entryCard(MarketplaceEntry e, int port) {
    final busy = _installing.contains(e.id);
    final done = _installed.contains(e.id);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TdcColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: TdcColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(e.title,
                style: const TextStyle(
                    color: TdcColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15)),
          ),
          _badge(e.official),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            e.author,
            if (e.level.isNotEmpty) e.level,
            if (e.category.isNotEmpty) e.category,
            '${(e.size / 1024).ceil()} Ko',
          ].join(' · '),
          style: const TextStyle(color: TdcColors.textSecondary, fontSize: 12),
        ),
        if (e.description.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(e.description,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(color: TdcColors.textSecondary, height: 1.4)),
        ],
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            key: Key('install-${e.id}'),
            onPressed: busy || done ? null : () => _install(e, port),
            icon: Icon(done ? Icons.check : Icons.download, size: 18),
            label: Text(done
                ? 'Installé'
                : busy
                    ? 'Installation…'
                    : 'Installer'),
          ),
        ),
      ]),
    );
  }

  Widget _badge(bool official) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: TdcColors.infoDim,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          // Le catalogue n'est pas signé : aucun badge officiel, jamais.
          'Communauté · non vérifié',
          style: TextStyle(
              color: TdcColors.info, fontSize: 11, fontWeight: FontWeight.w600),
        ),
      );
}
