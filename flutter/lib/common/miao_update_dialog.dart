part of 'miaodesk_release.dart';

bool _updating = false;
OverlayEntry? _downloadCard;
final _cardKey = GlobalKey<_UpdateDialogState>();

void _closeDownload() {
  final entry = _downloadCard;
  _downloadCard = null;
  entry?.remove();
  entry?.dispose();
}

Future<void> _installUpdate(BuildContext context, MiaoRelease update) async {
  if (_desktop) {
    if (_downloadCard != null) {
      _cardKey.currentState?.expand();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
        maintainState: true,
        builder: (_) => Positioned(
              right: 16,
              bottom: 16,
              child: _UpdateDialog(update, key: _cardKey),
            ));
    _downloadCard = entry;
    overlay.insert(entry);
    return;
  }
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
  const _UpdateDialog(this.release, {super.key});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  http.Client? client;
  int received = 0;
  bool installing = false;
  bool collapsed = false;
  bool cancelled = false;
  void expand() => setState(() => collapsed = false);

  void cancelDownload() {
    cancelled = true;
    client?.close();
    _closeDownload();
  }

  String? error;
  bool blocked = false;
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
        final cache = await getTemporaryDirectory();
        dir = await cache.createTemp('miaodesk-update-');
        if (!mounted || cancelled) return;
        final file = File('${dir.path}/${release.download.pathSegments.last}');
        await downloadMiaoPackage(
            connection, release.download, file, release.size, release.digest,
            (bytes) {
          if (mounted &&
              !cancelled &&
              (received == 0 ||
                  bytes < received ||
                  bytes == 0 ||
                  bytes == release.size ||
                  bytes - received >= (release.size ~/ 500).clamp(1, 16384))) {
            setState(() => received = bytes);
          }
        }, assetId: release.assetId, cache: cache, cancelled: () => cancelled || !mounted);
        if (!mounted ||
            cancelled ||
            (!_desktop && ModalRoute.of(context)?.isCurrent != true)) return;
        setState(() => verified = file);
        if (_desktop) return;
      }
      setState(() {
        installing = true;
        blocked = false;
      });
      if (_desktop) {
        var safe = false;
        try {
          final status = jsonDecode(await bind.mainGetConnectStatus());
          safe = status['video_conn_count'] == 0 &&
              !rustDeskWinManager
                  .getActiveWindows()
                  .any((id) => id != kWindowMainId);
        } catch (_) {
          debugPrint('Cannot determine active session status');
        }
        if (!mounted) return;
        if (!safe) {
          setState(() {
            blocked = true;
            installing = false;
          });
          return;
        }
      }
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
      if (mounted) {
        if (_desktop) {
          _closeDownload();
        } else {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      if (!mounted || cancelled) return;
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
        if (e is TimeoutException && !installing) {
          error = zh
              ? '下载超时，请重试或手动下载。'
              : 'Download timed out. Retry or download manually.';
        }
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
    final waiting = received == 0 && !installing && error == null;
    final connecting = zh ? '正在连接下载服务器…' : 'Connecting to download server…';
    final manual = TextButton(
        onPressed: () => _manualDownload(context, r.download),
        child: Text(zh ? '手动下载' : 'Manual download'));
    final title = 'MiaoDesk ${r.label}';
    String mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);
    final amount = received < 1048576
        ? '${(received / 1024).toStringAsFixed(1)} KB / ${mb(r.size)} MB'
        : '${mb(received)} / ${mb(r.size)} MB';
    final percent = progress < .01 ? '<1%' : '${(progress * 100).floor()}%';
    final body = Column(mainAxisSize: MainAxisSize.min, children: [
      if (error == null) ...[
        LinearProgressIndicator(value: installing || waiting ? null : progress),
        const SizedBox(height: 12),
      ],
      Text(waiting
          ? connecting
          : error ??
              (installing
                  ? (zh
                      ? '正在验证安装包身份并准备安装…'
                      : 'Checking package identity and preparing installation…')
                  : received == r.size
                      ? (zh ? '正在校验文件…' : 'Verifying file…')
                      : '$percent    $amount')),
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
    if (_desktop) {
      final ready = verified != null && !installing;
      final status = error ??
          (installing
              ? (zh ? '正在安装…' : 'Installing…')
              : blocked
                  ? (zh ? '请结束远程会话后重试。' : 'End remote sessions and retry.')
                  : ready
                      ? (zh
                          ? '已校验。请先结束远程会话，再安装并重启。'
                          : 'Verified. End remote sessions before restarting.')
                      : received == r.size
                          ? (zh ? '正在校验…' : 'Verifying…')
                          : amount);
      return Material(
          color: Theme.of(context).colorScheme.surface,
          elevation: 8,
          shadowColor: Colors.black38,
          borderRadius: BorderRadius.circular(14),
          child: collapsed
              ? TextButton.icon(
                  onPressed: expand,
                  icon: Icon(
                      error != null
                          ? Icons.error_outline
                          : ready
                              ? Icons.check_circle_outline
                              : Icons.downloading,
                      size: 17),
                  label: Text(error != null
                      ? again
                      : ready
                          ? (zh ? '待安装' : 'Ready')
                          : waiting
                              ? (zh ? '连接中…' : 'Connecting…')
                              : percent),
                )
              : SizedBox(
                  width: 280,
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 10, 10),
                      child: DefaultTextStyle(
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .copyWith(fontSize: 12),
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Expanded(
                                      child: Text(title,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13))),
                                  IconButton(
                                      tooltip: zh ? '收起' : 'Collapse',
                                      constraints:
                                          const BoxConstraints.tightFor(
                                              width: 28, height: 28),
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(
                                          Icons.keyboard_arrow_down,
                                          size: 18),
                                      onPressed: () =>
                                          setState(() => collapsed = true))
                                ]),
                                if (error == null && !ready)
                                  LinearProgressIndicator(
                                      value: installing || waiting
                                          ? null
                                          : progress,
                                      minHeight: 3),
                                const SizedBox(height: 8),
                                Text(waiting ? connecting : status,
                                    style: error == null
                                        ? null
                                        : TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error)),
                                if (!installing)
                                  Wrap(
                                      alignment: WrapAlignment.end,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (!ready && error == null && !waiting)
                                          Text(percent),
                                        if (!ready) manual,
                                        TextButton(
                                            onPressed: cancelDownload,
                                            child: Text(cancel)),
                                        if (error != null || ready)
                                          MiaoDesktopDialogButton(
                                              primary: true,
                                              label: ready
                                                  ? (zh
                                                      ? '安装并重启'
                                                      : 'Install and restart')
                                                  : again,
                                              onPressed: ready ? _run : retry),
                                      ])
                              ])))));
    }
    return PopScope(
        canPop: !installing,
        child: AlertDialog(title: Text(title), content: body, actions: [
          if (!installing && verified == null) manual,
          if (!installing)
            TextButton(
                onPressed: () => Navigator.pop(context), child: Text(cancel)),
          if (error != null) TextButton(onPressed: retry, child: Text(again)),
        ]));
  }
}
