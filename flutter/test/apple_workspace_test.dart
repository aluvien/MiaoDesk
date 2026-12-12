import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/mac_workspace_style.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/common/widgets/apple_device_badge.dart';
import 'package:flutter_hbb/mobile/widgets/ios_workspace_style.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  testWidgets(
      'Desktop toolbar reveals a label on hover and keeps a 32pt target',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: Center(
      child: macTool(Icons.menu_rounded, 'Menu', () => taps++),
    ))));
    final button = find.byType(IconButton);
    expect(tester.getSize(button), const Size.square(32));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Menu'), findsOneWidget);
    await tester.tap(button);
    expect(taps, 1);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('Device filter aligns to the card edge and keeps a 44pt tap area',
      (tester) async {
    var taps = 0;
    Widget page(bool devices) => MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 420,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: IosWorkspaceStyle.gutter),
                        child: Column(children: [
                          IosWorkspaceHeader(devices ? '可控设备' : '开始协助',
                              trailing: devices
                                  ? IosDeviceFilterButton(
                                      label: '全部设备', onTap: () => taps++)
                                  : null),
                          const SizedBox(
                              key: Key('card'),
                              width: double.infinity,
                              height: 79),
                        ]))))));
    await tester.pumpWidget(page(true));
    final title = tester.getTopLeft(find.text('可控设备'));
    final button = tester.getRect(find.byType(IosDeviceFilterButton));
    expect(button.right, tester.getRect(find.byKey(const Key('card'))).right);
    expect(button.height, 44);
    final pill = tester.getRect(find
        .descendant(
            of: find.byType(IosDeviceFilterButton),
            matching: find.byType(Container))
        .last);
    expect(pill.right, button.right);
    expect(pill.size, const Size(97, 27));
    expect(pill.center.dy, button.center.dy);
    expect(tester.widget<Text>(find.text('全部设备')).style!.fontSize, 13);
    await tester.tapAt(button.bottomRight - const Offset(4, 3));
    expect(taps, 1);
    await tester.pumpWidget(page(false));
    expect(tester.getTopLeft(find.text('开始协助')), title);
  });

  testWidgets('Platform badges expose the actual system even for offline peers',
      (tester) async {
    const systems = ['Mac OS', 'Windows', 'iOS', 'Android', 'Linux', 'unknown'];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      for (final system in systems)
        AppleDeviceBadge(platform: system, online: false),
    ]))));
    for (final system in systems) {
      expect(find.bySemanticsLabel(system), findsOneWidget);
    }
    expect(find.byIcon(Icons.devices_other_outlined), findsOneWidget);
  });
}
