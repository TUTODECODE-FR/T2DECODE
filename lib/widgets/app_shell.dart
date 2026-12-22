// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// ============================================================
// app_shell.dart — Coquille responsive persistante
// ── Desktop : sidebar fixe à gauche + contenu
// ── Tablet  : sidebar escamotable (drawer) + contenu plein
// ── Mobile  : drawer + BottomNavigationBar
// ============================================================

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:heroicons_flutter/heroicons_flutter.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/tdc_icons.dart';
import '../core/widgets/tdc_feedback.dart';
import '../core/widgets/tdc_mascot.dart';
import '../core/widgets/tdc_states.dart';
import '../core/widgets/tdc_transitions.dart';
import '../core/widgets/tdc_widgets.dart';
import '../core/responsive/responsive.dart';
import '../features/courses/providers/courses_provider.dart';
import '../features/ghost_ai/providers/ai_tutor_provider.dart';
import '../features/tools/providers/phantom_provider.dart';
import '../core/providers/shell_provider.dart';
import '../core/navigation/nav_keys.dart';
import '../core/providers/search_provider.dart';
import '../core/providers/settings_provider.dart';
import '../features/tools/tool_catalog.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

const String _menuHome = 'menu.home';

class _AppShellState extends State<AppShell> {
  static final Map<String, String> _toolRouteNames = buildToolBreadcrumbMap();

  @override
  void initState() {
    super.initState();
  }

  // ── Items de navigation ───────────────────────────────────
  // Note: Icônes harmonisées (smart_toy pour IA partout)
  List<_NavItem> get _navItems => [
        _NavItem(HeroiconsOutline.home, _menuHome.tr(), '/',
            activeIcon: HeroiconsSolid.home,
            subtitle: 'shell.nav.home'.tr(),
            sidebarLabel: 'shell.sidebar_label.home'.tr()),
        _NavItem(
            HeroiconsOutline.wrenchScrewdriver, 'menu.tools'.tr(), '/tools',
            activeIcon: HeroiconsSolid.wrenchScrewdriver,
            subtitle: 'shell.nav.tools'.tr(),
            sidebarLabel: 'shell.sidebar_label.tools'.tr()),
        _NavItem(HeroiconsOutline.documentText, 'menu.cheat_sheets'.tr(),
            '/cheat-sheets',
            activeIcon: HeroiconsSolid.documentText,
            subtitle: 'shell.nav.cheat_sheets'.tr(),
            sidebarLabel: 'shell.sidebar_label.cheat_sheets'.tr()),
        _NavItem(HeroiconsOutline.globeAlt, 'menu.netkit'.tr(), '/netkit',
            activeIcon: HeroiconsSolid.globeAlt,
            subtitle: 'shell.nav.netkit'.tr(),
            sidebarLabel: 'shell.sidebar_label.netkit'.tr()),
        _NavItem(
          HeroiconsOutline.cpuChip,
          'menu.ai_chat'.tr(),
          '/ai',
          activeIcon: HeroiconsSolid.cpuChip,
          subtitle: 'shell.nav.ai_chat'.tr(),
          sidebarLabel: 'shell.sidebar_label.ai_chat'.tr(),
          trailing: Consumer<AiTutorProvider>(
            builder: (context, ai, _) => _aiDot(ai),
          ),
        ),
        _NavItem(HeroiconsOutline.cog6Tooth, 'menu.settings'.tr(), '/settings',
            activeIcon: HeroiconsSolid.cog6Tooth,
            subtitle: 'shell.nav.settings'.tr(),
            sidebarLabel: 'shell.sidebar_label.settings'.tr()),
        _NavItem(HeroiconsOutline.map, 'menu.roadmap'.tr(), '/roadmap',
            activeIcon: HeroiconsSolid.map,
            subtitle: 'shell.nav.roadmap'.tr(),
            sidebarLabel: 'shell.sidebar_label.roadmap'.tr()),
        _NavItem(HeroiconsOutline.beaker, 'menu.lab'.tr(), '/lab',
            activeIcon: HeroiconsSolid.beaker,
            subtitle: 'shell.nav.lab'.tr(),
            sidebarLabel: 'shell.sidebar_label.lab'.tr()),
        _NavItem(HeroiconsOutline.share, 'menu.t2net'.tr(), '/t2net',
            activeIcon: HeroiconsSolid.share,
            subtitle: 'shell.nav.t2net'.tr(),
            sidebarLabel: 'shell.sidebar_label.t2net'.tr()),
        _NavItem(HeroiconsOutline.signal, 'menu.ghost_link'.tr(), '/ghost-link',
            activeIcon: HeroiconsSolid.signal,
            subtitle: 'shell.nav.ghost_link'.tr(),
            sidebarLabel: 'shell.sidebar_label.ghost_link'.tr()),
        _NavItem(Icons.storefront, 'menu.marketplace'.tr(), '/marketplace',
            subtitle: 'shell.nav.marketplace'.tr(),
            sidebarLabel: 'shell.sidebar_label.marketplace'.tr()),
        _NavItem(
          HeroiconsOutline.commandLine,
          'menu.phantom'.tr(),
          '/phantom',
          activeIcon: HeroiconsSolid.commandLine,
          subtitle: 'shell.nav.phantom'.tr(),
          sidebarLabel: 'shell.sidebar_label.phantom'.tr(),
          trailing: Consumer<PhantomProvider>(
            builder: (context, phantom, _) => _phantomDot(phantom),
          ),
        ),
      ];

  // ── Petites icônes de statut IA ───────────────────────────
  Widget _aiDot(AiTutorProvider ai) {
    if (!ai.hasCheckedOllama) {
      return const SizedBox(
        width: 8,
        height: 8,
        child: CircularProgressIndicator(
            strokeWidth: 1.5, color: TdcColors.textMuted),
      );
    }
    return Tooltip(
      message: ai.isConnected
          ? 'shell.status.ai_connected'.tr()
          : 'shell.status.ai_offline'.tr(),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: ai.isConnected ? TdcColors.info : TdcColors.textMuted,
        ),
      ),
    );
  }

  Widget _phantomDot(PhantomProvider phantom) {
    if (!phantom.hasChecked) {
      return const SizedBox(
        width: 8,
        height: 8,
        child: CircularProgressIndicator(
            strokeWidth: 1.5, color: TdcColors.textMuted),
      );
    }
    return Tooltip(
      message: phantom.isRunning
          ? 'shell.status.phantom_running'.tr()
          : 'shell.status.phantom_ready'.tr(),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: phantom.isRunning ? TdcColors.success : TdcColors.textMuted,
        ),
      ),
    );
  }

  Widget _buildBreadcrumbs(BuildContext context, String activeRoute) {
    final Map<String, String> routeNames = {
      '/': _menuHome.tr(),
      '/tools': 'menu.tools'.tr(),
      ..._toolRouteNames,
      '/cheat-sheets': 'menu.cheat_sheets'.tr(),
      '/netkit': 'menu.netkit'.tr(),
      '/ai': 'menu.ai_chat'.tr(),
      '/ai-config': 'shell.breadcrumb.ai_config'.tr(),
      '/roadmap': 'menu.roadmap'.tr(),
      '/lab': 'menu.lab'.tr(),
      '/t2net': 'menu.t2net'.tr(),
      '/dashboard': 'shell.breadcrumb.dashboard'.tr(),
      '/chapter': 'shell.breadcrumb.course'.tr(),
      '/settings': 'menu.settings'.tr(),
    };

    final items = routeNames.entries
        .where((e) => activeRoute.startsWith(e.key) && e.key != '/')
        .toList();

    items.sort((a, b) => a.key.length.compareTo(b.key.length));

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('TUTODECODE',
            style: TextStyle(
                color: TdcColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2)),
        _crumbSeparator(),
        GestureDetector(
          onTap: () => AppNavigator.pushReplacementNamed('/'),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Text(_menuHome.tr(),
                style: const TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
          ),
        ),
        if (items.isNotEmpty)
          ...items.map((item) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _crumbSeparator(),
                  MouseRegion(
                    cursor: item.key == activeRoute
                        ? SystemMouseCursors.basic
                        : SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        if (item.key != activeRoute) {
                          AppNavigator.pushNamed(item.key);
                        }
                      },
                      child: Text(item.value,
                          style: TextStyle(
                            color: item.key == activeRoute
                                ? TdcColors.accent
                                : TdcColors.textSecondary,
                            fontSize: 13,
                            fontWeight: item.key == activeRoute
                                ? FontWeight.bold
                                : FontWeight.w500,
                          )),
                    ),
                  ),
                ],
              )),
      ],
    );
  }

  Widget _crumbSeparator() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: TdcSpacing.sm),
        child: Text('/',
            style: TextStyle(
                color: TdcColors.textMuted.withValues(alpha: 0.6),
                fontSize: 13)),
      );

  @override
  Widget build(BuildContext context) {
    return Consumer3<ShellProvider, CoursesProvider, SettingsProvider>(
      builder: (context, shell, courses, settings, _) {
        return ResponsiveBuilder(
          builder: (ctx, type) {
            if (type.isDesktop) return _buildDesktop(ctx, shell, settings);
            if (type.isTablet) return _buildTablet(ctx, shell, settings);
            return _buildMobile(ctx, shell, settings);
          },
        );
      },
    );
  }

  Widget _buildDesktop(
      BuildContext context, ShellProvider shell, SettingsProvider settings) {
    return Scaffold(
      backgroundColor: TdcColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildDesktopHeader(context, shell, settings),
            Expanded(
              child: Row(
                children: [
                  _buildSidebar(context,
                      width: 240, activeRoute: shell.activeRoute),
                  Expanded(child: widget.child),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopHeader(
      BuildContext context, ShellProvider shell, SettingsProvider settings) {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: TdcColors.bg,
        border: Border(bottom: BorderSide(color: TdcColors.border, width: 1)),
      ),
      child: Row(
        children: [
          if (shell.showBackButton) ...[
            IconButton(
              icon: const Icon(HeroiconsOutline.arrowLeft,
                  color: TdcColors.accent, size: TdcIconSize.active),
              onPressed: shell.onBack ?? () => AppNavigator.pop(),
              tooltip: 'shell.action.back'.tr(),
            ),
            const SizedBox(width: 8),
          ],
          _buildBreadcrumbs(context, shell.activeRoute),
          const Spacer(),
          _buildGlobalSearchTrigger(context),
          const SizedBox(width: 16),
          if (settings.zeroNetworkMode) _networkOffChip(),
          if (shell.actions != null) ...shell.actions!,
        ],
      ),
    );
  }

  Widget _buildGlobalSearchTrigger(BuildContext context) {
    return Container(
      width: 200,
      height: 36,
      decoration: BoxDecoration(
        color: TdcColors.surfaceAlt,
        borderRadius: TdcRadius.md,
        border: Border.all(color: TdcColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showGlobalSearch(context),
          borderRadius: TdcRadius.md,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                const Icon(TdcIcons.search,
                    size: TdcIconSize.badge, color: TdcColors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('shell.search.trigger'.tr(),
                        style: const TextStyle(
                            color: TdcColors.textMuted, fontSize: 13))),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(
                    color: TdcColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: TdcColors.border),
                  ),
                  child: Text('shell.search.shortcut'.tr(),
                      style: const TextStyle(
                          color: TdcColors.textMuted,
                          fontSize: 9,
                          fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showGlobalSearch(BuildContext context) {
    final search = context.read<SearchProvider>();
    if (!search.ready) {
      final courses = context.read<CoursesProvider>();
      search.init(courses);
    }

    final ctx = AppNavigator.key.currentContext ?? context;
    showGeneralDialog(
      context: ctx,
      barrierDismissible: true,
      barrierLabel: 'Fermer la recherche',
      barrierColor: Colors.black54,
      transitionDuration: TdcMotion.base,
      pageBuilder: (context, _, __) => _GlobalSearchDialog(navItems: _navItems),
      transitionBuilder: (context, animation, _, child) =>
          TdcSlideFade(animation: animation, child: child),
    );
  }

  Widget _buildTablet(
      BuildContext context, ShellProvider shell, SettingsProvider settings) {
    return Scaffold(
      backgroundColor: TdcColors.bg,
      drawer: Drawer(
        backgroundColor: TdcColors.surface,
        width: 260,
        child: SafeArea(
            child: _buildSidebar(context,
                width: 260,
                insideDrawer: true,
                activeRoute: shell.activeRoute)),
      ),
      appBar: _buildAppBar(context, shell, showMenuButton: true),
      body: SafeArea(child: widget.child),
    );
  }

  Widget _buildMobile(
      BuildContext context, ShellProvider shell, SettingsProvider settings) {
    final mobileItems = _navItems.take(4).toList();
    final activeIndex =
        mobileItems.indexWhere((i) => i.route == shell.activeRoute);

    return Scaffold(
      backgroundColor: TdcColors.bg,
      drawer: Drawer(
        backgroundColor: TdcColors.surface,
        child: SafeArea(
            child: _buildSidebar(context,
                width: double.infinity,
                insideDrawer: true,
                activeRoute: shell.activeRoute)),
      ),
      appBar: _buildAppBar(context, shell, showMenuButton: true),
      body: SafeArea(child: widget.child),
      bottomNavigationBar:
          _buildBottomNav(context, mobileItems, activeIndex, shell.activeRoute),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, ShellProvider shell,
      {bool showMenuButton = false}) {
    return AppBar(
      backgroundColor: TdcColors.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      leading: showMenuButton
          ? Builder(
              builder: (context) => IconButton(
                icon: const Icon(HeroiconsOutline.bars3,
                    color: TdcColors.textPrimary),
                onPressed: () => Scaffold.of(context).openDrawer(),
                tooltip: 'shell.action.menu'.tr(),
              ),
            )
          : null,
      title: Row(children: [
        if (shell.showBackButton)
          IconButton(
            icon: const Icon(HeroiconsOutline.arrowLeft,
                color: TdcColors.accent, size: TdcIconSize.active),
            tooltip: 'Retour',
            onPressed: shell.onBack ?? () => AppNavigator.pop(),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        if (shell.showBackButton) const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
              TextSpan(children: [
                const TextSpan(
                    text: 'TUTODECODE / ',
                    style: TextStyle(
                        color: TdcColors.textMuted,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                        letterSpacing: 0.8)),
                TextSpan(text: shell.title),
              ]),
              style: const TextStyle(
                color: TdcColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ]),
      actions: [
        IconButton(
          icon: const Icon(TdcIcons.search, color: TdcColors.textPrimary),
          onPressed: () => _showGlobalSearch(context),
          tooltip: 'shell.action.search'.tr(),
        ),
        if (shell.actions != null) ...shell.actions!,
        if (context.read<SettingsProvider>().zeroNetworkMode)
          _networkOffAction(),
        const SizedBox(width: 8),
      ],
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, color: TdcColors.border),
      ),
    );
  }

  Widget _networkOffChip() {
    return Container(
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: TdcColors.infoDim,
        borderRadius: TdcRadius.sm,
        border: Border.all(color: TdcColors.info.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(TdcIcons.offline,
              size: TdcIconSize.badge, color: TdcColors.info),
          const SizedBox(width: 6),
          Text('shell.status.network_off'.tr(),
              style: const TextStyle(
                  color: TdcColors.info,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _networkOffAction() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Tooltip(
        message: 'shell.status.zero_network_on'.tr(),
        child: const Icon(TdcIcons.offline, color: TdcColors.info),
      ),
    );
  }

  Widget _buildBottomNav(BuildContext context, List<_NavItem> items,
      int activeIndex, String activeRoute) {
    return Container(
      decoration: BoxDecoration(
        color: TdcColors.surface,
        border: const Border(top: BorderSide(color: TdcColors.border)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF95A7BB).withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: items.asMap().entries.map((e) {
            final item = e.value;
            final isActive = item.route == activeRoute;
            return Expanded(
              child: InkWell(
                onTap: () {
                  if (activeRoute != item.route) {
                    if (item.route == '/') {
                      context.read<ShellProvider>().updateShell(
                            title: 'home.title'.tr(),
                            showBackButton: false,
                            actions: [],
                            activeRoute: '/',
                          );
                      AppNavigator.state?.popUntil((route) => route.isFirst);
                    } else {
                      AppNavigator.state?.pushNamedAndRemoveUntil(
                          item.route, (route) => route.isFirst);
                    }
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item.iconFor(active: isActive),
                          size: 22,
                          color: isActive
                              ? TdcColors.accent
                              : TdcColors.textMuted),
                      const SizedBox(height: 4),
                      Text(item.label,
                          style: TextStyle(
                            fontSize: 10,
                            color: isActive
                                ? TdcColors.accent
                                : TdcColors.textMuted,
                            fontWeight:
                                isActive ? FontWeight.bold : FontWeight.normal,
                          )),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context,
      {required double width,
      bool insideDrawer = false,
      required String activeRoute}) {
    return Consumer<CoursesProvider>(
      builder: (context, prov, _) {
        return Container(
          width: width,
          height: double.infinity,
          decoration: BoxDecoration(
            color: TdcColors.bg,
            border: insideDrawer
                ? null
                : const Border(right: BorderSide(color: TdcColors.border)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(TdcSpacing.md,
                              TdcSpacing.lg, TdcSpacing.md, TdcSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Image.asset('assets/logo.png',
                                    width: 32, height: 32),
                                const SizedBox(width: TdcSpacing.sm),
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(children: [
                                      const TextSpan(
                                          text: 'TUTODECODE',
                                          style: TextStyle(
                                              color: TdcColors.textPrimary)),
                                      TextSpan(
                                          text: ' / ${'app.title'.tr()}',
                                          style: const TextStyle(
                                              color: TdcColors.textMuted)),
                                    ]),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 11,
                                      letterSpacing: 0.4,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ]),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color:
                                      TdcColors.accent.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: TdcColors.accent
                                          .withValues(alpha: 0.3)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(HeroiconsMini.shieldCheck,
                                        size: 12, color: TdcColors.accent),
                                    const SizedBox(width: 6),
                                    Text(
                                      'shell.sidebar.badge'.tr(),
                                      style: const TextStyle(
                                        color: TdcColors.accent,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: TdcSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('shell.sidebar.progress'.tr(),
                                      style: const TextStyle(
                                          color: TdcColors.textMuted,
                                          fontSize: 10,
                                          letterSpacing: 1.4,
                                          fontWeight: FontWeight.w700)),
                                  Text(
                                      '${(prov.overallProgress * 100).toInt()}%',
                                      style: const TextStyle(
                                          color: TdcColors.accent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(0),
                                child: LinearProgressIndicator(
                                  value: prov.overallProgress,
                                  minHeight: 4,
                                  backgroundColor: TdcColors.surfaceAlt,
                                  valueColor: const AlwaysStoppedAnimation(
                                      TdcColors.accent),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                  'shell.sidebar.chapters'.plural(
                                      prov.totalChaptersCount,
                                      namedArgs: {
                                        'done': '${prov.completedCount}'
                                      },
                                      name: 'total'),
                                  style: const TextStyle(
                                      color: TdcColors.textMuted,
                                      fontSize: 10)),
                            ],
                          ),
                        ),
                        const SizedBox(height: TdcSpacing.lg),
                        const Divider(color: TdcColors.border, height: 1),
                        const SizedBox(height: TdcSpacing.sm),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _navItems
                              .map((item) => _buildNavItem(
                                  context, item, insideDrawer, activeRoute))
                              .toList(),
                        ),
                        const Spacer(),
                        const Divider(color: TdcColors.border, height: 1),
                        Padding(
                          padding: const EdgeInsets.all(TdcSpacing.md),
                          child: InkWell(
                            onTap: () {
                              if (insideDrawer) Navigator.pop(context);
                              AppNavigator.pushNamed('/ai-config');
                            },
                            borderRadius: TdcRadius.sm,
                            child: Container(
                              padding: const EdgeInsets.all(TdcSpacing.sm + 2),
                              decoration: BoxDecoration(
                                color: TdcColors.surfaceAlt,
                                borderRadius: TdcRadius.sm,
                                border: Border.all(color: TdcColors.border),
                              ),
                              child: Row(children: [
                                Consumer<AiTutorProvider>(
                                  builder: (context, ai, _) => Icon(
                                    TdcIcons.localAi,
                                    size: 16,
                                    color: ai.isConnected
                                        ? TdcColors.info
                                        : TdcColors.textMuted,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Consumer<AiTutorProvider>(
                                    builder: (context, ai, _) => Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          !ai.hasCheckedOllama
                                              ? 'shell.ai.checking'.tr()
                                              : (ai.isConnected
                                                  ? 'shell.ai.ready'.tr()
                                                  : 'shell.ai.optional'.tr()),
                                          style: const TextStyle(
                                              color: TdcColors.textPrimary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600),
                                        ),
                                        Text(
                                          ai.isConnected
                                              ? 'shell.ai.models'.plural(
                                                  ai.availableModels.length)
                                              : 'shell.ai.configure'.tr(),
                                          style: const TextStyle(
                                              color: TdcColors.textMuted,
                                              fontSize: 10),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildNavItem(BuildContext context, _NavItem item, bool insideDrawer,
      String activeRoute) {
    final isActive = (item.route == '/' && activeRoute == '/') ||
        (item.route != '/' && activeRoute.startsWith(item.route));
    return _HoverNavItem(
      item: item,
      isActive: isActive,
      insideDrawer: insideDrawer,
      onTap: () {
        if (insideDrawer && Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        if (activeRoute != item.route) {
          if (item.route == '/') {
            AppNavigator.pushReplacementNamed('/');
          } else {
            AppNavigator.pushNamed(item.route);
          }
        }
      },
    );
  }
}

class _NavItem {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final String route;
  final String? subtitle;
  final Widget? trailing;
  // Sidebar text, written in capitals in each locale's value (no
  // toUpperCase() on translated text).
  final String sidebarLabel;
  const _NavItem(this.icon, this.label, this.route,
      {this.activeIcon,
      this.subtitle,
      this.trailing,
      required this.sidebarLabel});

  IconData iconFor({required bool active}) =>
      active ? (activeIcon ?? icon) : icon;
}

class _HoverNavItem extends StatefulWidget {
  final _NavItem item;
  final bool isActive;
  final bool insideDrawer;
  final VoidCallback onTap;

  const _HoverNavItem(
      {required this.item,
      required this.isActive,
      this.insideDrawer = false,
      required this.onTap});

  @override
  State<_HoverNavItem> createState() => _HoverNavItemState();
}

class _HoverNavItemState extends State<_HoverNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isActive = widget.isActive;
    return Tooltip(
      message: widget.item.subtitle != null
          ? '${widget.item.label} — ${widget.item.subtitle}'
          : widget.item.label,
      waitDuration: const Duration(milliseconds: 800),
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: TdcSpacing.sm, vertical: 2),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onTap: widget.onTap,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: TdcMotion.of(context, TdcMotion.fast),
              curve: TdcMotion.curve,
              decoration: BoxDecoration(
                color: _hovered ? TdcColors.surfaceAlt : Colors.transparent,
                borderRadius: TdcRadius.sm,
                border: Border.all(
                  color: isActive
                      ? TdcColors.borderAccent
                      : _hovered
                          ? TdcColors.border
                          : Colors.transparent,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: TdcSpacing.md, vertical: TdcSpacing.sm + 2),
                child: Row(children: [
                  Icon(
                    widget.item.iconFor(active: isActive),
                    size: 18,
                    color: isActive
                        ? TdcColors.accent
                        : _hovered
                            ? TdcColors.textPrimary
                            : TdcColors.textSecondary,
                  ),
                  const SizedBox(width: TdcSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.item.sidebarLabel,
                          style: TextStyle(
                            color: isActive
                                ? TdcColors.accent
                                : _hovered
                                    ? TdcColors.textPrimary
                                    : TdcColors.textSecondary,
                            fontSize: 11,
                            fontWeight:
                                isActive ? FontWeight.bold : FontWeight.w600,
                            letterSpacing: 0.6,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (widget.item.subtitle != null) ...[
                          const SizedBox(height: 1),
                          Text(
                            widget.item.subtitle!,
                            style: const TextStyle(
                              color: TdcColors.textMuted,
                              fontSize: 9,
                              height: 1.1,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.item.trailing != null) widget.item.trailing!,
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlobalSearchDialog extends StatefulWidget {
  final List<_NavItem> navItems;
  const _GlobalSearchDialog({required this.navItems});

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  String _query = '';
  Timer? _debounceTimer;
  final _controller = TextEditingController();

  /// Clickable starting points when there is nothing to show yet.
  static const _starters = ['chmod', 'CIDR', 'SSH', 'pare-feu', 'hash'];

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _searchFor(String q) {
    _debounceTimer?.cancel();
    _controller.value = TextEditingValue(
        text: q, selection: TextSelection.collapsed(offset: q.length));
    setState(() => _query = q);
  }

  List<TdcSuggestion> get _starterSuggestions =>
      [for (final q in _starters) TdcSuggestion(q, () => _searchFor(q))];

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        setState(() {
          _query = val;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final courses = context.read<CoursesProvider>();

    final filteredPages = widget.navItems
        .where((i) => i.label.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    final docs = (_query.isNotEmpty && search.ready)
        ? search.search(_query)
        : const <SearchResult>[];

    return Dialog(
      // The Material behind the result rows, so their ink stays visible.
      backgroundColor: TdcColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: TdcRadius.lg),
      child: Container(
        width: 600,
        decoration: BoxDecoration(
          borderRadius: TdcRadius.lg,
          border: Border.all(color: TdcColors.borderAccent),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _controller,
                autofocus: true,
                style: const TextStyle(color: TdcColors.textPrimary),
                onChanged: _onSearchChanged,
                onSubmitted: (value) => search.recordQuery(value),
                decoration: InputDecoration(
                  hintText: 'shell.search.hint'.tr(),
                  prefixIcon:
                      const Icon(TdcIcons.search, color: TdcColors.accent),
                  border: InputBorder.none,
                ),
              ),
            ),
            const Divider(height: 1),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 500),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    if (_query.isEmpty && search.favorites.isNotEmpty) ...[
                      _sectionHeader('shell.search.favorites'.tr()),
                      ...search.favorites.take(8).map((id) {
                        final doc = search.docById(id);
                        if (doc == null) return const SizedBox.shrink();
                        return _buildDocRow(
                          context,
                          SearchResult(doc: doc, score: 1.0, favorite: true),
                          courses,
                          search,
                        );
                      }),
                    ],
                    if (_query.isEmpty && search.history.isNotEmpty) ...[
                      _sectionHeader('shell.search.history'.tr()),
                      ...search.history.take(8).map((q) => _buildResultRow(
                            icon: HeroiconsOutline.clock,
                            title: q,
                            subtitle: 'shell.search.run'.tr(),
                            onTap: () {
                              search.recordQuery(q);
                              _searchFor(q);
                            },
                          )),
                    ],
                    if (_query.isNotEmpty && filteredPages.isNotEmpty) ...[
                      _sectionHeader('shell.search.pages'.tr()),
                      ...filteredPages.map((item) => _buildResultRow(
                            icon: item.icon,
                            title: item.label,
                            subtitle: item.subtitle ?? item.route,
                            onTap: () {
                              AppNavigator.pop();
                              AppNavigator.pushNamed(item.route);
                            },
                          )),
                    ],
                    if (_query.isNotEmpty && docs.isNotEmpty) ...[
                      _sectionHeader('shell.search.results'.tr()),
                      for (var i = 0; i < docs.length; i++)
                        TdcStaggered(
                          key: ValueKey('${_query}_${docs[i].doc.id}'),
                          index: i,
                          child:
                              _buildDocRow(context, docs[i], courses, search),
                        ),
                    ],
                    if (_query.isNotEmpty && !search.ready)
                      Padding(
                        padding: const EdgeInsets.all(TdcSpacing.md),
                        child: TdcSkeleton.lines(count: 4),
                      ),
                    if (_query.isEmpty &&
                        search.favorites.isEmpty &&
                        search.history.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(TdcSpacing.lg),
                        child: TdcEmptyState(
                          pose: TdcMascotPose.scan,
                          title: 'shell.search.empty_title'.tr(),
                          subtitle: 'shell.search.empty_subtitle'.tr(),
                          suggestions: _starterSuggestions,
                        ),
                      ),
                    if (_query.isNotEmpty &&
                        search.ready &&
                        filteredPages.isEmpty &&
                        docs.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(TdcSpacing.lg),
                        child: TdcEmptyState(
                          pose: TdcMascotPose.scan,
                          title: 'shell.search.no_results'
                              .tr(namedArgs: {'query': _query}),
                          subtitle: 'shell.search.no_results_hint'.tr(),
                          suggestions: _starterSuggestions,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(title,
          style: const TextStyle(
              color: TdcColors.accent,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1)),
    );
  }

  Widget _buildResultRow(
      {required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap}) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(
            color: TdcColors.surfaceAlt, borderRadius: TdcRadius.sm),
        child: Icon(icon, size: 16, color: TdcColors.textSecondary),
      ),
      title: Text(title,
          style: const TextStyle(color: TdcColors.textPrimary, fontSize: 14)),
      subtitle: Text(subtitle,
          style: const TextStyle(color: TdcColors.textMuted, fontSize: 11)),
      onTap: onTap,
    );
  }

  // Search document kind id -> display label; unknown ids are shown raw.
  String _kindLabel(String kind) {
    switch (kind) {
      case SearchDocKind.course:
        return 'shell.search.kind_course'.tr();
      case SearchDocKind.chapter:
        return 'shell.search.kind_chapter'.tr();
      case SearchDocKind.cheat:
        return 'shell.search.kind_cheat'.tr();
      default:
        return kind.toUpperCase();
    }
  }

  Widget _buildDocRow(BuildContext context, SearchResult r,
      CoursesProvider courses, SearchProvider search) {
    final kind = r.doc.kind;
    final icon = kind == SearchDocKind.chapter
        ? HeroiconsOutline.bookOpen
        : (kind == SearchDocKind.course
            ? HeroiconsOutline.rectangleStack
            : HeroiconsOutline.commandLine);

    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(
            color: TdcColors.surfaceAlt, borderRadius: TdcRadius.sm),
        child: Icon(icon, size: 16, color: TdcColors.textSecondary),
      ),
      title: Text(r.doc.title,
          style: const TextStyle(color: TdcColors.textPrimary, fontSize: 14)),
      subtitle: Text(_kindLabel(kind),
          style: const TextStyle(color: TdcColors.textMuted, fontSize: 11)),
      trailing: IconButton(
        tooltip: r.favorite
            ? 'shell.search.unfavorite'.tr()
            : 'shell.search.favorite'.tr(),
        icon: Icon(r.favorite ? HeroiconsSolid.star : HeroiconsOutline.star,
            color: r.favorite ? TdcColors.warning : TdcColors.textMuted,
            size: 18),
        onPressed: () {
          final id = r.doc.id;
          final added = !r.favorite;
          search.toggleFavorite(id);
          tdcHaptic();
          TdcToast.undoable(
              context,
              added
                  ? 'shell.search.favorite_added'.tr()
                  : 'shell.search.favorite_removed'.tr(),
              onUndo: () => search.toggleFavorite(id));
        },
      ),
      onTap: () {
        search.recordQuery(r.doc.title);
        AppNavigator.pop();
        final route = r.doc.nav['route'];
        if (route == '/chapter') {
          final courseId = r.doc.nav['courseId'];
          final chapterId = r.doc.nav['chapterId'];
          if (courseId != null && courses.courses.isNotEmpty) {
            final course = courses.courses.firstWhere((c) => c.id == courseId,
                orElse: () => courses.courses.first);
            final chId = chapterId ??
                (course.chapters.isNotEmpty ? course.chapters.first.id : '');
            if (chId.isNotEmpty) courses.selectChapter(course.id, chId);
          }
          AppNavigator.pushNamed('/chapter');
          return;
        }
        if (route != null) {
          AppNavigator.pushNamed(route, arguments: r.doc.nav);
        }
      },
    );
  }
}
