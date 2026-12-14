import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../common.dart';
import '../received_files.dart';
import '../widgets/ios_workspace_style.dart';

class ReceivedFilesPage extends StatefulWidget {
  const ReceivedFilesPage({super.key, this.folder});

  final String? folder;

  @override
  State<ReceivedFilesPage> createState() => _ReceivedFilesPageState();
}

class _ReceivedFilesPageState extends State<ReceivedFilesPage> {
  late Future<List<ReceivedFile>> _items = ReceivedFiles.list(widget.folder);
  bool _exporting = false;

  Future<void> _refresh() async {
    setState(() {
      _items = ReceivedFiles.list(widget.folder);
    });
    // The FutureBuilder renders storage errors and provides a retry.
    await _items.onError((_, __) => <ReceivedFile>[]);
  }

  Future<void> _open(ReceivedFile item) async {
    if (_exporting) return;
    if (item.folder) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ReceivedFilesPage(folder: item.relative),
      ));
      return;
    }
    setState(() => _exporting = true);
    try {
      final saved = await ReceivedFiles.export(item);
      if (saved && mounted) showToast(translate('Successful'));
    } catch (error) {
      debugPrint('Received file export failed: ${error.runtimeType}');
      if (mounted) {
        showToast('${translate("Save as")} · ${translate("Failed")}');
        await _refresh();
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final folder = widget.folder;
    final title =
        folder == null ? translate('Received files') : p.basename(folder);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final hint = zh
        ? '显示妙连最近接收的 ${ReceivedFiles.limit} 个项目。轻点文件可另存副本。'
        : 'Your last ${ReceivedFiles.limit} transfers to MiaoDesk appear here. Tap a file to save a copy.';
    final otherFolders = zh
        ? '存到其他文件夹的文件，请在系统文件管理器中查看。'
        : 'Find files saved to other folders in your system file manager.';
    return Theme(
      data: IosWorkspaceStyle.theme(Theme.of(context)),
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: IosWorkspaceStyle.gutter + 44,
          leading: Padding(
            padding: const EdgeInsetsDirectional.only(
                start: IosWorkspaceStyle.gutter),
            child: Center(
              child: Material(
                color: Colors.transparent,
                shape: CircleBorder(
                    side:
                        BorderSide(color: IosWorkspaceStyle.divider(context))),
                child:
                    const SizedBox.square(dimension: 44, child: BackButton()),
              ),
            ),
          ),
          titleSpacing: 10,
          title: Text(title, overflow: TextOverflow.ellipsis),
        ),
        body: SafeArea(
          top: false,
          child: FutureBuilder<List<ReceivedFile>>(
            future: _items,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                    child: TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  onPressed: _refresh,
                  label: Text(zh
                      ? '无法读取文件，点此重试'
                      : 'Couldn’t load files. Tap to retry.'),
                ));
              }
              if (!snapshot.hasData) {
                return const Center(
                    child: CircularProgressIndicator.adaptive());
              }
              final items = snapshot.requireData;
              return RefreshIndicator.adaptive(
                onRefresh: _refresh,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(IosWorkspaceStyle.gutter,
                      12, IosWorkspaceStyle.gutter, 28),
                  itemCount: items.length + 1,
                  itemBuilder: (context, i) {
                    if (i == items.length) {
                      return Column(children: [
                        if (items.isEmpty)
                          Padding(
                            padding: EdgeInsets.only(
                                top: MediaQuery.sizeOf(context).height * .19,
                                bottom: 4),
                            child: Column(children: [
                              Icon(
                                  folder == null
                                      ? Icons.move_to_inbox_outlined
                                      : Icons.folder_open,
                                  size: 48,
                                  color:
                                      IosWorkspaceStyle.secondaryText(context)),
                              const SizedBox(height: 12),
                              Text(
                                  folder != null
                                      ? translate('Empty Directory')
                                      : (zh
                                          ? '暂无已接收文件'
                                          : 'No files received yet'),
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600)),
                            ]),
                          ),
                        if (folder == null)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            child: Text(
                                isAndroid ? '$hint $otherFolders' : hint,
                                textAlign: items.isEmpty
                                    ? TextAlign.center
                                    : TextAlign.start,
                                style: TextStyle(
                                    fontSize: 13,
                                    height: 1.45,
                                    color: IosWorkspaceStyle.secondaryText(
                                        context))),
                          ),
                      ]);
                    }
                    return _row(context, items[i],
                        first: i == 0, last: i == items.length - 1);
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, ReceivedFile item,
      {required bool first, required bool last}) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final date =
        MaterialLocalizations.of(context).formatShortDate(item.stat.modified);
    final parent = p.dirname(item.relative);
    final details = [
      if (widget.folder == null && parent != '.') parent,
      if (!item.folder)
        item.stat.size < 1024
            ? '${item.stat.size} B'
            : readableFileSize(item.stat.size.toDouble()),
      date,
    ];
    const radius = Radius.circular(IosWorkspaceStyle.radius);
    return Material(
      color: IosWorkspaceStyle.surface(context),
      borderRadius: BorderRadius.vertical(
          top: first ? radius : Radius.zero,
          bottom: last ? radius : Radius.zero),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: Icon(
              item.folder
                  ? Icons.folder_rounded
                  : Icons.insert_drive_file_outlined,
              color: accent,
              size: 28),
          title: Text(item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
          subtitle: Text(details.join('  ·  '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  color: IosWorkspaceStyle.secondaryText(context))),
          trailing: item.folder
              ? Icon(Icons.chevron_right,
                  color: IosWorkspaceStyle.secondaryText(context))
              : Icon(Icons.save_alt_rounded,
                  color: accent, semanticLabel: translate('Save as')),
          onTap: _exporting ? null : () => _open(item),
        ),
        if (!last)
          Divider(
              height: 1,
              thickness: .5,
              indent: 60,
              color: IosWorkspaceStyle.divider(context)),
      ]),
    );
  }
}
