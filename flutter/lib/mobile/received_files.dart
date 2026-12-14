import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../common.dart';
import '../consts.dart';
import '../models/platform_model.dart';
import '../utils/android_documents.dart';
import '../utils/download_paths.dart';

class ReceivedFile {
  const ReceivedFile(this.relative, this.stat);

  final String relative;
  final FileStat stat;

  bool get folder => stat.type == FileSystemEntityType.directory;
  String get name => p.basename(relative);
}

/// Only index completed downloads. The local workspace can also contain
/// imported files, recordings and logs which don't belong in this list.
class ReceivedFiles {
  static const limit = 100;
  static const _key = 'mobile-received-files';
  static const _picker = MethodChannel('me.aluvien.miaodesk/received-files');
  static Future<void> _writes = Future.value();

  static Future<String> _root() async {
    final root = await (isAndroid
        ? AndroidDocuments.workspace()
        : bind.mainGetHomeDir());
    if (!p.isAbsolute(root) ||
        await FileSystemEntity.type(root, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw const FileSystemException('File storage unavailable');
    }
    return root;
  }

  static List<String> _receipts() {
    final saved = bind.getLocalFlutterOption(k: _key);
    if (saved.isEmpty) return [];
    try {
      final paths = jsonDecode(saved);
      if (paths is List) return paths.whereType<String>().take(limit).toList();
    } on FormatException {
      debugPrint('Invalid local received file list');
    }
    return [];
  }

  static Future<void> record(String destination) {
    // Bulk paste can complete several transfers before the first write returns.
    _writes = _writes.then((_) async {
      final root = await _root();
      if (!p.isWithin(root, destination)) return;
      final relative = p.relative(destination, from: root);
      if (await _read(root, relative) == null) return;
      final previous = _receipts();
      final latest = {relative, ...previous};
      await bind.setLocalFlutterOption(
          k: _key, v: jsonEncode(latest.take(limit).toList()));
    }).catchError((Object error) {
      debugPrint('Could not save received file entry: ${error.runtimeType}');
    });
    return _writes;
  }

  static Future<ReceivedFile?> _read(String root, String relative) async {
    if (p.isAbsolute(relative) ||
        relative
            .split('/')
            .any((part) => !DownloadPaths.validName(part, windows: false))) {
      return null;
    }
    final path = p.join(root, relative);
    try {
      await DownloadPaths.ensureNoLinks(root, path);
      final stat = await FileStat.stat(path);
      if (stat.type == FileSystemEntityType.file ||
          stat.type == FileSystemEntityType.directory) {
        return ReceivedFile(relative, stat);
      }
    } on FormatException {
      // Links are not transfer destinations.
      return null;
    } on FileSystemException {
      return null;
    }
    return null;
  }

  static Future<List<ReceivedFile>> list([String? folder]) async {
    await _writes;
    final root = await _root();
    if (folder == null) {
      final entries = await Future.wait(
          _receipts().map((relative) => _read(root, relative)));
      return entries.whereType<ReceivedFile>().toList();
    }
    if ((await _read(root, folder))?.folder != true) return [];
    final children = <ReceivedFile>[];
    await for (final entry
        in Directory(p.join(root, folder)).list(followLinks: false)) {
      final child = await _read(root, p.relative(entry.path, from: root));
      if (child != null) children.add(child);
    }
    children
        .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return children;
  }

  static Future<bool> export(ReceivedFile item) async {
    final root = await _root();
    if ((await _read(root, item.relative))?.folder != false) {
      throw const FileSystemException('File unavailable');
    }
    if (isIOS) {
      return await _picker.invokeMethod<bool>('export', item.relative) ?? false;
    }
    gFFI.ffiModel.beginAndroidDocumentPicker();
    try {
      return await gFFI.invokeMethod(
          AndroidChannel.kExportFile, {'path': p.join(root, item.relative)});
    } finally {
      gFFI.ffiModel.endAndroidDocumentPicker();
    }
  }
}
