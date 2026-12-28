import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../desktop/pages/desktop_home_page.dart'
    show canUseWorkspaceSensitiveAction;
import '../../models/miao_account.dart';

Uint8List prepareMemberAvatar(Uint8List input) {
  final decoded = img.decodeImage(input, frame: 0);
  if (decoded == null) throw const FormatException();
  final original = img.bakeOrientation(decoded);
  final edge = math.min(original.width, original.height);
  for (final limit in [512, 320, 192, 128]) {
    final size = math.min(edge, limit);
    final square = img.Image(width: size, height: size);
    img.fill(square, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(
        square,
        img.copyResizeCropSquare(original,
            size: size, interpolation: img.Interpolation.linear));
    for (final quality in [87, 70, 52]) {
      final jpeg = img.encodeJpg(square, quality: quality);
      if (jpeg.length <= 32768) return jpeg;
    }
  }
  throw const FormatException();
}

void editMemberAvatar(BuildContext context,
    {required int generation, required Uint8List? original}) {
  if (!context.mounted || generation != miaoAccount.generation) return;
  showDialog<void>(
      context: context,
      builder: (_) => _PhotoEditor(generation: generation, original: original));
}

class MemberAvatar extends StatelessWidget {
  const MemberAvatar(
      {super.key,
      required this.size,
      required this.fallback,
      this.editable = false});
  final double size;
  final Widget fallback;
  final bool editable;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: miaoAccount,
      builder: (context, _) {
        final owner = miaoAccount.inboxOwner;
        if (owner.isEmpty) return fallback;
        final bytes = miaoAccount.directoryFor(owner)?.avatar;
        final generation = miaoAccount.generation;
        final image = bytes == null
            ? fallback
            : ClipOval(
                child: Image.memory(bytes,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallback));
        if (!editable) return image;
        return Tooltip(
            message: Localizations.localeOf(context).languageCode == 'zh'
                ? '编辑头像'
                : 'Edit photo',
            child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => editMemberAvatar(context,
                    generation: generation, original: bytes),
                child: Stack(children: [
                  image,
                  const Positioned(
                      bottom: 0,
                      right: 0,
                      child: CircleAvatar(
                          radius: 10,
                          backgroundColor: Color(0xff287af1),
                          child: Icon(Icons.photo_camera_outlined,
                              color: Colors.white, size: 13))),
                ])));
      });
}

class _PhotoEditor extends StatefulWidget {
  const _PhotoEditor({required this.generation, this.original});
  final int generation;
  final Uint8List? original;
  @override
  State<_PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<_PhotoEditor> {
  late Uint8List? preview = widget.original;
  bool working = false;
  String? error;
  bool get current => mounted && widget.generation == miaoAccount.generation;
  bool get zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void initState() {
    super.initState();
    miaoAccount.addListener(_changed);
  }

  void _changed() {
    if (!current) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive)
        Navigator.of(context).removeRoute(route);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    miaoAccount.removeListener(_changed);
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      working = true;
      error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1024,
          maxHeight: 1024,
          requestFullMetadata: false);
      if (file == null || !current) return;
      if (await file.length() > 20 * 1024 * 1024) throw const FormatException();
      final data = await compute(prepareMemberAvatar, await file.readAsBytes());
      if (current) preview = data;
    } catch (_) {
      if (current)
        error = zh
            ? '无法读取图片，请选择较小的 JPEG 或 PNG'
            : 'Choose a smaller JPEG or PNG image.';
    } finally {
      if (current) setState(() => working = false);
    }
  }

  Future<void> _save() async {
    if (!current || working) return;
    setState(() {
      working = true;
      error = null;
    });
    final allowed = await canUseWorkspaceSensitiveAction();
    if (!current) return;
    final ok = allowed && await miaoAccount.setAvatar(preview);
    if (!current) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        working = false;
        error = zh ? '头像保存失败，请重试' : 'Could not save photo. Please retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => !current
      ? const SizedBox.shrink()
      : AlertDialog(
          title: Text(zh ? '编辑头像' : 'Edit photo',
              style: const TextStyle(fontSize: 16)),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(
                radius: 54,
                backgroundImage: preview == null ? null : MemoryImage(preview!),
                child: preview == null
                    ? const Icon(Icons.person, size: 52)
                    : null),
            const SizedBox(height: 10),
            TextButton(
                onPressed: working ? null : _pick,
                child: Text(preview == null
                    ? (zh ? '上传头像' : 'Choose photo')
                    : (zh ? '更换头像' : 'Change photo'))),
            if (preview != null)
              TextButton(
                  onPressed: working
                      ? null
                      : () => setState(() {
                            preview = null;
                            error = null;
                          }),
                  child: Text(zh ? '恢复默认' : 'Restore default')),
            if (working) const LinearProgressIndicator(),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
          ]),
          actions: [
              TextButton(
                  onPressed: working ? null : () => Navigator.pop(context),
                  child: Text(zh ? '取消' : 'Cancel')),
              FilledButton(
                  onPressed:
                      working || miaoAccount.busy || preview == widget.original
                          ? null
                          : _save,
                  child: Text(zh ? '保存' : 'Save')),
            ]);
}
