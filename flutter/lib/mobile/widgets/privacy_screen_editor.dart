import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show appDisplayName, translate;
import 'package:image_picker/image_picker.dart';

import '../privacy_screen_image.dart';

class PrivacyScreenEditor extends StatefulWidget {
  const PrivacyScreenEditor({super.key, this.onUse, this.onSave, this.initialImage});

  final ValueChanged<Uint8List?>? onUse;
  final ValueChanged<Uint8List?>? onSave;
  final Uint8List? initialImage;

  @override
  State<PrivacyScreenEditor> createState() => _PrivacyScreenEditorState();
}

enum _Cover { custom, preset }

class _PrivacyScreenEditorState extends State<PrivacyScreenEditor> {
  static const _requirements = 'JPG or PNG, at least 1920 × 1080, up to 5 MB';
  static const _accent = Color(0xff3a7bfd);
  ui.Image? _image;
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    if (widget.onUse != null || widget.onSave != null) {
      _selected = _Cover.preset;
      final image = widget.initialImage;
      if (image != null) {
        _picking = true;
        _restore(image);
      }
    }
  }

  Future<void> _restore(Uint8List bytes) async {
    final image = await decodePrivacyScreen(bytes);
    if (!mounted) {
      image?.dispose();
      return;
    }
    setState(() {
      _picking = false;
      if (image == null) {
        _error = translate(_requirements);
        _selected = null;
      } else {
        _image = image;
        _bytes = bytes;
        _selected = _Cover.custom;
      }
    });
  }

  _Cover? _selected;
  bool _picking = false;
  bool _preview = false;
  String? _error;

  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';
  String get _previewOnly => widget.onUse != null
      ? (_zh
          ? '启用协作屏保，后续连接时自动尝试开启。'
          : 'Enable the shared screen and request it on future connections.')
      : widget.onSave != null
          ? (_zh ? '保存图片以备下次使用。' : 'Save the image for later use.')
      : _zh
          ? '仅供本机预览，暂不支持将图片设为被控端屏保。'
          : 'Preview only. This image can’t be applied to the remote device yet.';

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _chooseImage() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await ImagePicker()
          .pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      if (!mounted || file == null) return;
      final bytes = await file.length() <= maxPrivacyScreenBytes
          ? await file.readAsBytes()
          : null;
      final image = bytes == null ? null : await decodePrivacyScreen(bytes);
      if (!mounted) {
        image?.dispose();
        return;
      }
      if (image == null) {
        _error = _zh
            ? '请选择至少 1920 × 1080 且不超过 5 MB 的 JPG 或 PNG 图片。'
            : translate(_requirements);
        return;
      }
      _image?.dispose();
      _bytes = bytes;
      _image = image;
      _selected = _Cover.custom;
    } on Exception {
      if (mounted) {
        _error =
            _zh ? '无法打开图片，请重新选择。' : 'Couldn’t open the image. Try another one.';
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _art(_Cover cover) {
    if (cover == _Cover.custom) {
      return RawImage(image: _image, fit: BoxFit.contain);
    }
    return Center(
        child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.asset('assets/miaodesk.png',
                        width: 20, height: 20)),
                const SizedBox(width: 5),
                Text(appDisplayName,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ]),
              const SizedBox(height: 8),
              Text(
                  widget.onUse != null
                      ? (_zh ? '远程控制中' : 'Remote session in progress')
                      : _zh
                          ? '仅供本机预览，不会改变被控端画面'
                          : 'Local preview only · Remote display unchanged',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ])));
  }

  Widget _addImage(bool dark) {
    final muted = dark ? Colors.white60 : Colors.black54;
    return CustomPaint(
      foregroundPainter:
          _PrivacyOutline(dark ? Colors.white24 : Colors.black12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_picking)
            const CupertinoActivityIndicator()
          else
            CircleAvatar(
                radius: 22,
                backgroundColor:
                    dark ? Colors.white10 : Colors.black.withAlpha(12),
                child: Icon(Icons.add, color: muted, size: 22)),
          const SizedBox(height: 8),
          Flexible(
              child: Text(translate(_requirements),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: muted))),
        ]),
      ),
    );
  }

  Widget _card(_Cover cover, bool dark) {
    final custom = cover == _Cover.custom;
    final empty = custom && _image == null;
    final selected = _selected == cover;
    return AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(fit: StackFit.expand, children: [
          Semantics(
              button: true,
              selected: selected,
              label: translate(custom ? 'Custom' : 'Preset'),
              child: Material(
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  color: !empty
                      ? Colors.black
                      : dark
                          ? const Color(0xff303033)
                          : const Color(0xffe4e8ec),
                  child: InkWell(
                      onTap: _picking
                          ? null
                          : empty
                              ? _chooseImage
                              : () => setState(() => _selected = cover),
                      child: empty ? _addImage(dark) : _art(cover)))),
          if (selected)
            IgnorePointer(
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _accent, width: 2)),
                    child: const Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                            padding: EdgeInsets.all(9),
                            child: CircleAvatar(
                                radius: 11,
                                backgroundColor: _accent,
                                child: Icon(Icons.check,
                                    size: 16, color: Colors.white)))))),
          if (custom && !empty)
            Positioned(
                bottom: 8,
                right: 8,
                child: TextButton.icon(
                    onPressed: _picking ? null : _chooseImage,
                    style: TextButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white),
                    icon: const Icon(Icons.photo_library_outlined, size: 16),
                    label: Text(translate('Replace')))),
        ]));
  }

  Widget _fullPreview() => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _preview = false);
      },
      child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(fit: StackFit.expand, children: [
            Center(
                child:
                    AspectRatio(aspectRatio: 16 / 9, child: _art(_selected!))),
            SafeArea(
                child: Align(
                    alignment: Alignment.topLeft,
                    child: ColoredBox(
                        color: Colors.black54,
                        child: Row(children: [
                          IconButton(
                              tooltip: translate('Close'),
                              onPressed: () => setState(() => _preview = false),
                              icon:
                                  const Icon(Icons.close, color: Colors.white)),
                          Expanded(
                              child: Text(_zh ? '本机预览' : 'Local preview',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 14))),
                        ]))))
          ])));

  @override
  Widget build(BuildContext context) {
    if (_preview) return _fullPreview();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : Colors.black87;
    final muted = dark ? Colors.white60 : Colors.black54;
    final line = dark ? Colors.white24 : Colors.black12;
    final button = dark ? Colors.white10 : Colors.white38;
    final actionStyle = OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        side: BorderSide(color: line),
        minimumSize: const Size(56, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: _accent,
        disabledBackgroundColor: button,
        disabledForegroundColor: muted);
    return Scaffold(
        backgroundColor:
            dark ? const Color(0xff1c1c1e) : const Color(0xffeff3f6),
        body: SafeArea(
            child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                children: [
              Row(children: [
                OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.square(44),
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                        foregroundColor: ink,
                        backgroundColor: button,
                        side: BorderSide(color: line)),
                    onPressed: () => Navigator.pop(context),
                    child:
                        Icon(Icons.close, semanticLabel: translate('Close'))),
                Expanded(
                    child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        overflowAlignment: OverflowBarAlignment.end,
                        spacing: 12,
                        children: [
                      OutlinedButton(
                          style: actionStyle,
                          onPressed: _selected != null && !_picking
                              ? () => setState(() => _preview = true)
                              : null,
                          child: Text(translate('Preview'))),
                      if (widget.onSave != null)
                        OutlinedButton(
                            style: actionStyle,
                            onPressed: _selected == null || _picking ? null : () {
                              Navigator.pop(context);
                              widget.onSave!(_selected == _Cover.custom ? _bytes : null);
                            },
                            child: Text(_zh ? '仅保存图片' : 'Save image')),
                      if (widget.onUse != null || widget.onSave == null)
                      Tooltip(
                          message: _previewOnly,
                          child: OutlinedButton(
                              style: actionStyle,
                              onPressed: widget.onUse == null ||
                                      _picking ||
                                      _selected == null
                                  ? null
                                  : () {
                                      Navigator.pop(context);
                                      widget.onUse!(_selected == _Cover.custom
                                          ? _bytes
                                          : null);
                                    },
                              child: Text(widget.onSave == null ? translate('Use')
                                  : (_zh ? '启用协作屏保' : 'Enable shared screen')))),
                    ])),
              ]),
              const SizedBox(height: 22),
              for (final cover in _Cover.values) ...[
                Text(translate(cover == _Cover.preset ? 'Preset' : 'Custom'),
                    style: TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600, color: ink)),
                const SizedBox(height: 18),
                _card(cover, dark),
                if (cover == _Cover.custom && _error != null)
                  Semantics(
                      liveRegion: true,
                      child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_error!,
                              style: TextStyle(
                                  fontSize: 13,
                                  color:
                                      Theme.of(context).colorScheme.error)))),
                const SizedBox(height: 26)
              ],
              Text(_previewOnly, style: TextStyle(fontSize: 13, color: muted))
            ])));
  }
}

class _PrivacyOutline extends CustomPainter {
  const _PrivacyOutline(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(10)));
    final outline = path.computeMetrics().first;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (double d = 0; d < outline.length; d += 10) {
      canvas.drawPath(outline.extractPath(d, d + 5), paint);
    }
  }

  @override
  bool shouldRepaint(_PrivacyOutline oldDelegate) => oldDelegate.color != color;
}
