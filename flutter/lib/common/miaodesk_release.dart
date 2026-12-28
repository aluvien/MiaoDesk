import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:path_provider/path_provider.dart';

import '../desktop/widgets/miaodesk_dialog.dart';
import '../consts.dart' show kWindowMainId;
import '../utils/multi_window_manager.dart' show rustDeskWinManager;
import '../models/platform_model.dart' show bind;
import 'miao_download.dart';
import 'miao_mac_install.dart';
import 'miao_windows_install.dart';

part 'miao_update_dialog.dart';

const _repo = 'https://github.com/aluvien/MiaoDesk';
const _latest = '$_repo/releases/latest';
const _releases = 'https://api.github.com/repos/aluvien/MiaoDesk/releases';
const _api = '$_releases/latest';
const _license = 'AGPL-3.0';
const _files = {
  'macos': 'MiaoDesk-macOS-arm64.dmg',
  'macos_x64': 'MiaoDesk-macOS-x64.dmg',
  'windows': 'MiaoDesk-Windows-x64.exe',
  'android': 'MiaoDesk-Android-arm64.apk',
};

class MiaoAnnouncement {
  final int id;
  final DateTime published;
  final String title;
  final String body;
  final bool personal;
  const MiaoAnnouncement(this.id, this.published, this.title, this.body,
      {this.personal = false});

  static List<MiaoAnnouncement> parse(List<dynamic> entries) {
    final result = <MiaoAnnouncement>[];
    for (final entry in entries.whereType<Map<String, dynamic>>()) {
      if (entry['draft'] != false || entry['prerelease'] != false) continue;
      final id = entry['id'];
      final date = DateTime.tryParse(entry['published_at']?.toString() ?? '');
      final name = entry['name']?.toString().trim() ?? '';
      final title = name.isEmpty ? entry['tag_name']?.toString().trim() : name;
      if (id is! int || date == null || title == null || title.isEmpty) continue;
      result.add(MiaoAnnouncement(
          id, date.toLocal(), title, entry['body']?.toString().trim() ?? ''));
    }
    return result;
  }

  static List<MiaoAnnouncement> website(List<dynamic> entries) {
    final posts = <int, MiaoAnnouncement>{};
    for (final row in entries.whereType<Map>()) {
      final id = row['id'];
      final published = row['published'];
      if (id is! int || published is! int || row['title'] is! String ||
          row['body'] is! String || row['withdrawn'] != null) continue;
      posts[id] = MiaoAnnouncement(id, DateTime.fromMillisecondsSinceEpoch(
          published * 1000), row['title'], row['body'], personal: row['personal'] == 1);
    }
    return posts.values.toList()..sort((a, b) {
      final date = b.published.compareTo(a.published);
      return date == 0 ? b.id.compareTo(a.id) : date;
    });
  }

}

class MiaoRelease {
  final String label;
  final Uri download;
  final int size;
  final String digest;
  final String version;
  final String signature;
  final int? assetId;
  const MiaoRelease(this.label, this.download, this.size, this.digest,
      this.version, this.signature, {this.assetId});

  static MiaoRelease? newer(Map<String, dynamic> data, String platform,
      String currentVersion, String buildNumber) {
    if (data['draft'] != false || data['prerelease'] != false) return null;
    final tag = data['tag_name'] as String;
    final match =
        RegExp(r'^v(\d+)\.(\d+)\.(\d+)-build\.(\d+)$').firstMatch(tag);
    if (match == null) throw const FormatException('Unexpected release tag');
    final installed = currentVersion.split('.').map(int.parse).toList();
    if (installed.length == 3) installed.add(int.parse(buildNumber));
    if (installed.length != 4) throw const FormatException('Invalid version');
    final available = [for (int i = 1; i <= 4; i++) int.parse(match[i]!)];
    for (var i = 0; i < 4; i++) {
      if (available[i] > installed[i]) break;
      if (available[i] < installed[i] || i == 3) return null;
    }
    final name = _files[platform];
    if (name == null) return null;
    // Never launch an arbitrary URL from a release description or metadata.
    final url = '$_repo/releases/download/$tag/$name';
    final found = (data['assets'] as List).where((a) =>
        a['name'] == name &&
        a['state'] == 'uploaded' &&
        a['browser_download_url'] == url &&
        a['size'] > 0);
    if (found.length != 1) throw const FormatException('Installer unavailable');
    final asset = found.single;
    final digest = asset['digest'] as String? ?? '';
    if (!RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException('Missing release digest');
    }
    final signature = RegExp(r'<!-- miaodesk-win-rsa-sha256:([A-Za-z0-9+/]{512}) -->')
        .firstMatch(data['body'] as String? ?? '')?.group(1) ?? '';
    if (platform == 'windows' && signature.isEmpty) {
      throw const FormatException('Missing Windows signature');
    }
    return MiaoRelease(
        '${available.take(3).join('.')} (${available.last})', Uri.parse(url),
        asset['size'] as int, digest.substring(7), available.join('.'), signature,
        assetId: asset['id'] as int?);
  }
}

bool _zh(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'zh';

bool get _desktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;

MiaoDesktopDialogButton _close(BuildContext context, {bool autofocus = true}) =>
    MiaoDesktopDialogButton(
      label: _zh(context) ? '关闭' : 'Close',
      autofocus: autofocus,
      onPressed: () => Navigator.pop(context),
    );

Future<void> openMiaoDeskFeedback(BuildContext context) =>
    _open(context, Uri.parse('$_repo/issues'));

Future<void> _open(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (e) {
    debugPrint('Could not open MiaoDesk link: $e');
  }
  if (!context.mounted) return;
  if (_desktop) {
    final zh = _zh(context);
    String? feedback;
    await showMiaoDesktopDialog<void>(context,
        builder: (_) => StatefulBuilder(builder: (c, setState) {
              return MiaoDesktopDialog(
                title: zh ? '无法打开链接' : 'Unable to open link',
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(uri.toString()),
                    if (feedback != null)
                      Semantics(liveRegion: true, child: Text(feedback!)),
                  ],
                ),
                actions: [
                  _close(c, autofocus: false),
                  MiaoDesktopDialogButton(
                    label: zh ? '复制链接' : 'Copy link',
                    primary: true,
                    autofocus: true,
                    onPressed: () async {
                      String status;
                      try {
                        await Clipboard.setData(
                            ClipboardData(text: uri.toString()));
                        status = zh ? '链接已复制' : 'Link copied';
                      } catch (e) {
                        debugPrint('Could not copy MiaoDesk link: $e');
                        status = zh
                            ? '复制失败，请手动选择链接。'
                            : 'Could not copy. Select the link manually.';
                      }
                      if (c.mounted) setState(() => feedback = status);
                    },
                  ),
                ],
              );
            }));
    return;
  }
  await showAdaptiveDialog<void>(
    context: context,
    builder: (c) => AlertDialog.adaptive(
      title: Text(_zh(c) ? '无法打开链接' : 'Unable to open link'),
      content: Text(uri.toString()),
      actions: [
        _button(c, _zh(c) ? '取消' : 'Cancel', () => Navigator.pop(c)),
        _button(c, _zh(c) ? '复制链接' : 'Copy link', () {
          Clipboard.setData(ClipboardData(text: uri.toString()));
          Navigator.pop(c);
        })
      ],
    ),
  );
}

Widget _button(BuildContext c, String title, VoidCallback onPressed) =>
    Platform.isIOS
        ? CupertinoDialogAction(onPressed: onPressed, child: Text(title))
        : TextButton(onPressed: onPressed, child: Text(title));

Future<void> _testFlight(BuildContext context) async {
  try {
    if (await launchUrl(Uri.parse('itms-beta://'),
        mode: LaunchMode.externalApplication)) return;
  } catch (e) {
    debugPrint('TestFlight not available: $e');
  }
  if (context.mounted) {
    await _open(context, Uri.parse('https://apps.apple.com/app/id899247664'));
  }
}

Future<MiaoRelease?> _query([PackageInfo? installed]) async {
  final info = installed ?? await PackageInfo.fromPlatform();
  final intelMac = Platform.isMacOS && Platform.version.contains('macos_x64');
  if ((Platform.isMacOS && !intelMac && !Platform.version.contains('macos_arm64')) ||
      (Platform.isWindows && !Platform.version.contains('windows_x64')) ||
      (Platform.isAndroid &&
          !(await DeviceInfoPlugin().androidInfo)
              .supportedAbis
              .contains('arm64-v8a'))) {
    throw const FormatException('No matching installer for this architecture');
  }
  for (final endpoint in [if (miaoMirror.isNotEmpty) '$miaoMirror/latest.json', _api]) {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(endpoint))..followRedirects = false;
      request.headers['User-Agent'] = 'MiaoDesk/${info.version}';
      final response = await client.send(request).then(http.Response.fromStream)
          .timeout(Duration(seconds: endpoint == _api ? 12 : 4));
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (data['draft'] != false || data['prerelease'] != false) {
        throw const FormatException('Not a release');
      }
      return MiaoRelease.newer(data, intelMac ? 'macos_x64' : Platform.operatingSystem,
          info.version, info.buildNumber);
    } catch (_) {
      if (endpoint == _api) rethrow;
    } finally {
      client.close();
    }
  }
  return null;
}

Future<void> _manualDownload(BuildContext context, Uri github) async {
  final mirror = miaoMirrorFor(github);
  if (mirror != null) {
    final client = http.Client();
    try {
      final request = http.Request('HEAD', mirror)..followRedirects = false;
      final response = await client.send(request).timeout(const Duration(seconds: 3));
      await response.stream.listen(null).cancel();
      if (response.statusCode == 200 && (response.contentLength ?? 0) > 0) {
        if (context.mounted) await _open(context, mirror);
        return;
      }
    } catch (_) {
      debugPrint('Mirror unavailable, opening GitHub');
    } finally {
      client.close();
    }
  }
  if (context.mounted) await _open(context, github);
}

typedef _DesktopCheck = ({String current, MiaoRelease? update});

Future<_DesktopCheck?> _checkDesktopRelease() async {
  try {
    final info = await PackageInfo.fromPlatform();
    final update = await _query(info);
    return (current: '${info.version} (${info.buildNumber})', update: update);
  } catch (e) {
    debugPrint('MiaoDesk release check: $e');
    return null;
  }
}

Future<void> _desktopUpdate(BuildContext context, bool automatic,
    ValueChanged<MiaoRelease?>? onChecked) async {
  final zh = _zh(context);
  if (_downloadCard != null) {
    if (!automatic) _cardKey.currentState?.expand();
    return;
  }
  var active = true;
  Future<_DesktopCheck?> check() async {
    final result = await _checkDesktopRelease();
    if (active && context.mounted && result != null) onChecked?.call(result.update);
    return result;
  }
  var query = check();
  final initial = automatic ? await query : null;
  if (!context.mounted || (automatic && initial?.update == null)) return;
  final choice = await showMiaoDesktopDialog<Object>(
    context,
    builder: (_) => StatefulBuilder(
      builder: (c, setState) => FutureBuilder<_DesktopCheck?>(
        future: query,
        initialData: initial,
        builder: (c, snapshot) {
          final result = snapshot.data;
          if (result == null &&
              snapshot.connectionState != ConnectionState.done) {
            return MiaoDesktopDialog(
              title: zh ? '正在检查更新…' : 'Checking for updates…',
              content: const LinearProgressIndicator(minHeight: 3),
              actions: [_close(c, autofocus: false)],
            );
          }
          if (result == null) {
            return MiaoDesktopDialog(
              title: zh ? '无法检查更新' : 'Unable to check for updates',
              content: Text(zh
                  ? '请稍后重试，或在 GitHub 查看可用的安装包。'
                  : 'Try again later or view installers on GitHub.'),
              actions: [
                _close(c, autofocus: false),
                MiaoDesktopDialogButton(
                    label: zh ? '在 GitHub 查看' : 'View on GitHub',
                    onPressed: () => Navigator.pop(c, Uri.parse(_latest))),
                MiaoDesktopDialogButton(
                    label: zh ? '重试' : 'Retry',
                    primary: true,
                    autofocus: true,
                    onPressed: () =>
                        setState(() => query = check())),
              ],
            );
          }
          final update = result.update;
          final current = zh
              ? '当前版本 ${result.current}'
              : 'Current version ${result.current}';
          return MiaoDesktopDialog(
            title: update == null
                ? (zh ? '已是最新版本' : 'Up to date')
                : (zh
                    ? '发现新版本 ${update.label}'
                    : 'Update available · ${update.label}'),
            content: Text(update == null
                ? current
                : zh
                    ? '$current\n下载完成并校验后，可选择安装并重启。'
                    : '$current\nChoose when to install and restart after verification.'),
            actions: [
              _close(c, autofocus: update == null),
              if (update != null)
                MiaoDesktopDialogButton(
                    label: zh ? '手动下载' : 'Manual download',
                    onPressed: () => Navigator.pop(c, update.download)),
              if (update != null)
                MiaoDesktopDialogButton(
                    label: zh ? '下载更新' : 'Download update',
                    primary: true,
                    autofocus: true,
                    onPressed: () => Navigator.pop(c, update)),
            ],
          );
        },
      ),
    ),
  );
  active = false;
  if (!context.mounted) return;
  if (choice is MiaoRelease) await _installUpdate(context, choice);
  if (choice is Uri) await _manualDownload(context, choice);
}

Future<void> checkMiaoDeskUpdate(BuildContext context,
    {bool automatic = false, ValueChanged<MiaoRelease?>? onChecked}) async {
  if (Platform.isIOS) {
    if (!automatic) await _testFlight(context);
    return;
  }
  if (_desktop) return _desktopUpdate(context, automatic, onChecked);
  final zh = _zh(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final checking = automatic
      ? null
      : messenger?.showSnackBar(SnackBar(
          duration: const Duration(seconds: 12),
          content: Text(zh ? '正在检查更新…' : 'Checking for updates…'),
        ));
  MiaoRelease? release;
  bool failed = false;
  bool checkClock = false;
  try {
    release = await _query();
  } catch (e) {
    failed = true;
    checkClock = e.toString().contains('certificate is not yet valid');
    debugPrint('MiaoDesk release check: $e');
  } finally {
    if (messenger?.mounted == true) checking?.close();
  }
  if (!context.mounted || (automatic && release == null)) return;
  final update = release;
  final title = update != null
      ? (zh ? '发现新版本 ${update.label}' : 'Update available · ${update.label}')
      : failed
          ? (zh ? '暂时无法确认新版本' : 'Unable to check for updates')
          : (zh ? '已是最新版本' : 'Up to date');
  final message = checkClock
      ? (zh
          ? '证书尚未生效。请检查手机的日期和时间，开启自动设置时间后再试。'
          : 'The certificate is not valid yet. Check your phone’s date and time and try again.')
      : failed
      ? (zh
          ? '请稍后重试，或在 GitHub 查看可用的安装包。'
          : 'Try again later or view installers on GitHub.')
      : update == null
          ? (zh ? '妙连已是最新发布版本。' : 'MiaoDesk is up to date.')
          : (zh
              ? '请先结束远程会话。下载并校验后，请在系统安装窗口确认更新，完成后点“打开”。'
              : 'End remote sessions first. Confirm installation in Android, then tap Open.');
  final open = await showAdaptiveDialog<bool>(
    context: context,
    builder: (c) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(message),
      actions: [
        _button(c, zh ? '关闭' : 'Close', () => Navigator.pop(c, false)),
        if (update != null)
          _button(c, zh ? '手动下载' : 'Manual download', () {
            Navigator.pop(c, false);
            _manualDownload(context, update.download);
          }),
        if (failed || update != null)
          _button(c, failed ? 'GitHub' : (zh ? '下载更新' : 'Download update'),
              () => Navigator.pop(c, true)),
      ],
    ),
  );
  if (open == true && context.mounted) {
    if (update == null) {
      await _open(context, Uri.parse(_latest));
    } else {
      await _installUpdate(context, update);
    }
  }
}

Future<void> showMiaoDeskAbout(BuildContext context,
    {ValueChanged<MiaoRelease?>? onUpdateChecked}) async {
  final zh = _zh(context);
  final info = await PackageInfo.fromPlatform();
  if (!context.mounted) return;
  final source = '$_repo/tree/v${info.version}-build.${info.buildNumber}';
  final title = zh ? '妙连 · MiaoDesk' : 'MiaoDesk';
  Widget content(BuildContext c) => Column(
        crossAxisAlignment: Platform.isMacOS
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (Platform.isMacOS) ...[
            Text(title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
          ],
          Text('${info.version} (${info.buildNumber})'),
          if (Platform.isMacOS)
            TextButton(
                onPressed: () => _open(c, Uri.parse(_repo)),
                child: const Text('github.com/aluvien/MiaoDesk')),
          const SizedBox(height: 12),
          Text(
              zh
                  ? '基于 RustDesk 独立修改，按 GNU AGPL v3 发布，不提供担保。所有远程用户均可免费获取对应源码。'
                  : 'An independent modification of RustDesk under GNU AGPL v3, without warranty. Corresponding source is freely available to all remote users.',
              textAlign: Platform.isMacOS ? TextAlign.center : TextAlign.start),
          const SizedBox(height: 8),
          Text('© Purslane Tech Pte. Ltd. & RustDesk contributors',
              textAlign: Platform.isMacOS ? TextAlign.center : TextAlign.start),
          const Divider(),
          Wrap(
            direction: Platform.isMacOS ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: Platform.isMacOS
                ? WrapCrossAlignment.center : WrapCrossAlignment.start,
            children: [
            TextButton(
                onPressed: () => _open(c, Uri.parse(source)),
                child: Text(zh ? '获取对应源码' : 'Source code')),
            TextButton(
                onPressed: () =>
                    _open(c, Uri.parse('$_repo/blob/main/NOTICE.md')),
                child: Text(zh ? '开源声明' : 'Notices')),
            TextButton(
                onPressed: () async {
                  final license =
                      await rootBundle.loadString('assets/AGPL-3.0.txt');
                  if (!c.mounted) return;
                  if (_desktop) {
                    await showMiaoDesktopDialog<void>(
                      c,
                      builder: (d) => MiaoDesktopDialog(
                        title: _license,
                        width: 600,
                        content: SelectableText(license),
                        actions: [_close(d)],
                      ),
                    );
                    return;
                  }
                  showDialog<void>(
                      context: c,
                      builder: (d) => AlertDialog(
                            title: const Text(_license),
                            content: SizedBox(
                                width: 560,
                                child: SingleChildScrollView(
                                    child: SelectableText(license))),
                            actions: [
                              _button(d, zh ? '关闭' : 'Close',
                                  () => Navigator.pop(d))
                            ],
                          ));
                },
                child: const Text(_license)),
            TextButton(
                onPressed: () =>
                    showLicensePage(context: c, applicationName: 'MiaoDesk'),
                child: Text(zh ? '第三方许可' : 'Third-party licenses')),
          ]),
        ],
      );
  if (_desktop) {
    await showMiaoDesktopDialog<void>(
      context,
      builder: (c) => MiaoDesktopDialog(
        title: title,
        content: content(c),
        actions: [
          _close(c, autofocus: false),
          MiaoDesktopDialogButton(
            label: zh ? '检查更新' : 'Check for updates',
            primary: true,
            autofocus: true,
            onPressed: () => checkMiaoDeskUpdate(c, onChecked: onUpdateChecked),
          ),
        ],
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content:
          SizedBox(width: 340, child: SingleChildScrollView(child: content(c))),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(zh ? '关闭' : 'Close')),
        TextButton(
            onPressed: () => checkMiaoDeskUpdate(c),
            child: Text(Platform.isIOS
                ? 'TestFlight'
                : (zh ? '检查更新' : 'Check for updates'))),
      ],
    ),
  );
}

class MiaoUpdateIndicator extends StatefulWidget {
  const MiaoUpdateIndicator({super.key, required this.enabled, this.onAvailable});
  final bool Function() enabled;
  final ValueChanged<String?>? onAvailable;

  @override
  State<MiaoUpdateIndicator> createState() => MiaoUpdateIndicatorState();
}

class MiaoUpdateIndicatorState extends State<MiaoUpdateIndicator>
    with WidgetsBindingObserver {
  Timer? _timer;
  MiaoRelease? _available;
  Future<_DesktopCheck?>? _checking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(hours: 4), (_) => _check());
    _check();
  }

  void applyCheck(MiaoRelease? update) {
    // A completed manual check supersedes an older background request.
    _checking = null;
    setState(() => _available = widget.enabled() ? update : null);
    widget.onAvailable?.call(_available?.label);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (!widget.enabled()) {
      if (_available != null) applyCheck(null);
      return;
    }
    if (_checking != null) return;
    final query = _checking = _checkDesktopRelease();
    final result = await query;
    if (!mounted || !identical(_checking, query)) return;
    _checking = null;
    if (result != null) applyCheck(result.update);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final release = _available;
    if (release == null || !widget.enabled()) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xffededed)),
        ),
        child: SizedBox.square(
          dimension: 37,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: Platform.isMacOS
                ? '${_zh(context) ? "查看更新" : "View update"} · ${release.label}'
                : '${_zh(context) ? "下载更新" : "Download update"} · ${release.label}',
            onPressed: Platform.isMacOS ? () => checkMiaoDeskUpdate(context,
                onChecked: applyCheck)
                : () => _installUpdate(context, release),
            icon: const Icon(Icons.arrow_circle_up_outlined,
                size: 22, color: Color(0xff21bd46)),
          ),
        ),
      ),
    );
  }
}
