part of 'miaodesk_release.dart';

bool _updating = false;

Future<void> _installUpdate(BuildContext context, MiaoRelease update) async {
  if (_updating) return;
  _updating = true;
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(update),
    );
  } finally {
    _updating = false;
  }
}

class _UpdateDialog extends StatefulWidget {
  final MiaoRelease release;
  const _UpdateDialog(this.release);

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  http.Client? client;
  int received = 0;
  bool installing = false;
  String? error;
  File? verified;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  @override
  void dispose() {
    client?.close();
    final cached = verified;
    if (cached != null) _clean(cached.parent);
    super.dispose();
  }

  Future<void> _clean(Directory dir) async {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      debugPrint('MiaoDesk update cache cleanup failed');
    }
  }

  Future<void> _run() async {
    final release = widget.release;
    final zh = _zh(context);
    final connection = client = http.Client();
    Directory? dir;
    try {
      if (verified == null) {
        dir = await (await getTemporaryDirectory())
            .createTemp('miaodesk-update-');
        if (!mounted) return;
        final file = File('${dir.path}/${release.download.pathSegments.last}');
        await downloadMiaoPackage(
            connection, release.download, file, release.size, release.digest,
            (bytes) {
          if (mounted &&
              (bytes == release.size ||
                  bytes - received >= release.size ~/ 500)) {
            setState(() => received = bytes);
          }
        });
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        verified = file;
      }
      setState(() => installing = true);
      if (Platform.isMacOS) {
        await installMiaoMac(verified!, release.digest, release.version);
      } else if (Platform.isWindows) {
        await installMiaoWindows(
            verified!, release.digest, release.version, release.signature);
      } else if (Platform.isAndroid) {
        final opened = await const MethodChannel('miaodesk/update')
            .invokeMethod<bool>('install', verified!.path);
        if (opened != true) {
          throw const FormatException('Installer unavailable');
        }
      } else {
        throw UnsupportedError('Unsupported platform');
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      final permission = e is PlatformException && e.code == 'unknown_sources';
      if (!permission && verified != null) {
        dir = verified!.parent;
        verified = null;
      }
      setState(() {
        error = permission
            ? (zh
                ? '请在系统设置中允许妙连安装应用，返回后重试。'
                : 'Allow MiaoDesk to install apps in Settings, then retry.')
            : installing
                ? (zh
                    ? '无法安全安装。请结束远程会话并检查安装位置、签名及写入权限。'
                    : 'Cannot install safely. End sessions and check the install location, signature and permissions.')
                : e is FormatException
                    ? (zh
                        ? '安装包校验失败，已停止更新。'
                        : 'Package verification failed. Update stopped.')
                    : (zh
                        ? '下载失败，请检查网络和可用空间。'
                        : 'Download failed. Check your network and free space.');
        installing = false;
      });
    } finally {
      connection.close();
      if (dir != null && verified == null) await _clean(dir);
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = _zh(context);
    final r = widget.release;
    final progress = received / r.size;
    final title = 'MiaoDesk ${r.label}';
    String mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);
    final body = Column(mainAxisSize: MainAxisSize.min, children: [
      if (error == null) ...[
        LinearProgressIndicator(value: installing ? null : progress),
        const SizedBox(height: 12),
      ],
      Text(error ??
          (installing
              ? (zh
                  ? '正在验证安装包身份并准备安装…'
                  : 'Checking package identity and preparing installation…')
              : received == r.size
                  ? (zh ? '正在校验文件…' : 'Verifying file…')
                  : '${(progress * 100).floor()}%    ${mb(received)} / ${mb(r.size)} MB')),
    ]);
    void retry() {
      setState(() {
        error = null;
        received = 0;
      });
      _run();
    }

    final cancel = zh ? '取消' : 'Cancel';
    final again = zh ? '重试' : 'Retry';
    return PopScope(
        canPop: !installing,
        child: _desktop
            ? MiaoDesktopDialog(title: title, content: body, actions: [
                if (!installing)
                  MiaoDesktopDialogButton(
                      label: cancel, onPressed: () => Navigator.pop(context)),
                if (error != null)
                  MiaoDesktopDialogButton(
                      label: again, primary: true, onPressed: retry),
              ])
            : AlertDialog(title: Text(title), content: body, actions: [
                if (!installing)
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(cancel)),
                if (error != null)
                  TextButton(onPressed: retry, child: Text(again)),
              ]));
  }
}
