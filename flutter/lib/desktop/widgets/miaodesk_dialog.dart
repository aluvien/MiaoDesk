import 'package:flutter/material.dart';

Future<T?> showMiaoDesktopDialog<T>(BuildContext context,
        {required WidgetBuilder builder}) =>
    showDialog<T>(
      context: context,
      barrierColor: const Color(0x33000000),
      builder: builder,
    );

const _ink = Color(0xff252525);
const _accent = Color(0xff007aff);
const _buttonText = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500);

class MiaoDesktopDialog extends StatelessWidget {
  const MiaoDesktopDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.width = 392,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black54,
      elevation: 18,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x33000000), width: .5),
      ),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        namesRoute: true,
                        header: true,
                        child: Text(title,
                            style: const TextStyle(
                                color: _ink,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                height: 1.35)),
                      ),
                      const SizedBox(height: 12),
                      DefaultTextStyle.merge(
                        style: const TextStyle(
                            color: Color(0xff48484a),
                            fontSize: 12.5,
                            height: 1.45),
                        child: TextButtonTheme(
                          data: TextButtonThemeData(
                            style: TextButton.styleFrom(
                              foregroundColor: _accent,
                              minimumSize: const Size(0, 24),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              visualDensity: VisualDensity.standard,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: _buttonText,
                            ),
                          ),
                          child: content,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MiaoDesktopDialogButton extends StatelessWidget {
  const MiaoDesktopDialogButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextButton(
        autofocus: autofocus,
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: primary ? Colors.white : _ink,
          backgroundColor: primary ? _accent : const Color(0xffececec),
          disabledForegroundColor: const Color(0xffb2b2b2),
          disabledBackgroundColor: const Color(0xfff5f5f5),
          minimumSize: const Size(72, 24),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: _buttonText,
        ),
        child: Text(label),
      );
}
