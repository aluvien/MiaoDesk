import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;

import '../../common.dart' show translate;
import '../../common/formatter/id_formatter.dart';

class AddFavoriteDeviceDialog extends StatefulWidget {
  const AddFavoriteDeviceDialog({
    super.key,
    required this.localId,
    required this.favorites,
    required this.save,
  });

  final String localId;
  final List<String> favorites;
  final Future<String?> Function(String id, String alias) save;

  @override
  State<AddFavoriteDeviceDialog> createState() =>
      _AddFavoriteDeviceDialogState();
}

class _AddFavoriteDeviceDialogState extends State<AddFavoriteDeviceDialog> {
  final _id = IDTextEditingController();
  final _alias = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _alias.dispose();
    super.dispose();
  }

  String? get _validation {
    final id = _id.id;
    if (id.isEmpty) return null;
    if (id == trimID(widget.localId)) return 'Local device ID';
    if (widget.favorites.contains(id)) return 'Already exists';
    if (!RegExp(r'^[a-zA-Z0-9_.-]{1,64}$').hasMatch(id)) return 'Invalid ID';
    return null;
  }

  bool get _canSave => !_saving && _id.id.isNotEmpty && _validation == null;

  Widget _clearButton(TextEditingController controller) => CupertinoButton(
        minSize: 36,
        padding: EdgeInsets.zero,
        onPressed: _saving
            ? null
            : () {
                controller.clear();
                setState(() => _error = null);
              },
        child: Icon(Icons.cancel,
            semanticLabel: translate('Clear'),
            size: 18,
            color: CupertinoColors.secondaryLabel.resolveFrom(context)),
      );

  Future<void> _submit() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    String? error;
    try {
      error = await widget.save(_id.id, _alias.text.trim());
    } catch (_) {
      error = 'Failed';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _validation ?? _error;
    final style = TextStyle(
      color: CupertinoColors.label.resolveFrom(context),
      fontSize: 16,
      letterSpacing: 0,
    );
    return PopScope(
      canPop: !_saving,
      child: CupertinoAlertDialog(
        title: Text(translate('Add favorite device')),
        content: Column(children: [
          const SizedBox(height: 12),
          CupertinoTextField(
            controller: _id,
            enabled: !_saving,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            placeholder: translate('Enter device ID'),
            style: style,
            inputFormatters: [IDTextInputFormatter()],
            suffixMode: OverlayVisibilityMode.editing,
            suffix: _clearButton(_id),
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 8),
          CupertinoTextField(
            controller: _alias,
            enabled: !_saving,
            placeholder: translate('Note name (optional)'),
            style: style,
            suffixMode: OverlayVisibilityMode.editing,
            suffix: _clearButton(_alias),
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Semantics(
                liveRegion: true,
                child: Text(translate(error),
                    style: TextStyle(
                        color: CupertinoColors.systemRed.resolveFrom(context))),
              ),
            ),
        ]),
        actions: [
          CupertinoDialogAction(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(translate('Cancel')),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: _canSave ? _submit : null,
            child: Text(translate('Add')),
          ),
        ],
      ),
    );
  }
}
