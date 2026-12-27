import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart' show translate, showToast, isMacOS, isMobile;
import '../../common/widgets/saved_devices.dart';
import '../../models/miao_account.dart';
import '../../desktop/pages/desktop_home_page.dart' show canUseWorkspaceSensitiveAction;
import '../../desktop/widgets/miaodesk_dialog.dart';
import 'ios_workspace_style.dart';

/// Bind a page to one account and one installation, not just a reusable peer ID.
class SavedDeviceRef {
  SavedDeviceRef(this.id, {this.local = false, String? deviceKey})
      : _generation = miaoAccount.generation,
        _key = deviceKey ?? _findRow(id, local)?['device_key'];

  static Map<String, dynamic>? _findRow(String id, bool local, [String? key]) {
    if (!local) return savedDevice(id, deviceKey: key);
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
    final device = _findRow(id, local, deviceKey);
    return device?['device_key'] == _key ? device : null;
  }

  String? get deviceKey {
    final key = _key;
    return key is String && key.isNotEmpty ? key : null;
  }

  bool get hasKey => deviceKey != null;
  bool get routeConflict => current?['route_conflict'] == true;
  bool get canConnect {
    final row = current;
    return row?['online'] == true && row?['route_conflict'] != true;
  }
}


/// Opens the desktop rename flow for the same account and device installation.
Future<void> showMacDeviceRename(BuildContext context, SavedDeviceRef ref) async {
  final row = ref.current;
  final key = ref.deviceKey;
  if (row == null || key == null || miaoAccount.busy) return;
  final generation = miaoAccount.generation;
  final result = await showMiaoDesktopDialog<String>(context,
      builder: (_) => MacDeviceRenameDialog(
          initialName: AccountDirectory.deviceName(row),
          canReset: (row['custom_name'] as String?)?.trim().isNotEmpty == true));
  if (!context.mounted || result == null || generation != miaoAccount.generation ||
      ref.current == null || ref.deviceKey != key) return;
  if (!await canUseWorkspaceSensitiveAction()) return;
  if (!context.mounted || generation != miaoAccount.generation ||
      ref.current == null || ref.deviceKey != key || miaoAccount.busy) return;
  if (!await miaoAccount.renameDevice(key, result) && context.mounted &&
      generation == miaoAccount.generation) {
    showToast(translate('Operation failed'));
  }
}

class MacDeviceRenameDialog extends StatefulWidget {
  const MacDeviceRenameDialog({super.key, required this.initialName, this.canReset = false});
  final String initialName;
  final bool canReset;

  @override
  State<MacDeviceRenameDialog> createState() => _MacDeviceRenameDialogState();
}

class _MacDeviceRenameDialogState extends State<MacDeviceRenameDialog> {
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final count = _name.text.characters.length;
    final value = _name.text.trim();
    final canSave = value.isNotEmpty && count <= 40 && value != widget.initialName.trim();
    return MiaoDesktopDialog(
      title: zh ? '修改设备名称' : 'Rename device',
      content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _name,
          autofocus: true,
          inputFormatters: [TextInputFormatter.withFunction((oldValue, newValue) {
            final next = newValue.text.characters.length;
            final previous = oldValue.text.characters.length;
            return next <= 40 || (previous > 40 && next <= previous)
                ? newValue : oldValue;
          })],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (canSave) Navigator.pop(context, value);
          },
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            suffixIconConstraints: const BoxConstraints.tightFor(width: 28, height: 28),
            suffixIcon: _name.text.isEmpty ? null : ExcludeFocus(
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: translate('Clear'),
                icon: const Icon(Icons.cancel, size: 15, color: Colors.black45),
                onPressed: () => setState(_name.clear),
              )),
          ),
        ),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(child: Text(count > 40
              ? (zh ? '原名称超过 40 个字符，请缩短后保存' : 'Existing name exceeds 40 characters; shorten it to save')
              : (zh ? '最多可输入 40 个字符' : 'Maximum 40 characters'),
              style: const TextStyle(fontSize: 11))),
          Text('$count/40', style: const TextStyle(fontSize: 11)),
        ]),
      ]),
      actions: [
        if (widget.canReset)
          MiaoDesktopDialogButton(label: zh ? '恢复系统名称' : 'Use system name',
              onPressed: () => Navigator.pop(context, '')),
        MiaoDesktopDialogButton(label: translate('Cancel'),
            onPressed: () => Navigator.pop(context)),
        MiaoDesktopDialogButton(label: zh ? '保存更改' : 'Save changes', primary: true,
            onPressed: canSave ? () => Navigator.pop(context, value) : null),
      ],
    );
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
              if (isMacOS && row != null && !device.local)
                (zh ? '状态' : 'Status', devicePresence(context, device.id,
                    row['online'] == true, deviceKey: device.deviceKey)),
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
    if (isMacOS && !isMobile) {
      await showMacDeviceRename(context, device);
      return;
    }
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
