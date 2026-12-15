import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'website_inbox.dart';

import '../../common.dart' hide Dialog;
import '../../common/miaodesk_release.dart';
import '../../models/platform_model.dart';
import '../../models/miao_account.dart';
import 'mac_workspace_style.dart';

class DesktopMessageCenter extends StatefulWidget {
  const DesktopMessageCenter({
    super.key,
    this.inbox,
    required this.load,
    required this.read,
    required this.save,
    required this.close,
    required this.drag,
  });
  final Future<List<MiaoAnnouncement>> Function() load;
  final WebsiteInbox? inbox;
  final Set<int> read;
  final Future<void> Function(Set<int>) save;
  final VoidCallback close;
  final VoidCallback drag;

  static const _key = 'miaodesk-read-announcements';
  static Future<void> open(BuildContext context, WebsiteInbox inbox) async {
    inbox.refresh();
    await showDialog<void>(
        context: context,
        builder: (dialog) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
                width: 600,
                height: 640,
                child: ListenableBuilder(
                    listenable: inbox,
                    builder: (_, __) => DesktopMessageCenter(
                        key: ValueKey(inbox.generation),
                        load: () async => inbox.rows,
                        read: inbox.read,
                        save: inbox.mark,
                        close: () => Navigator.of(dialog).pop(),
                        drag: () {},
                        inbox: inbox)))));
  }

  factory DesktopMessageCenter.window(int id) {
    final window = WindowController.fromWindowId(id);
    return DesktopMessageCenter(
      load: () async {
        final origin = miaoAccountOrigin(await bind.mainGetApiServer());
        if (origin == null) throw const FormatException();
        return MiaoAnnouncement.website(
            (await miaoAccount.messages(origin, null))['messages']);
      },
      read: bind
          .mainGetLocalOption(key: _key)
          .split(',')
          .map(int.tryParse)
          .whereType<int>()
          .toSet(),
      save: (ids) => bind.mainSetLocalOption(key: _key, value: ids.join(',')),
      close: window.close,
      drag: window.startDragging,
    );
  }

  @override
  State<DesktopMessageCenter> createState() => _DesktopMessageCenterState();
}

class _DesktopMessageCenterState extends State<DesktopMessageCenter> {
  late Future<List<MiaoAnnouncement>> _feed = widget.load();
  late Set<int> _read = widget.read;
  MiaoAnnouncement? _selected;
  bool _saving = false;
  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void didUpdateWidget(DesktopMessageCenter oldWidget) {
    super.didUpdateWidget(oldWidget);
    final inbox = widget.inbox;
    if (inbox == null) return;
    _read = inbox.read;
    if (!inbox.rows.any((row) => row.id == _selected?.id)) _selected = null;
  }

  void _back() {
    if (_selected == null) {
      widget.close();
    } else {
      setState(() => _selected = null);
    }
  }

  Future<void> _markRead(Set<int> ids) async {
    if (_saving || _read.containsAll(ids)) return;
    setState(() => _saving = true);
    try {
      final next = _read.union(ids);
      await widget.save(next);
      if (mounted) setState(() => _read = next);
    } catch (e) {
      debugPrint('Could not mark announcements read: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_zh ? '未能保存已读状态' : 'Could not save read status')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _back,
          const SingleActivator(LogicalKeyboardKey.keyW, meta: true):
              widget.close,
        },
        child: Focus(
            autofocus: true,
            child: Scaffold(
                backgroundColor: const Color(0xffededed),
                body: FutureBuilder<List<MiaoAnnouncement>>(
                    future: _feed,
                    builder: (context, snapshot) {
                      final inbox = widget.inbox;
                      final rows = inbox?.rows ??
                          snapshot.data ??
                          const <MiaoAnnouncement>[];
                      final unread =
                          rows.map((e) => e.id).toSet().difference(_read);
                      return Column(children: [
                        _header(unread),
                        const Divider(height: 1, color: macLine),
                        if (inbox != null && inbox.offline)
                          TextButton(
                              onPressed: inbox.refresh,
                              child:
                                  Text(_zh ? '同步失败，点击重试' : 'Offline · Retry')),
                        Expanded(child: _body(snapshot, rows)),
                      ]);
                    }))));
  }

  Widget _header(Set<int> unread) {
    return GestureDetector(
      onPanStart: (_) => widget.drag(),
      child: Container(
        color: Colors.white,
        height: 52,
        padding: EdgeInsets.only(
            left: isMacOS && widget.inbox == null ? 96 : 10, right: 8),
        child: Row(children: [
          SizedBox.square(
            dimension: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(
                  shape: BoxShape.circle, border: Border.all(color: macLine)),
              child: IconButton(
                onPressed: _back,
                tooltip: _zh ? '返回' : 'Back',
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    size: 16, color: Colors.black54),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
              child: Text(_zh ? '消息中心' : 'Message center',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600))),
          if (_selected == null)
            OutlinedButton.icon(
              onPressed:
                  _saving || unread.isEmpty ? null : () => _markRead(unread),
              style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black87,
                  visualDensity: VisualDensity.standard,
                  minimumSize: const Size(90, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: const StadiumBorder(),
                  side: const BorderSide(color: macLine),
                  textStyle: const TextStyle(fontSize: 12)),
              icon: const Icon(Icons.mark_email_read_outlined, size: 16),
              label: Text(_zh ? '一键已读' : 'Mark all read'),
            ),
          if (isWindows || widget.inbox != null)
            CloseButton(onPressed: widget.close),
        ]),
      ),
    );
  }

  Widget _body(AsyncSnapshot<List<MiaoAnnouncement>> snapshot,
      List<MiaoAnnouncement> rows) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (snapshot.hasError) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_zh ? '暂时无法加载公告' : 'Could not load announcements'),
        TextButton(
            onPressed: () => setState(() {
                  _feed = widget.load();
                }),
            child: Text(_zh ? '重试' : 'Retry')),
      ]));
    }
    if (rows.isEmpty) return Center(child: Text(_zh ? '暂无消息' : 'No messages'));
    const padding = EdgeInsets.symmetric(vertical: 20, horizontal: 30);
    final detail = _selected;
    if (detail != null) {
      return ListView(padding: padding, children: [
        Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _metadata(detail),
                      const SizedBox(height: 8),
                      SelectableText(detail.title,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600)),
                      const Divider(height: 30),
                      SelectableText(detail.body,
                          style: const TextStyle(fontSize: 14, height: 1.6)),
                    ]))),
      ]);
    }
    return ListView.separated(
      key: const PageStorageKey('announcements'),
      padding: padding,
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) => _row(rows[i]),
    );
  }

  Widget _metadata(MiaoAnnouncement item) => Text(
      "${item.personal ? (_zh ? '账号消息' : 'Account message') : (_zh ? '公告消息' : 'Announcement')}    "
      "${item.published.toIso8601String().split('T').first}",
      style: const TextStyle(fontSize: 12, color: Color(0xff858585)));

  Widget _row(MiaoAnnouncement item) {
    final read = _read.contains(item.id);
    return Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _saving
              ? null
              : () {
                  setState(() => _selected = item);
                  _markRead({item.id});
                },
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(children: [
                Badge(
                    isLabelVisible: !read,
                    child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                            color: item.personal ? macBlue : const Color(0xffeba729),
                            borderRadius: BorderRadius.circular(8)),
                        child: Icon(item.personal ? Icons.mail_outline : Icons.campaign_outlined,
                            size: 27, color: Colors.white))),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      _metadata(item),
                      const SizedBox(height: 4),
                      Text(item.title,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                              fontSize: 16,
                              color: read
                                  ? const Color(0xff666666)
                                  : Colors.black87,
                              fontWeight:
                                  read ? FontWeight.normal : FontWeight.w600)),
                    ])),
                const Icon(Icons.chevron_right_rounded,
                    color: Colors.black54, size: 20),
              ])),
        ));
  }
}
