import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/miaodesk_dialog.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

const double _kColumn1Width = 30;
const double _kRowHeight = 60;
const double _kTextLeftMargin = 20;

class _PortForward {
  int localPort;
  String remoteHost;
  int remotePort;

  _PortForward.fromJson(List<dynamic> json)
      : localPort = json[0] as int,
        remoteHost = json[1] as String,
        remotePort = json[2] as int;
}

class PortForwardPage extends StatefulWidget {
  PortForwardPage({
    Key? key,
    required this.id,
    required this.password,
    this.loginMethod = '',
    required this.tabController,
    required this.isRDP,
    required this.isSharedPassword,
    this.forceRelay,
    this.connToken,
  }) : super(key: key);
  final String id;
  final String? password;
  final String loginMethod;
  final DesktopTabController tabController;
  final bool isRDP;
  final bool? forceRelay;
  final bool? isSharedPassword;
  final String? connToken;
  final SimpleWrapper<State<PortForwardPage>?> _lastState = SimpleWrapper(null);

  FFI get ffi => (_lastState.value! as _PortForwardPageState)._ffi;

  @override
  State<PortForwardPage> createState() {
    final state = _PortForwardPageState();
    _lastState.value = state;
    return state;
  }
}

class _PortForwardPageState extends State<PortForwardPage>
    with AutomaticKeepAliveClientMixin {
  final RxList<_PortForward> pfs = RxList.empty(growable: true);
  late FFI _ffi;
  final ruleStatus = <int, Map<String, dynamic>>{}.obs;
  final ruleNames = <int, String>{}.obs;
  final _remoteConnections = <int, int>{}.obs;
  final _peerName = ''.obs;
  int _nameLoadGeneration = 0;
  bool _showingRuleDialog = false;
  String nameKey(int port) => 'miaodesk-port-forward-name-$port';
  String disabledKey(int port) => 'miaodesk-port-forward-disabled-$port';

  @override
  void initState() {
    super.initState();
    _ffi = FFI(null);
    _ffi.onPortForwardStatus = (event) {
      final port = int.tryParse('${event['port']}');
      if (port == null) return;
      switch (event['status']) {
        case 'remote_authorized':
          _remoteConnections[port] = (_remoteConnections[port] ?? 0) + 1;
        case 'remote_closed':
          final count = _remoteConnections[port] ?? 0;
          if (count > 1) {
            _remoteConnections[port] = count - 1;
          } else {
            _remoteConnections.remove(port);
          }
        default:
          ruleStatus[port] = event;
      }
    };
    _ffi.start(widget.id,
        isPortForward: true,
        password: widget.password,
        loginMethod: widget.loginMethod,
        isSharedPassword: widget.isSharedPassword,
        forceRelay: widget.forceRelay,
        connToken: widget.connToken,
        isRdp: widget.isRDP);
    if (!widget.isRDP) refreshTunnelConfig();
    Get.put<FFI>(_ffi, tag: 'pf_${widget.id}');
    debugPrint("Port forward page init success with id ${widget.id}");
    // Call onSelected in post frame callback, since we cannot guarantee that the callback will not call setState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.tabController.onSelected?.call(widget.id);
    });
  }

  @override
  void dispose() {
    _nameLoadGeneration++;
    _ffi.onPortForwardStatus = null;
    _ffi.close();
    _ffi.dialogManager.dismissAll();
    Get.delete<FFI>(tag: 'pf_${widget.id}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: widget.isRDP ? buildRdp(context) : buildTunnel(context),
      ),
    );
  }

  Widget buildTunnel(BuildContext context) {
    String label(String en, String zh) =>
        Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
    Widget cell(String text, {int flex = 1}) => Expanded(
          flex: flex,
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.settings_ethernet),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label('Port forwarding', '端口转发'),
              style: Theme.of(context).textTheme.titleLarge),
          Obx(() {
            final name = _peerName.value;
            final target = name.isEmpty || name == widget.id
                ? widget.id
                : '$name · ${widget.id}';
            final status = _remoteConnections.isEmpty
                ? label('Connects on demand', '按需连接')
                : label('Remote session authorized', '远端会话已授权');
            return Text(
              '$target · $status',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            );
          }),
        ])),
        ElevatedButton.icon(
          onPressed: showAddTunnel,
          icon: const Icon(Icons.add),
          label: Text(translate('Add')),
        ),
      ]),
      const SizedBox(height: 8),
      Text(
          label(
            'Stopping a listener prevents new connections; existing legacy connections may continue.',
            '停止监听后不再接受新连接，已有的旧版连接可能继续运行。',
          ),
          style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 12),
      Expanded(
          child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          border: Border.all(color: MyTheme.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Obx(() {
          final statuses = Map<int, Map<String, dynamic>>.from(ruleStatus);
          final names = Map<int, String>.from(ruleNames);
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                cell(translate('Name')),
                cell(translate('Local Port')),
                cell(translate('Remote Host'), flex: 2),
                cell(translate('Remote Port')),
                cell(label('Local listener', '本地监听'), flex: 2),
                SizedBox(width: 96, child: Text(translate('Action'))),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
                child: pfs.isEmpty
                    ? Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.settings_ethernet, size: 40),
                        const SizedBox(height: 12),
                        Text(label('No port forwarding rules', '暂无端口转发规则')),
                        TextButton.icon(
                            onPressed: showAddTunnel,
                            icon: const Icon(Icons.add),
                            label: Text(translate('Add'))),
                      ]))
                    : ListView.builder(
                        itemCount: pfs.length,
                        itemBuilder: (context, index) {
                          final pf = pfs[index];
                          final event = statuses[pf.localPort];
                          final state =
                              event?['status'] as String? ?? 'unknown';
                          final error = event?['error'] as String? ?? '';
                          final statusText = switch (state) {
                            'listening' => label('Listening locally', '本机监听中'),
                            'stopped' => label('Stopped', '已停止'),
                            'error' => label('Listener error', '监听失败'),
                            'pending' => label('Updating…', '正在更新…'),
                            _ => label('Status unavailable', '状态不可用'),
                          };
                          final canStart =
                              state == 'stopped' || state == 'error';
                          final canToggle = canStart || state == 'listening';
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 4),
                            child: Row(children: [
                              Expanded(
                                  child: Row(children: [
                                Expanded(
                                    child: Text(
                                        names[pf.localPort]?.isNotEmpty == true
                                            ? names[pf.localPort]!
                                            : 'TCP ${pf.localPort}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis)),
                                IconButton(
                                  tooltip: label('Edit rule name', '编辑规则名称'),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 16),
                                  onPressed: () => editRuleName(pf.localPort),
                                ),
                              ])),
                              cell('${pf.localPort}'),
                              cell(pf.remoteHost, flex: 2),
                              cell('${pf.remotePort}'),
                              Expanded(
                                  flex: 2,
                                  child: Tooltip(
                                      message:
                                          error.isEmpty ? statusText : error,
                                      child: Text(statusText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis))),
                              SizedBox(
                                  width: 96,
                                  child: Row(children: [
                                    IconButton(
                                      tooltip: canStart
                                          ? label('Start', '启动')
                                          : label('Stop listening', '停止监听'),
                                      icon: Icon(canStart
                                          ? Icons.play_arrow
                                          : Icons.stop),
                                      onPressed: !canToggle
                                          ? null
                                          : () async {
                                              ruleStatus[pf.localPort] = {
                                                'status': 'pending'
                                              };
                                              await bind
                                                  .sessionSetFlutterOption(
                                                      sessionId: _ffi.sessionId,
                                                      k: disabledKey(
                                                          pf.localPort),
                                                      v: canStart ? '' : 'Y');
                                            },
                                    ),
                                    IconButton(
                                      tooltip: translate('Delete'),
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: !canStart
                                          ? null
                                          : () async {
                                              await bind
                                                  .sessionRemovePortForward(
                                                      sessionId: _ffi.sessionId,
                                                      localPort: pf.localPort);
                                              await bind
                                                  .sessionSetFlutterOption(
                                                      sessionId: _ffi.sessionId,
                                                      k: nameKey(pf.localPort),
                                                      v: '');
                                              ruleStatus.remove(pf.localPort);
                                              ruleNames.remove(pf.localPort);
                                              refreshTunnelConfig();
                                            },
                                    ),
                                  ])),
                            ]),
                          );
                        },
                      )),
          ]);
        }),
      )),
    ]);
  }

  Future<void> editRuleName(int port) async {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    var editedName = ruleNames[port] ?? '';
    final name =
        await showMiaoDesktopDialog<String>(context, builder: (context) {
      return StatefulBuilder(builder: (context, setDialogState) {
        return MiaoDesktopDialog(
          title: zh ? '编辑规则名称' : 'Edit rule name',
          content: TextFormField(
            initialValue: editedName,
            autofocus: true,
            onChanged: (value) => setDialogState(() => editedName = value),
            maxLength: 80,
            decoration: InputDecoration(
              labelText: zh ? '规则名称' : 'Rule name',
            ),
          ),
          actions: [
            MiaoDesktopDialogButton(
              onPressed: () => Navigator.pop(context),
              label: translate('Cancel'),
            ),
            MiaoDesktopDialogButton(
              onPressed: editedName.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, editedName.trim()),
              label: translate('Save'),
              primary: true,
            ),
          ],
        );
      });
    });
    if (name == null || !mounted) return;
    await bind.sessionSetFlutterOption(
        sessionId: _ffi.sessionId, k: nameKey(port), v: name);
    if (mounted) refreshTunnelConfig();
  }

  Future<void> showAddTunnel() async {
    if (_showingRuleDialog) return;
    _showingRuleDialog = true;
    try {
      await showMiaoDesktopDialog<void>(context, builder: (_) {
        return PortForwardRuleDialog(
          portInUse: (port) => pfs.any((rule) => rule.localPort == port),
          save: (name, port, host, remotePort, enable) async {
            ruleStatus[port] = {'status': 'pending'};
            try {
              await bind.sessionSetFlutterOption(
                  sessionId: _ffi.sessionId, k: nameKey(port), v: name);
              await bind.sessionSetFlutterOption(
                  sessionId: _ffi.sessionId,
                  k: disabledKey(port),
                  v: enable ? '' : 'Y');
              await bind.sessionAddPortForward(
                sessionId: _ffi.sessionId,
                localPort: port,
                remoteHost: host,
                remotePort: remotePort,
              );
              if (mounted) refreshTunnelConfig();
            } catch (_) {
              if (mounted) ruleStatus.remove(port);
              rethrow;
            }
          },
        );
      });
    } finally {
      _showingRuleDialog = false;
    }
  }

  void refreshTunnelConfig() {
    final peer = bind.mainGetPeerSync(id: widget.id);
    final config = jsonDecode(peer) as Map<String, dynamic>;
    final info = config['info'] as Map<String, dynamic>?;
    final options = config['options'] as Map<String, dynamic>?;
    final alias = (options?['alias'] as String? ?? '').trim();
    final hostname = (info?['hostname'] as String? ?? '').trim();
    _peerName.value = alias.isNotEmpty ? alias : hostname;
    final infos = config['port_forwards'] as List;
    pfs.value = infos.map((e) => _PortForward.fromJson(e)).toList();
    final generation = ++_nameLoadGeneration;
    final ports = pfs.map((pf) => pf.localPort).toList();
    Future.wait(ports.map((port) => bind.sessionGetFlutterOption(
        sessionId: _ffi.sessionId, k: nameKey(port)))).then((names) {
      if (!mounted || generation != _nameLoadGeneration) return;
      ruleNames.value = {
        for (var i = 0; i < ports.length; i++) ports[i]: names[i] ?? ''
      };
    });
  }

  buildRdp(BuildContext context) {
    text1(String label) => Expanded(
        child: Text(translate(label)).marginOnly(left: _kTextLeftMargin));
    text2(String label) => Expanded(
            child: Text(
          label,
          style: const TextStyle(fontSize: 20),
        ).marginOnly(left: _kTextLeftMargin));
    return Theme(
      data: Theme.of(context)
          .copyWith(colorScheme: Theme.of(context).colorScheme),
      child: ListView.builder(
          controller: ScrollController(),
          itemCount: 2,
          itemBuilder: ((context, index) {
            if (index == 0) {
              return Container(
                height: 25,
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Row(children: [
                  text1('Local Port'),
                  const SizedBox(width: _kColumn1Width),
                  text1('Remote Host'),
                  text1('Remote Port'),
                ]),
              );
            } else {
              return Container(
                height: _kRowHeight,
                decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface),
                child: Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: 120,
                        child: ElevatedButton(
                          onPressed: () =>
                              bind.sessionNewRdp(sessionId: _ffi.sessionId),
                          child: Text(
                            translate('New RDP'),
                          ),
                        ).marginSymmetric(vertical: 10),
                      ).marginOnly(left: 20),
                    ),
                  ),
                  const SizedBox(
                      width: _kColumn1Width,
                      child: Icon(Icons.arrow_forward_sharp)),
                  text2('localhost'),
                  text2('RDP'),
                ]),
              );
            }
          })),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class PortForwardRuleDialog extends StatefulWidget {
  const PortForwardRuleDialog({
    super.key,
    required this.portInUse,
    required this.save,
  });

  final bool Function(int) portInUse;
  final Future<void> Function(
    String name,
    int localPort,
    String host,
    int remotePort,
    bool enable,
  ) save;

  @override
  State<PortForwardRuleDialog> createState() => _PortForwardRuleDialogState();
}

class _PortForwardRuleDialogState extends State<PortForwardRuleDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _local = TextEditingController();
  final _host = TextEditingController(text: '127.0.0.1');
  final _remote = TextEditingController();
  bool _enable = true;
  bool _saving = false;
  bool _failed = false;

  static final _hostname = RegExp(
      r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*\.?$',
      caseSensitive: false);

  String label(String en, String zh) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  int? _port(String input) {
    final port = int.tryParse(input);
    return port != null && port >= 1 && port <= 65535 ? port : null;
  }

  String? _normalizedHost(String input) {
    final host = input.trim();
    final bracketed = host.startsWith('[') && host.endsWith(']');
    final address = InternetAddress.tryParse(
        bracketed ? host.substring(1, host.length - 1) : host);
    if (address?.type == InternetAddressType.IPv6) {
      return '[${address!.address}]';
    }
    if (!bracketed && host.length <= 253 && _hostname.hasMatch(host)) {
      return host;
    }
    return null;
  }

  String? _validateName(String? value) => (value ?? '').trim().isEmpty
      ? label('Enter a rule name', '请输入规则名称')
      : null;

  String? _validatePort(String? value, {bool local = false}) {
    final parsed = _port(value ?? '');
    if (parsed == null) {
      return label('Enter a port from 1 to 65535', '请输入 1 到 65535 的端口');
    }
    if (local && widget.portInUse(parsed)) {
      return label('Local port already exists', '本地端口已存在');
    }
    return null;
  }

  String? _validateHost(String? value) => _normalizedHost(value ?? '') == null
      ? label('Enter a hostname or IP address', '请输入主机名或 IP 地址')
      : null;

  bool get _valid =>
      _validateName(_name.text) == null &&
      _validatePort(_local.text, local: true) == null &&
      _validateHost(_host.text) == null &&
      _validatePort(_remote.text) == null;

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.save(
        _name.text.trim(),
        _port(_local.text)!,
        _normalizedHost(_host.text)!,
        _port(_remote.text)!,
        _enable,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    for (final controller in [_name, _local, _host, _remote]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field(
      TextEditingController controller,
      String title,
      FormFieldValidator<String> validator, {
      bool port = false,
      int? maxLength,
      bool autofocus = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          controller: controller,
          enabled: !_saving,
          autofocus: autofocus,
          maxLength: maxLength,
          decoration: InputDecoration(labelText: title),
          keyboardType: port ? TextInputType.number : TextInputType.text,
          inputFormatters: port ? [FilteringTextInputFormatter.digitsOnly] : [],
          validator: validator,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          onChanged: (_) => setState(() => _failed = false),
        ),
      );
    }

    return PopScope(
      canPop: !_saving,
      child: MiaoDesktopDialog(
        title: label('Add port forwarding rule', '添加端口转发规则'),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field(_name, label('Rule name', '规则名称'), _validateName,
                  maxLength: 80, autofocus: true),
              field(_local, translate('Local Port'),
                  (value) => _validatePort(value, local: true),
                  port: true),
              field(_host, translate('Remote Host'), _validateHost),
              field(_remote, translate('Remote Port'), _validatePort,
                  port: true),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label('Start after saving', '保存后启动')),
                value: _enable,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _enable = value ?? true),
              ),
              if (_failed)
                Text(
                  label('Could not save the rule. Please try again.',
                      '保存失败，请重试。'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          MiaoDesktopDialogButton(
            label: translate('Cancel'),
            onPressed: _saving ? null : () => Navigator.pop(context),
          ),
          MiaoDesktopDialogButton(
            label: _saving ? label('Saving…', '正在保存…') : translate('Save'),
            onPressed: !_saving && _valid ? _submit : null,
            primary: true,
          ),
        ],
      ),
    );
  }
}
