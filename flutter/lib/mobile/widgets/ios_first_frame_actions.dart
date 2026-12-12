import 'dart:async';

import 'package:flutter/material.dart';

import '../../common.dart';

class IosFirstFrameActions extends StatefulWidget {
  const IosFirstFrameActions({
    super.key,
    required this.onRefresh,
    required this.onClose,
  });

  final VoidCallback onRefresh;
  final VoidCallback onClose;

  @override
  State<IosFirstFrameActions> createState() => _IosFirstFrameActionsState();
}

class _IosFirstFrameActionsState extends State<IosFirstFrameActions> {
  late final Timer _timer;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 10), () {
      setState(() => _timedOut = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_timedOut) {
      return dialogButton('Cancel', onPressed: widget.onClose, isOutline: true);
    }
    return Wrap(
      alignment: WrapAlignment.end,
      children: [
        dialogButton('Disconnect', onPressed: widget.onClose, isOutline: true),
        dialogButton('Refresh', onPressed: widget.onRefresh),
      ],
    );
  }
}
