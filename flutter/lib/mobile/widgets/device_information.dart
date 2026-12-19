import 'package:flutter/material.dart';

import '../../common.dart' show translate, showToast;
import '../../common/widgets/saved_devices.dart';
import '../../models/miao_account.dart';
import 'ios_workspace_style.dart';

/// Bind a page to one account and one installation, not just a reusable peer ID.
class SavedDeviceRef {
  SavedDeviceRef(this.id, {this.local = false})
      : _generation = miaoAccount.generation,
        _key = _findRow(id, local)?['device_key'];

  static Map<String, dynamic>? _findRow(String id, bool local) {
    if (!local) return savedDevice(id);
    final directory = miaoAccount.directoryFor(miaoAccount.inboxOwner);
    return directory?.devices
        .where((row) => directory.isCurrentDevice(row, id)).firstOrNull;
  }

  final String id;
  final bool local;
  final int _generation;
  final Object? _key;

  Map<String, dynamic>? get current {
    if (_generation != miaoAccount.generation || miaoAccount.failed) {
      return null;
    }
    final device = _findRow(id, local);
    return device?['device_key'] == _key ? device : null;
  }

  bool get hasKey {
    final key = _key;
    return key is String && key.isNotEmpty;
  }
}

void openDeviceInformation(BuildContext context, SavedDeviceRef device) {
  if (device.current == null) return;
  Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
            backgroundColor: IosWorkspaceStyle.background(context),
            appBar: AppBar(
              backgroundColor: IosWorkspaceStyle.background(context),
              centerTitle: true,
              title: Text(Localizations.localeOf(context).languageCode == 'zh'
                  ? '设备详情'
                  : 'Device details'),
            ),
            body: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.all(IosWorkspaceStyle.gutter),
                children: [DeviceInformation(device: device)],
              ),
            ),
          )));
}

/// Used both from the device home page and inside the active session sheet.
class DeviceInformation extends StatelessWidget {
  const DeviceInformation({
    super.key,
    required this.device,
    this.sessionName,
    this.sessionPlatform,
  });

  final SavedDeviceRef device;
  final String? sessionName;
  final String? sessionPlatform;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: miaoAccount,
        builder: (context, _) {
          final row = device.current;
          final inSession = sessionName != null;
          if (row == null && !inSession) {
            return Center(child: Text(translate('Device not found')));
          }
          final zh = Localizations.localeOf(context).languageCode == 'zh';
          final unknown = zh ? '未提供' : 'Not reported';
          String? value(Object? v) => v is String &&
                  v.trim().isNotEmpty &&
                  v.length <= 256 &&
                  !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]')
                      .hasMatch(v)
              ? v.trim()
              : null;
          final legacy = row?['hardware'];
          final old = legacy is Map && device.hasKey ? legacy : const {};
          String? field(String name) => value(row?[name]) ?? value(old[name]);
          final platform = value(row?['os']) ?? value(sessionPlatform);
          final os = field('os_version');
          final memoryMb = old['memory_mb'];
          final memory = field('memory') ??
              (memoryMb is int && memoryMb > 0 && memoryMb <= 33554432
                  ? '$memoryMb MB' : unknown);
          final adapters = row?['network_interfaces'];
          final network = adapters is List
              ? adapters.whereType<Map>().map((adapter) =>
                  "${value(adapter['type']) ?? unknown} · ${value(adapter['mac']) ?? unknown}").join('\n')
              : '';
          final stamp = row?['last_sync'];
          final synced = stamp is int && stamp > 0 && stamp < 8640000000000
              ? DateTime.fromMillisecondsSinceEpoch(stamp * 1000)
              : null;
          final strings = MaterialLocalizations.of(context);
          final groups = [
            [
              (zh ? '名称' : 'Name', row == null
                  ? value(sessionName) ?? unknown : AccountDirectory.deviceName(row)),
            ],
            [
              (zh ? '处理器' : 'Processor', field('cpu') ?? unknown),
              (zh ? '网卡类型与 MAC 地址' : 'Adapter and MAC address',
                  network.isNotEmpty ? network : field('nic') ?? unknown),
              (zh ? '总内存' : 'Total memory', memory),
              (zh ? '系统版本' : 'System version',
                  [if (platform != null) platform, os ?? unknown].join(' · ')),
              (zh ? '显卡' : 'Graphics', field('gpu') ?? unknown),
              (zh ? '资料同步时间' : 'Hardware last synced', synced == null
                  ? unknown
                  : '${strings.formatShortDate(synced)} ${strings.formatTimeOfDay(TimeOfDay.fromDateTime(synced))}'),
            ],
          ];
          final theme = Theme.of(context);
          final foreground = theme.colorScheme.onSurface;
          final secondary = theme.colorScheme.onSurfaceVariant;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final group in groups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Material(
                      color: IosWorkspaceStyle.surface(context),
                      borderRadius: BorderRadius.circular(14),
                      child: Column(children: [
                        for (final field in group) ...[
                          if (field != group.first)
                            Divider(
                                height: 1,
                                indent: 16,
                                color: IosWorkspaceStyle.divider(context)),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 15),
                            child: MergeSemantics(
                              child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Flexible(
                                        flex: 4,
                                        fit: FlexFit.tight,
                                        child: Text(field.$1,
                                            style: TextStyle(
                                                color: foreground,
                                                fontSize: 15))),
                                    const SizedBox(width: 10),
                                    Expanded(
                                        flex: 7,
                                        child: Text(field.$2,
                                            textAlign: TextAlign.end,
                                            style: TextStyle(
                                                color: secondary,
                                                fontSize: 15))),
                                  ]),
                            ),
                          ),
                        ]
                      ]),
                    ),
                  ),
                if (row != null && device.hasKey)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: miaoAccount.busy ? null : () => _rename(context, row, zh),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: Text(zh ? '重命名' : 'Rename device'),
                    ),
                  ),
              ]);
        });
  }

  Future<void> _rename(BuildContext context, Map<String, dynamic> row, bool zh) async {
    final key = row['device_key'];
    if (key is! String || key.isEmpty) return;
    var name = AccountDirectory.deviceName(row);
    final result = await showAdaptiveDialog<String>(context: context, builder: (dialog) {
      return AlertDialog.adaptive(
        title: Text(zh ? '重命名设备' : 'Rename device'),
        content: TextFormField(initialValue: name, autofocus: true, maxLength: 128,
            onChanged: (input) => name = input),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog),
              child: Text(translate('Cancel'))),
          if (row['custom_name'] is String && row['custom_name'] != '')
            TextButton(onPressed: () => Navigator.pop(dialog, ''),
                child: Text(zh ? '恢复默认名称' : 'Restore default')),
          TextButton(onPressed: () {
            final value = name.trim();
            if (value.isNotEmpty) Navigator.pop(dialog, value);
          }, child: Text(zh ? '保存' : 'Save')),
        ],
      );
    });
    if (!context.mounted || result == null ||
        device.current?['device_key'] != key) return;
    if (!await miaoAccount.renameDevice(key, result) && context.mounted) {
      showToast(translate('Operation failed'));
    }
  }

}
