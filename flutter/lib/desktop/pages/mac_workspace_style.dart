import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';

import '../../common.dart';

const macBlue = Color(0xff307fff);
const macLine = Color(0xffe9e9e9);

Widget macPanel(Widget child, {EdgeInsets padding = EdgeInsets.zero}) =>
    Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
            color: const Color(0xfffafafa),
            border: Border.all(color: macLine),
            borderRadius: BorderRadius.circular(5)),
        child: child);

Widget macButton(String label, VoidCallback? action,
        {double? width}) =>
    TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
            foregroundColor: const Color(0xff222222),
            backgroundColor: action == null
                ? const Color(0xfff3f3f3)
                : const Color(0xffeaeaea),
            disabledForegroundColor: const Color(0xffafafaf),
            minimumSize: Size(width ?? 0, 24),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            textStyle:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        child: Text(translate(label)));

Widget macSwitch(bool value, ValueChanged<bool>? change) => SizedBox(
    width: 36,
    height: isMacOS ? 20 : 19,
    child: Transform.scale(
        scaleX: isMacOS ? 59 / 51 : 1,
        child: FittedBox(
            fit: isMacOS ? BoxFit.fill : BoxFit.contain,
            child: CupertinoSwitch(
                value: value,
                onChanged: change,
                activeColor: const Color(0xff007aff)))));

Widget macTool(IconData icon, String name, VoidCallback? onPressed,
        {double size = 18, Widget? artwork}) =>
    Tooltip(
        message: translate(name),
        waitDuration: const Duration(milliseconds: 350),
        child: SizedBox.square(
            dimension: 32,
            child: IconButton(
                onPressed: onPressed,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                visualDensity: VisualDensity.standard,
                splashRadius: artwork == null ? 15 : 18,
                hoverColor: artwork == null ? const Color(0x15000000) : const Color(0x10000000),
                highlightColor: const Color(0x25000000),
                icon: artwork ?? Icon(icon, size: size,
                    color: onPressed == null ? Colors.black26 : const Color(0xff656565)))));

Widget macLabel(String key,
        {double size = 14,
        FontWeight weight = FontWeight.w400,
        Color color = const Color(0xff1b1b1b)}) =>
    Text(translate(key),
        style: TextStyle(fontSize: size, fontWeight: weight, color: color));
