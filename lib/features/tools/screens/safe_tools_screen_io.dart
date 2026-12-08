// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/providers/settings_provider.dart';
import 'package:tutodecode/core/services/storage_service.dart';
import 'package:tutodecode/core/services/tool_log_service.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';

class SafeToolsScreen extends StatefulWidget {
  const SafeToolsScreen({super.key});

  @override
  State<SafeToolsScreen> createState() => _SafeToolsScreenState();
}

class _SafeToolsScreenState extends State<SafeToolsScreen> {
  final _storage = StorageService();
  final _logs = ToolLogService();

  Map<String, bool> _perms = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadPerms();
  }

  Future<void> _loadPerms() async {
    final p = await _storage.getToolPermissions();
    if (!mounted) return;
    setState(() {
      _perms = p;
      _loading = false;
    });
  }

  bool _allowed(String id, {bool defaultValue = true}) =>
      _perms[id] ?? defaultValue;

  Future<void> _setAllowed(String id, bool value) async {
    final next = {..._perms, id: value};
    setState(() => _perms = next);
    await _storage.setToolPermissions(next);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return TdcPageWrapper(
      child: _loading
          ? const Center(
              child: CircularProgressIndicator(color: TdcColors.accent))
          : ListView(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'tools.safe_tools.title'.tr(),
                        style: const TextStyle(
                            color: TdcColors.textPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (settings.zeroNetworkMode)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: TdcColors.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: TdcColors.danger.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.wifi_off,
                                size: 14, color: TdcColors.danger),
                            const SizedBox(width: 6),
                            Text('tools.safe_tools.network_off'.tr(),
                                style: const TextStyle(
                                    color: TdcColors.danger,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'tools.safe_tools.intro'.tr(),
                  style: const TextStyle(
                      color: TdcColors.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 20),
                _section(
                  title: 'tools.safe_tools.permissions'.tr(),
                  children: [
                    _permSwitch(
                        'net_info',
                        'tools.safe_tools.perm_network'.tr(),
                        'tools.safe_tools.perm_network_desc'.tr(),
                        Icons.lan),
                    _permSwitch(
                        'device_info',
                        'tools.safe_tools.perm_system'.tr(),
                        'tools.safe_tools.perm_system_desc'.tr(),
                        Icons.memory),
                    _permSwitch(
                        'storage_scan',
                        'tools.safe_tools.perm_storage'.tr(),
                        'tools.safe_tools.perm_storage_desc'.tr(),
                        Icons.storage),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await _logs.clear();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content:
                                Text('tools.safe_tools.logs_cleared'.tr())));
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text('tools.safe_tools.clear_logs'.tr()),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _section(
                  title: 'menu.tools'.tr(),
                  children: [
                    _toolTile(
                      id: 'net_info',
                      title: 'tools.safe_tools.net_diag'.tr(),
                      subtitle: 'tools.safe_tools.net_diag_desc'.tr(),
                      icon: Icons.network_check,
                      onRun: _allowed('net_info') ? _runNetworkDiag : null,
                    ),
                    _toolTile(
                      id: 'device_info',
                      title: 'tools.safe_tools.device_info'.tr(),
                      subtitle: 'tools.safe_tools.device_info_desc'.tr(),
                      icon: Icons.info_outline,
                      onRun: _allowed('device_info') ? _runDeviceInfo : null,
                    ),
                    _toolTile(
                      id: 'storage_scan',
                      title: 'tools.safe_tools.storage'.tr(),
                      subtitle: 'tools.safe_tools.storage_desc'.tr(),
                      icon: Icons.folder_open,
                      onRun: _allowed('storage_scan') ? _runStorageScan : null,
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _section({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TdcColors.surface,
        borderRadius: TdcRadius.lg,
        border: Border.all(color: TdcColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  color: TdcColors.textPrimary, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _permSwitch(String id, String title, String subtitle, IconData icon) {
    return SwitchListTile.adaptive(
      value: _allowed(id),
      onChanged: (v) => _setAllowed(id, v),
      title: Row(
        children: [
          Icon(icon, size: 18, color: TdcColors.accent),
          const SizedBox(width: 10),
          Expanded(
              child: Text(title,
                  style: const TextStyle(color: TdcColors.textPrimary))),
        ],
      ),
      subtitle:
          Text(subtitle, style: const TextStyle(color: TdcColors.textMuted)),
      activeThumbColor: TdcColors.accent,
    );
  }

  Widget _toolTile({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    required Future<void> Function()? onRun,
  }) {
    return ListTile(
      leading: Icon(icon, color: TdcColors.accent),
      title: Text(title, style: const TextStyle(color: TdcColors.textPrimary)),
      subtitle:
          Text(subtitle, style: const TextStyle(color: TdcColors.textMuted)),
      trailing: ElevatedButton(
        onPressed: onRun,
        child: Text('tools.safe_tools.run'.tr()),
      ),
    );
  }

  Future<void> _runNetworkDiag() async {
    await _logs.log(toolId: 'net_info', action: 'run');
    final conn = await Connectivity().checkConnectivity();
    final info = NetworkInfo();

    String? wifiIp;
    String? wifiName;
    try {
      wifiIp = await info.getWifiIP();
      wifiName = await info.getWifiName();
    } catch (_) {}

    await _logs.log(toolId: 'net_info', action: 'result', meta: {
      'connectivity': conn.map((e) => e.name).toList(),
      if (wifiIp != null) 'wifiIP': wifiIp,
      if (wifiName != null) 'wifiName': wifiName,
    });

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title: Text('tools.safe_tools.net_diag'.tr(),
            style: const TextStyle(color: TdcColors.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'tools.safe_tools.connectivity'.tr(namedArgs: {
                  'types':
                      conn.map((e) => _connectivityLabel(e.name)).join(', ')
                }),
                style: const TextStyle(color: TdcColors.textSecondary)),
            if (wifiName != null)
              Text('tools.safe_tools.wifi'.tr(namedArgs: {'name': wifiName}),
                  style: const TextStyle(color: TdcColors.textSecondary)),
            if (wifiIp != null)
              Text('tools.safe_tools.ip'.tr(namedArgs: {'ip': wifiIp}),
                  style: const TextStyle(color: TdcColors.textSecondary)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('tools.safe_tools.close'.tr())),
        ],
      ),
    );
  }

  Future<void> _runDeviceInfo() async {
    await _logs.log(toolId: 'device_info', action: 'run');
    final di = DeviceInfoPlugin();
    final Map<String, dynamic> out = {};
    try {
      if (kIsWeb) {
        final web = await di.webBrowserInfo;
        out.addAll({
          'browser': web.browserName.name,
          'platform': web.platform,
        });
      } else if (Platform.isAndroid) {
        final a = await di.androidInfo;
        out.addAll(
            {'model': a.model, 'brand': a.brand, 'sdkInt': a.version.sdkInt});
      } else if (Platform.isIOS) {
        final i = await di.iosInfo;
        out.addAll({
          'model': i.utsname.machine,
          'system': i.systemName,
          'version': i.systemVersion
        });
      } else if (Platform.isMacOS) {
        final m = await di.macOsInfo;
        out.addAll({'model': m.model, 'os': m.osRelease, 'arch': m.arch});
      } else if (Platform.isWindows) {
        final w = await di.windowsInfo;
        out.addAll(
            {'computerName': w.computerName, 'buildNumber': w.buildNumber});
      } else if (Platform.isLinux) {
        final l = await di.linuxInfo;
        out.addAll({'name': l.name, 'version': l.version, 'id': l.id});
      }
    } catch (_) {}

    await _logs.log(toolId: 'device_info', action: 'result', meta: out);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title: Text('tools.safe_tools.device_info'.tr(),
            style: const TextStyle(color: TdcColors.textPrimary)),
        content: Text(
            out.entries
                .map((e) => '${_fieldLabel(e.key)}: ${e.value}')
                .join('\n'),
            style: const TextStyle(color: TdcColors.textSecondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('tools.safe_tools.close'.tr())),
        ],
      ),
    );
  }

  Future<void> _runStorageScan() async {
    await _logs.log(toolId: 'storage_scan', action: 'run');
    final docs = await getApplicationDocumentsDirectory();
    final modules = Directory('${docs.path}/TUTODECODE_Modules');
    final backups = Directory('${docs.path}/TUTODECODE_ModuleBackups');
    final snapshots = Directory('${docs.path}/TUTODECODE_Snapshots');

    final sizes = <String, int>{
      'modules': await _dirSize(modules),
      'backups': await _dirSize(backups),
      'snapshots': await _dirSize(snapshots),
    };
    await _logs.log(toolId: 'storage_scan', action: 'result', meta: sizes);

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title: Text('tools.safe_tools.storage'.tr(),
            style: const TextStyle(color: TdcColors.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'tools.safe_tools.size_modules'.tr(
                    namedArgs: {'size': _prettyBytes(sizes['modules'] ?? 0)}),
                style: const TextStyle(color: TdcColors.textSecondary)),
            Text(
                'tools.safe_tools.size_backups'.tr(
                    namedArgs: {'size': _prettyBytes(sizes['backups'] ?? 0)}),
                style: const TextStyle(color: TdcColors.textSecondary)),
            Text(
                'tools.safe_tools.size_snapshots'.tr(
                    namedArgs: {'size': _prettyBytes(sizes['snapshots'] ?? 0)}),
                style: const TextStyle(color: TdcColors.textSecondary)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('tools.safe_tools.close'.tr())),
        ],
      ),
    );
  }

  Future<int> _dirSize(Directory dir) async {
    try {
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is File) {
          try {
            total += await e.length();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  String _prettyBytes(int bytes) {
    const units = [
      'tools.safe_tools.unit_b',
      'tools.safe_tools.unit_kb',
      'tools.safe_tools.unit_mb',
      'tools.safe_tools.unit_gb',
    ];
    var b = bytes.toDouble();
    var u = 0;
    while (b >= 1024 && u < units.length - 1) {
      b /= 1024;
      u++;
    }
    return '${b.toStringAsFixed(1)} ${units[u].tr()}';
  }
}

// Connectivity types and device-info fields are ids (also written to the tool
// log); only their display labels are translated. Unknown ids are shown as is.
const Map<String, String> _connectivityKeys = {
  'bluetooth': 'tools.safe_tools.conn_bluetooth',
  'wifi': 'tools.safe_tools.conn_wifi',
  'ethernet': 'tools.safe_tools.conn_ethernet',
  'mobile': 'tools.safe_tools.conn_mobile',
  'none': 'tools.safe_tools.conn_none',
  'vpn': 'tools.safe_tools.conn_vpn',
  'satellite': 'tools.safe_tools.conn_satellite',
  'other': 'tools.safe_tools.conn_other',
};

String _connectivityLabel(String id) => _connectivityKeys[id]?.tr() ?? id;

const Map<String, String> _fieldKeys = {
  'browser': 'tools.safe_tools.field_browser',
  'platform': 'tools.safe_tools.field_platform',
  'model': 'tools.safe_tools.field_model',
  'brand': 'tools.safe_tools.field_brand',
  'sdkInt': 'tools.safe_tools.field_sdk_int',
  'system': 'tools.safe_tools.field_system',
  'version': 'tools.safe_tools.field_version',
  'os': 'tools.safe_tools.field_os',
  'arch': 'tools.safe_tools.field_arch',
  'computerName': 'tools.safe_tools.field_computer_name',
  'buildNumber': 'tools.safe_tools.field_build_number',
  'name': 'tools.safe_tools.field_name',
  'id': 'tools.safe_tools.field_id',
};

String _fieldLabel(String id) => _fieldKeys[id]?.tr() ?? id;
