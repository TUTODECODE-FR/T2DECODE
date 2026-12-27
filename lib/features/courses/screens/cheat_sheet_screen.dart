// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/core/widgets/skeleton.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';
import 'package:tutodecode/features/courses/data/cheat_sheet_repository.dart';

class CheatSheetEntry {
  final String command, description, category;
  final String? detailedExplanation;
  final String? iconName;
  final String? colorHex;
  final List<String>? options, examples, tableHeaders;
  final List<List<String>>? tableData;
  final int dangerLevel;

  CheatSheetEntry({
    required this.command,
    required this.description,
    required this.category,
    this.detailedExplanation,
    this.iconName,
    this.colorHex,
    this.options,
    this.examples,
    this.tableHeaders,
    this.tableData,
    this.dangerLevel = 1,
  });

  factory CheatSheetEntry.fromMap(Map<String, dynamic> m) {
    return CheatSheetEntry(
      command: m['command'] ?? '',
      description: m['description'] ?? '',
      category: m['category'] ?? '',
      detailedExplanation: m['detailedExplanation'],
      iconName: m['iconName'],
      colorHex: m['colorHex'],
      options: m['options'] != null ? List<String>.from(m['options']) : null,
      examples: m['examples'] != null ? List<String>.from(m['examples']) : null,
      tableHeaders: m['tableHeaders'] != null
          ? List<String>.from(m['tableHeaders'])
          : null,
      tableData: m['tableData'] != null
          ? (m['tableData'] as List)
              .map((row) => List<String>.from(row))
              .toList()
          : null,
      dangerLevel: m['dangerLevel'] ?? 1,
    );
  }
}

/// Display label of a category: a chip id or an entry's category value.
/// Ids and values stay the filter and data; unknown ones are shown raw.
String cheatSheetCategoryLabel(String id) {
  switch (id) {
    case 'TOUT':
      return 'cheat_sheets.category.all'.tr();
    case 'Red Team':
      return 'cheat_sheets.category.red_team'.tr();
    case 'Blue Team':
      return 'cheat_sheets.category.blue_team'.tr();
    case 'Admin Sys':
      return 'cheat_sheets.category.sysadmin'.tr();
    case 'Cloud':
      return 'cheat_sheets.category.cloud'.tr();
    case 'SÉCURITÉ':
      return 'cheat_sheets.category.security'.tr();
    case 'RÉSEAU':
      return 'cheat_sheets.category.network'.tr();
    case 'LINUX':
      return 'cheat_sheets.category.linux'.tr();
    case 'WINDOWS':
      return 'cheat_sheets.category.windows'.tr();
    case 'DOCKER':
      return 'cheat_sheets.category.docker'.tr();
    case 'GIT':
      return 'cheat_sheets.category.git'.tr();
    // Category values of the bundled cheat sheet assets.
    case 'Securite':
      return 'cheat_sheets.category.security_entry'.tr();
    case 'Reseau':
      return 'cheat_sheets.category.network_entry'.tr();
    case 'Git':
      return 'cheat_sheets.category.git_entry'.tr();
    case 'Texte':
      return 'cheat_sheets.category.text'.tr();
    case 'Diagnostic':
      return 'cheat_sheets.category.diagnostic'.tr();
    case 'DIAGNOSTIC':
      return 'cheat_sheets.category.diagnostic_caps'.tr();
    case 'DNS':
      return 'cheat_sheets.category.dns'.tr();
    case 'Web':
      return 'cheat_sheets.category.web'.tr();
    case 'Wireless':
      return 'cheat_sheets.category.wireless'.tr();
    case 'WIRELESS':
      return 'cheat_sheets.category.wireless_caps'.tr();
    case 'INTERFACE':
      return 'cheat_sheets.category.interface'.tr();
    case 'ROUTING':
      return 'cheat_sheets.category.routing'.tr();
    case 'PORTS':
      return 'cheat_sheets.category.ports'.tr();
    case 'SCAN':
      return 'cheat_sheets.category.scan'.tr();
    default:
      // User entries saved from a simulator carry their scenario name.
      return id;
  }
}

class CheatSheetScreen extends StatefulWidget {
  const CheatSheetScreen({super.key});
  @override
  State<CheatSheetScreen> createState() => _CheatSheetScreenState();
}

class _CheatSheetScreenState extends State<CheatSheetScreen> {
  String _filter = '';
  String _selectedCategory = 'TOUT';
  List<CheatSheetEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context
          .read<ShellProvider>()
          .updateShell(title: 'menu.cheat_sheets'.tr(), showBackButton: false);
    });
  }

  Future<void> _loadData() async {
    final data = await CheatSheetRepository.loadAll();
    if (mounted) {
      setState(() {
        _entries = data;
        _loading = false;
      });
      _handleArguments();
    }
  }

  void _handleArguments() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args =
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      if (args != null && args.containsKey('command')) {
        setState(() {
          _filter = args['command'] as String;
          if (args.containsKey('category')) {
            _selectedCategory = args['category'] as String;
          }
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      // Preference utilisateur : montrer la forme de ce qui arrive plutot
      // qu'une zone vide ou un simple rond qui tourne.
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonList(count: 6),
      );
    }
    final filtered = _entries.where((e) {
      final matchesSearch =
          e.command.toLowerCase().contains(_filter.toLowerCase()) ||
              e.description.toLowerCase().contains(_filter.toLowerCase());
      final matchesCat =
          _selectedCategory == 'TOUT' || e.category == _selectedCategory;
      return matchesSearch && matchesCat;
    }).toList();

    // Tri : commandes critiques (dangerLevel=3) en tête, puis par description
    filtered.sort((a, b) {
      if (b.dangerLevel != a.dangerLevel) {
        return b.dangerLevel.compareTo(a.dangerLevel);
      }
      return a.description.compareTo(b.description);
    });

    final critical = filtered.where((e) => e.dangerLevel == 3).toList();

    return Column(
      children: [
        _buildSearchAndFilters(),
        if (_filter.isEmpty &&
            _selectedCategory == 'TOUT' &&
            critical.isNotEmpty)
          _buildCriticalBanner(critical.length),
        Expanded(
          child: filtered.isEmpty
              ? TdcEmptyState(
                  icon: Icons.search_off, title: 'cheat_sheets.empty'.tr())
              : ListView.builder(
                  padding: const EdgeInsets.all(24),
                  itemCount: filtered.length,
                  itemBuilder: (context, i) => TdcFadeSlide(
                    delay: Duration(milliseconds: i * 25),
                    child: _card(filtered[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildCriticalBanner(int count) {
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: TdcColors.warning.withValues(alpha: 0.08),
        borderRadius: TdcRadius.md,
        border: Border.all(color: TdcColors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: TdcColors.warning, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'cheat_sheets.critical_banner'.plural(count),
              style: const TextStyle(
                  color: TdcColors.warning,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters() {
    final categories = [
      'TOUT',
      'Red Team',
      'Blue Team',
      'Admin Sys',
      'Cloud',
      'SÉCURITÉ',
      'LINUX',
      'WINDOWS',
      'DOCKER',
      'RÉSEAU',
      'GIT'
    ];
    final totalEntries = _entries.length;
    final filteredCount = _entries.where((e) {
      final matchesSearch = _filter.isEmpty ||
          e.command.toLowerCase().contains(_filter.toLowerCase()) ||
          e.description.toLowerCase().contains(_filter.toLowerCase());
      final matchesCat =
          _selectedCategory == 'TOUT' || e.category == _selectedCategory;
      return matchesSearch && matchesCat;
    }).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: TdcColors.surface.withValues(alpha: 0.3),
        border: const Border(bottom: BorderSide(color: TdcColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stats header
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$filteredCount',
                    style: const TextStyle(
                        color: TdcColors.accent,
                        fontSize: 18,
                        fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'cheat_sheets.total'.plural(totalEntries),
                    style: const TextStyle(
                        color: TdcColors.textMuted, fontSize: 12),
                  ),
                ],
              ),
              // Légende danger level
              _DangerLegend(level: 1, label: 'cheat_sheets.danger.normal'.tr()),
              _DangerLegend(
                  level: 2, label: 'cheat_sheets.danger.caution'.tr()),
              _DangerLegend(
                  level: 3, label: 'cheat_sheets.danger.critical'.tr()),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            onChanged: (v) => setState(() => _filter = v),
            decoration: InputDecoration(
              hintText: 'cheat_sheets.search_hint'.tr(),
              prefixIcon: const Icon(Icons.search, size: 18),
              filled: true,
              fillColor: TdcColors.bg,
              border: const OutlineInputBorder(
                  borderRadius: TdcRadius.md, borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: categories.map((cat) {
                final isSel = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(cheatSheetCategoryLabel(cat),
                        style: const TextStyle(fontSize: 11)),
                    selected: isSel,
                    onSelected: (v) => setState(() => _selectedCategory = cat),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(CheatSheetEntry e) {
    final color = _getColor(e);
    final dangerColor = e.dangerLevel == 3
        ? TdcColors.warning
        : e.dangerLevel == 2
            ? TdcColors.info
            : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        decoration: BoxDecoration(
          color: TdcColors.surface,
          borderRadius: TdcRadius.lg,
          border: Border.all(
            color: dangerColor != null
                ? dangerColor.withValues(alpha: 0.3)
                : TdcColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            )
          ],
        ),
        child: ClipRRect(
          borderRadius: TdcRadius.lg,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => Navigator.pushNamed(context, '/cheat-sheets/details',
                  arguments: e),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: color, width: 4)),
                ),
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: TdcRadius.md,
                      ),
                      child: Icon(_getIcon(e), color: color, size: 22),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _HighlightText(
                                  text: e.description,
                                  highlight: _filter,
                                  style: const TextStyle(
                                    color: TdcColors.textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              if (dangerColor != null) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: dangerColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                        color:
                                            dangerColor.withValues(alpha: 0.3)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        e.dangerLevel == 3
                                            ? Icons.warning_amber_rounded
                                            : Icons.info_outline,
                                        size: 11,
                                        color: dangerColor,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        e.dangerLevel == 3
                                            ? 'cheat_sheets.danger.critical'
                                                .tr()
                                            : 'cheat_sheets.danger.caution'
                                                .tr(),
                                        style: TextStyle(
                                          color: dangerColor,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: TdcColors.bg,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color:
                                      TdcColors.border.withValues(alpha: 0.5)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.chevron_right,
                                    size: 13, color: TdcColors.accent),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: _HighlightText(
                                    text: e.command,
                                    highlight: _filter,
                                    style: const TextStyle(
                                      color: TdcColors.textMuted,
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Catégorie pill
                          const SizedBox(height: 6),
                          Text(
                            cheatSheetCategoryLabel(e.category),
                            style: TextStyle(
                              color: color.withValues(alpha: 0.7),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _CopyButton(text: e.command),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _getColor(CheatSheetEntry e) {
    if (e.colorHex != null && e.colorHex!.isNotEmpty) {
      final hex = e.colorHex!.replaceAll('#', '');
      try {
        return Color(int.parse('FF$hex', radix: 16));
      } catch (_) {}
    }
    switch (e.category) {
      case 'WINDOWS':
        return TdcColors.info;
      case 'MAC':
        return const Color(0xFF999999);
      case 'LINUX':
        return TdcColors.warning;
      case 'DOCKER':
        return TdcColors.info;
      case 'RÉSEAU':
        return TdcColors.success;
      case 'GIT':
        return TdcColors.warning;
      case 'SÉCURITÉ':
        return TdcColors.warning;
      default:
        return TdcColors.accent;
    }
  }

  IconData _getIcon(CheatSheetEntry e) {
    if (e.iconName != null && e.iconName!.isNotEmpty) {
      switch (e.iconName) {
        case 'security':
          return Icons.security;
        case 'terminal':
          return Icons.terminal;
        case 'cloud':
          return Icons.cloud;
        case 'dns':
          return Icons.dns;
        case 'lock':
          return Icons.lock;
        case 'api':
          return Icons.api;
        case 'bug_report':
          return Icons.bug_report;
        case 'admin_panel_settings':
          return Icons.admin_panel_settings;
        case 'storage':
          return Icons.storage;
        case 'network':
          return Icons.network_check;
        case 'search':
          return Icons.search;
      }
    }
    switch (e.category) {
      case 'WINDOWS':
        return Icons.window;
      case 'MAC':
        return Icons.apple;
      case 'LINUX':
        return Icons.terminal;
      case 'DOCKER':
        return Icons.directions_boat;
      case 'RÉSEAU':
        return Icons.lan;
      case 'GIT':
        return Icons.merge_type;
      case 'SÉCURITÉ':
        return Icons.security;
      default:
        return Icons.code;
    }
  }
}

class _DangerLegend extends StatelessWidget {
  final int level;
  final String label;
  const _DangerLegend({required this.level, required this.label});

  Color get _color {
    switch (level) {
      case 3:
        return TdcColors.warning;
      case 2:
        return TdcColors.info;
      default:
        return TdcColors.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(
                color: _color, fontSize: 10, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _CopyButton extends StatefulWidget {
  final String text;
  const _CopyButton({required this.text});

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(_copied ? Icons.check : Icons.copy_rounded,
          size: 18, color: _copied ? TdcColors.success : TdcColors.textMuted),
      onPressed: () {
        Clipboard.setData(ClipboardData(text: widget.text));
        setState(() => _copied = true);
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _copied = false);
        });
      },
      tooltip: 'cheat_sheets.copy'.tr(),
    );
  }
}

class _HighlightText extends StatelessWidget {
  final String text;
  final String highlight;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;

  const _HighlightText(
      {required this.text,
      required this.highlight,
      required this.style,
      this.maxLines,
      this.overflow});

  @override
  Widget build(BuildContext context) {
    if (highlight.isEmpty ||
        !text.toLowerCase().contains(highlight.toLowerCase())) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }

    final String lowText = text.toLowerCase();
    final String lowHighlight = highlight.toLowerCase();
    final List<TextSpan> spans = [];
    int start = 0;
    int indexOfHighlight;

    while ((indexOfHighlight = lowText.indexOf(lowHighlight, start)) != -1) {
      if (indexOfHighlight > start) {
        spans.add(TextSpan(text: text.substring(start, indexOfHighlight)));
      }
      spans.add(TextSpan(
        text: text.substring(
            indexOfHighlight, indexOfHighlight + highlight.length),
        style: TextStyle(
            backgroundColor: TdcColors.accent.withValues(alpha: 0.3),
            color: Colors.white),
      ));
      start = indexOfHighlight + highlight.length;
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }

    return RichText(
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
      text: TextSpan(style: style, children: spans),
    );
  }
}
