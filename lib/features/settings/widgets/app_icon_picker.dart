// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/services/app_icon_service.dart';
import '../../../core/theme/app_icon_variants.dart';
import '../../../core/widgets/restart_widget.dart';
import '../../../core/widgets/skeleton.dart';

/// Choix de l'icone de l'application, par groupes, avec apercu reel.
class AppIconPicker extends StatefulWidget {
  const AppIconPicker({super.key});

  @override
  State<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<AppIconPicker> {
  String? _selected;
  bool? _followSeason;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final String selected = await AppIconService.selectedVariant();
    final bool season = await AppIconService.followSeason();
    if (!mounted) {
      return;
    }
    setState(() {
      _selected = selected;
      _followSeason = season;
    });
  }

  String get _shown => _followSeason == true
      ? AppIconService.seasonalVariant()
      : (_selected ?? kDefaultIconVariant);

  Future<void> _choose(String key) async {
    if (_applying) {
      return;
    }
    setState(() {
      _applying = true;
      _selected = key;
      _followSeason = false;
    });
    final bool launcherChanged =
        await AppIconService.select(key, useSeason: false);
    if (!mounted) {
      return;
    }
    setState(() => _applying = false);
    await _proposeRestart(launcherChanged);
  }

  Future<void> _toggleSeason(bool value) async {
    setState(() {
      _applying = true;
      _followSeason = value;
    });
    final bool launcherChanged = await AppIconService.setFollowSeason(value);
    if (!mounted) {
      return;
    }
    setState(() => _applying = false);
    await _proposeRestart(launcherChanged);
  }

  /// L'icone du lanceur n'est pleinement prise en compte qu'apres relance :
  /// on le dit et on propose de redemarrer tout de suite.
  Future<void> _proposeRestart(bool launcherChanged) async {
    final String message = launcherChanged
        ? 'settings.app_icon.changed_launcher'.tr()
        : 'settings.app_icon.changed_in_app'.tr();
    final bool? redemarrer = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('settings.app_icon.restart_title'.tr()),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('settings.app_icon.restart_later'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('settings.app_icon.restart_now'.tr()),
          ),
        ],
      ),
    );
    if (redemarrer == true && mounted) {
      RestartWidget.restartApp(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_selected == null || _followSeason == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: SkeletonGrid(count: 8, itemSize: 64),
      );
    }
    final List<String> groups = <String>[];
    for (final AppIconVariant v in kAppIconVariants) {
      if (!groups.contains(v.groupKey)) {
        groups.add(v.groupKey);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('settings.app_icon.follow_season'.tr()),
                  Text(
                    'settings.app_icon.follow_season_hint'.tr(args: <String>[
                      AppIconService.variantFor(
                              AppIconService.seasonalVariant())
                          .labelKey
                          .tr(),
                    ]),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Switch(
              value: _followSeason!,
              onChanged: _applying ? null : _toggleSeason,
            ),
          ],
        ),
        for (final String g in groups) ...<Widget>[
          const SizedBox(height: 8),
          Text(g.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: <Widget>[
              for (final AppIconVariant v
                  in kAppIconVariants
                      .where((AppIconVariant v) => v.groupKey == g))
                _IconTile(
                  variant: v,
                  selected: v.key == _shown,
                  onTap: _applying ? null : () => _choose(v.key),
                ),
            ],
          ),
        ],
        if (!AppIconService.supportsLauncherChange) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            'settings.app_icon.platform_note'.tr(),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.variant,
    required this.selected,
    required this.onTap,
  });

  final AppIconVariant variant;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? accent : Colors.transparent,
                width: 3,
              ),
            ),
            padding: const EdgeInsets.all(2),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                variant.asset,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                // Rien d'affiche tant que l'image n'est pas prete serait un
                // trou dans la grille : on montre un squelette anime.
                frameBuilder: (BuildContext context, Widget child, int? frame,
                    bool wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) {
                    return child;
                  }
                  return const Skeleton.icon(size: 64);
                },
                errorBuilder: (_, __, ___) => Container(
                  width: 64,
                  height: 64,
                  color: variant.background,
                  alignment: Alignment.center,
                  child: Icon(Icons.image_not_supported_outlined,
                      color: variant.letters, size: 24),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 76,
            child: Text(
              variant.labelKey.tr(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
