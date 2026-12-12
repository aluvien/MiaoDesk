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

const _repo = 'https://github.com/aluvien/MiaoDesk';
const _latest = '$_repo/releases/latest';
const _api = 'https://api.github.com/repos/aluvien/MiaoDesk/releases/latest';
const _license = 'AGPL-3.0';
const _files = {
  'macos': 'MiaoDesk-macOS-arm64.dmg',
  'windows': 'MiaoDesk-Windows-x64.exe',
  'android': 'MiaoDesk-Android-arm64.apk',
};

class MiaoRelease {
  final String label;
  final Uri download;
  const MiaoRelease(this.label, this.download);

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
    final found = (data['assets'] as List).any((a) =>
        a['name'] == name &&
        a['state'] == 'uploaded' &&
        a['browser_download_url'] == url &&
        a['size'] > 0);
    if (!found) throw const FormatException('Installer unavailable');
    return MiaoRelease(
        '${available.take(3).join('.')} (${available.last})', Uri.parse(url));
  }
}

bool _zh(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'zh';

Future<void> _open(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (e) {
    debugPrint('Could not open MiaoDesk link: $e');
  }
  if (!context.mounted) return;
  await showAdaptiveDialog<void>(
    context: context,
    builder: (c) => AlertDialog.adaptive(
      title: Text(_zh(c) ? '无法打开链接' : 'Unable to open link'),
      content: Text(uri.toString()),
      actions: [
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

Future<MiaoRelease?> _query() async {
  final info = await PackageInfo.fromPlatform();
  if ((Platform.isMacOS && !Platform.version.contains('macos_arm64')) ||
      (Platform.isWindows && !Platform.version.contains('windows_x64')) ||
      (Platform.isAndroid &&
          !(await DeviceInfoPlugin().androidInfo)
              .supportedAbis
              .contains('arm64-v8a'))) {
    throw const FormatException('No matching installer for this architecture');
  }
  final response = await http.get(Uri.parse(_api), headers: {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'MiaoDesk/${info.version}',
  }).timeout(const Duration(seconds: 12));
  if (response.statusCode != 200) {
    throw HttpException('HTTP ${response.statusCode}');
  }
  final data =
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  return MiaoRelease.newer(
      data, Platform.operatingSystem, info.version, info.buildNumber);
}

Future<void> checkMiaoDeskUpdate(BuildContext context,
    {bool automatic = false}) async {
  if (Platform.isIOS) {
    if (!automatic) await _testFlight(context);
    return;
  }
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
  try {
    release = await _query();
  } catch (e) {
    failed = true;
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
  final message = failed
      ? (zh
          ? '请稍后重试，或在 GitHub 查看可用的安装包。'
          : 'Try again later or view installers on GitHub.')
      : update == null
          ? (zh ? '妙连已是最新发布版本。' : 'MiaoDesk is up to date.')
          : (zh
              ? '从 GitHub 下载安装包。请先结束远程会话，再打开安装包完成升级。'
              : 'Download the installer from GitHub. End remote sessions before running it.');
  final open = await showAdaptiveDialog<bool>(
    context: context,
    builder: (c) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(message),
      actions: [
        _button(c, zh ? '关闭' : 'Close', () => Navigator.pop(c, false)),
        if (failed || update != null)
          _button(c, failed ? 'GitHub' : (zh ? '下载更新' : 'Download update'),
              () => Navigator.pop(c, true)),
      ],
    ),
  );
  if (open == true && context.mounted) {
    await _open(context, update?.download ?? Uri.parse(_latest));
  }
}

Future<void> showMiaoDeskAbout(BuildContext context) async {
  final zh = _zh(context);
  final info = await PackageInfo.fromPlatform();
  if (!context.mounted) return;
  final source = '$_repo/tree/v${info.version}-build.${info.buildNumber}';
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(zh ? '妙连 · MiaoDesk' : 'MiaoDesk'),
      content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${info.version} (${info.buildNumber})'),
              const SizedBox(height: 12),
              Text(zh
                  ? '基于 RustDesk 独立修改，按 GNU AGPL v3 发布，不提供担保。所有远程用户均可免费获取对应源码。'
                  : 'An independent modification of RustDesk under GNU AGPL v3, without warranty. Corresponding source is freely available to all remote users.'),
              const SizedBox(height: 8),
              const Text('© Purslane Tech Pte. Ltd. & RustDesk contributors'),
              const Divider(),
              Wrap(children: [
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
                    onPressed: () => showLicensePage(
                        context: c, applicationName: 'MiaoDesk'),
                    child: Text(zh ? '第三方许可' : 'Third-party licenses')),
              ]),
            ],
          ))),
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
