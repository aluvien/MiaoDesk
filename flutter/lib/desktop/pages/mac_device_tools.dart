import 'package:flutter/material.dart';

Future<List<String>?> showMacDeviceTools(BuildContext context,
    {required List<String> order,
    required List<String> enabled,
    required bool zh,
    required String Function(String) label,
    required void Function(String) onTool}) async {
  final route = DialogRoute<_ToolResult>(
    context: context,
    builder: (_) => _DeviceToolsDialog(
        order: order, enabled: enabled, zh: zh, label: label),
  );
  final result = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  if (result?.tool != null) onTool(result!.tool!);
  return result?.order;
}

class _ToolResult {
  const _ToolResult({this.order, this.tool});
  final List<String>? order;
  final String? tool;
}

class _DeviceToolsDialog extends StatefulWidget {
  const _DeviceToolsDialog(
      {required this.order, required this.enabled, required this.zh, required this.label});
  final List<String> order;
  final List<String> enabled;
  final bool zh;
  final String Function(String) label;

  @override
  State<_DeviceToolsDialog> createState() => _DeviceToolsDialogState();
}

class _DeviceToolsDialogState extends State<_DeviceToolsDialog> {
  late final List<String> pending = List.of(widget.order);
  bool sorting = false;

  bool get changed {
    for (var i = 0; i < pending.length; i++) {
      if (pending[i] != widget.order[i]) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final zh = widget.zh;
    final height = MediaQuery.sizeOf(context).height;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 540,
        height: (height - 32).clamp(0.0, 652.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 37),
            child: Text(zh ? '更多工具' : 'More tools',
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              buildDefaultDragHandles: false,
              itemCount: pending.length,
              onReorder: (oldIndex, newIndex) => setState(() {
                final item = pending.removeAt(oldIndex);
                pending.insert(newIndex > oldIndex ? newIndex - 1 : newIndex, item);
              }),
              itemBuilder: (context, index) {
                final key = pending[index];
                final active = widget.enabled.contains(key);
                final color = active ? const Color(0xff424b55) : const Color(0xff9da5ac);
                final power = key == 'restart' || key == 'shutdown';
                return Padding(
                  key: ValueKey(key),
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Material(
                    color: power ? const Color(0xfff8f8f8) : const Color(0xffe6edf3),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                      side: BorderSide(color: power ? const Color(0xffededed) : const Color(0xffdbe3eb)),
                    ),
                    child: InkWell(
                      onTap: !sorting && active
                          ? () => Navigator.of(context).pop(_ToolResult(tool: key))
                          : null,
                      borderRadius: BorderRadius.circular(5),
                      child: SizedBox(height: 60, child: Row(children: [
                        const SizedBox(width: 20),
                        if (sorting) ...[
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.only(right: 22),
                              child: Icon(Icons.drag_indicator, size: 20, color: Color(0xff30373d)),
                            ),
                          ),
                        ],
                        macDeviceToolIcon(key, size: 23, color: color),
                        const SizedBox(width: 20),
                        Expanded(child: Text(widget.label(key),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, color: color))),
                        Icon(Icons.chevron_right, size: 18, color: color.withOpacity(.5)),
                        const SizedBox(width: 20),
                      ])),
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1, color: Color(0xffededed)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(children: [
              if (!sorting)
                _button(zh ? '调整顺序' : 'Reorder', () => setState(() => sorting = true)),
              const Spacer(),
              if (sorting)
                _button(zh ? '取消' : 'Cancel', () => setState(() {
                  pending.setAll(0, widget.order);
                  sorting = false;
                }))
              else
                _button(zh ? '关闭' : 'Close', () => Navigator.of(context).pop()),
              if (sorting) ...[
                const SizedBox(width: 8),
                _button(zh ? '保存' : 'Save', changed
                    ? () => Navigator.of(context).pop(_ToolResult(order: List.of(pending)))
                    : null),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _button(String text, VoidCallback? onPressed) => SizedBox(
    height: 24,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.standard,
        minimumSize: const Size(80, 24),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        backgroundColor: const Color(0xffededed),
        disabledBackgroundColor: const Color(0xfff4f4f4),
        foregroundColor: const Color(0xff303030),
        disabledForegroundColor: const Color(0xffb7b7b7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    ),
  );
}

Widget macDeviceToolIcon(String key, {required double size, required Color color}) {
  if (key == 'restart') return Icon(Icons.restart_alt, size: size, color: color);
  if (key == 'shutdown') return Icon(Icons.power_settings_new, size: size, color: color);
  return CustomPaint(size: Size.square(size), painter: _ToolIconPainter(key, color));
}

class _ToolIconPainter extends CustomPainter {
  _ToolIconPainter(this.keyName, this.color);
  final String keyName;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()..color = color..style = PaintingStyle.stroke
      ..strokeWidth = 1.3..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    if (keyName == 'file_transfer') {
      final folder = Path()..moveTo(8, 18)..lineTo(5, 18)..quadraticBezierTo(3, 18, 3, 16)..lineTo(3, 5)..quadraticBezierTo(3, 3, 5, 3)
        ..lineTo(9, 3)..lineTo(11, 5)..lineTo(19, 5)..quadraticBezierTo(21, 5, 21, 7);
      canvas.drawPath(folder, paint);
      canvas.drawLine(const Offset(3, 7), const Offset(21, 7), paint);
      canvas.drawLine(const Offset(12, 12), const Offset(21, 12), paint);
      canvas.drawLine(const Offset(14, 10), const Offset(12, 12), paint);
      canvas.drawLine(const Offset(14, 14), const Offset(12, 12), paint);
      canvas.drawLine(const Offset(21, 18), const Offset(12, 18), paint);
      canvas.drawLine(const Offset(19, 16), const Offset(21, 18), paint);
      canvas.drawLine(const Offset(19, 20), const Offset(21, 18), paint);
    } else if (keyName == 'view_only' || keyName == 'terminal') {
      canvas.drawRRect(RRect.fromRectAndRadius(
          keyName == 'view_only' ? const Rect.fromLTWH(1, 4, 22, 16) : const Rect.fromLTWH(2, 4, 20, 16),
          const Radius.circular(2)), paint);
      if (keyName == 'view_only') {
        canvas.drawPath(Path()..moveTo(10, 8)..lineTo(16, 12)..lineTo(10, 16)..close(), paint);
      } else {
        canvas.drawPath(Path()..moveTo(6, 9)..lineTo(9, 11.5)..lineTo(6, 14), paint);
        canvas.drawLine(const Offset(11, 15), const Offset(16, 15), paint);
      }
    } else if (keyName == 'port_forward') {
      for (final x in [2.0, 14.0]) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 4, 8, 16),
            const Radius.circular(3)), paint);
        canvas.drawCircle(Offset(x + 4, x == 2 ? 8 : 16), .7, paint);
      }
      canvas.drawLine(const Offset(10, 12), const Offset(14, 12), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ToolIconPainter oldDelegate) =>
      oldDelegate.keyName != keyName || oldDelegate.color != color;
}
