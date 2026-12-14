import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;

import '../../common.dart' show translate;
import '../../common/formatter/id_formatter.dart';

class DeviceRenameDialog extends StatefulWidget {
  const DeviceRenameDialog({super.key, required this.id, required this.alias});

  final String id;
  final String alias;

  @override
  State<DeviceRenameDialog> createState() => _DeviceRenameDialogState();
}

class _DeviceRenameDialogState extends State<DeviceRenameDialog> {
  late final _name = TextEditingController(text: widget.alias);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name != widget.alias) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: Text(translate('Rename')),
      content: Column(children: [
        Text(formatID(widget.id), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 12),
        CupertinoTextField(
          controller: _name,
          autofocus: true,
          placeholder: translate('Name'),
          style: TextStyle(
            color: CupertinoColors.label.resolveFrom(context),
            fontSize: 16,
            letterSpacing: 0,
          ),
          suffixMode: OverlayVisibilityMode.editing,
          suffix: CupertinoButton(
            minSize: 36,
            padding: EdgeInsets.zero,
            onPressed: _name.clear,
            child: Icon(Icons.cancel,
                semanticLabel: translate('Clear'),
                size: 18,
                color: CupertinoColors.secondaryLabel.resolveFrom(context)),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
        ),
      ]),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(translate('Cancel')),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _name,
          builder: (context, value, _) => CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: value.text.trim() == widget.alias ? null : _save,
            child: Text(translate('Save')),
          ),
        ),
      ],
    );
  }
}
