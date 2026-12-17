import 'package:flutter/material.dart';

import '../../common.dart' show translate;
import '../../common/widgets/saved_devices.dart';
import '../../models/miao_account.dart';
import 'ios_workspace_style.dart';

/// Bind a page to one account and one installation, not just a reusable peer ID.
class SavedDeviceRef {
  SavedDeviceRef(this.id)
      : _generation = miaoAccount.generation,
        _key = savedDevice(id)?['device_key'];

  final String id;
  final int _generation;
  final Object? _key;

  Map<String, dynamic>? get current {
    if (_generation != miaoAccount.generation || miaoAccount.failed) {
      return null;
    }
    final device = savedDevice(id);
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
          final data = row?['hardware'];
          final info = device.hasKey && row?['online'] == true && data is Map
              ? data
              : const {};
          final unknown = zh ? '未提供' : 'Not reported';
          String? value(Object? v) => v is String &&
                  v.trim().isNotEmpty &&
                  v.length <= 128 &&
                  !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]')
                      .hasMatch(v)
              ? v.trim()
              : null;
          final platform = value(row?['os']) ?? value(sessionPlatform);
          final os = value(info['os_version']);
          final nic = switch (info['nic']) {
            'Ethernet' => zh ? '以太网' : 'Ethernet',
            'Wi-Fi' => 'Wi-Fi',
            'Ethernet + Wi-Fi' => zh ? '以太网、Wi-Fi' : 'Ethernet, Wi-Fi',
            _ => unknown,
          };
          final mb = info['memory_mb'];
          final groups = [
            [
              (
                zh ? '名称' : 'Name',
                value(row?['name']) ?? value(sessionName) ?? unknown
              ),
            ],
            [
              (zh ? '处理器' : 'Processor', value(info['cpu']) ?? unknown),
              (zh ? '网卡类型' : 'Adapter type', nic),
              (
                zh ? '总内存' : 'Total memory',
                mb is int && mb > 0 && mb <= 33554432 ? '$mb MB' : unknown
              ),
              (
                zh ? '系统版本' : 'System version',
                [if (platform != null) platform, os ?? unknown].join(' · ')
              ),
              (zh ? '显卡' : 'Graphics', value(info['gpu']) ?? unknown),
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
                if (info.isEmpty)
                  Text(
                    row?['online'] == false
                        ? (zh
                            ? '设备离线，暂时无法获取硬件信息。'
                            : 'Hardware details are unavailable offline.')
                        : (zh
                            ? '该设备尚未共享硬件信息。'
                            : 'This device has not shared hardware details.'),
                    style:
                        theme.textTheme.bodySmall?.copyWith(color: secondary),
                  ),
              ]);
        });
  }
}
