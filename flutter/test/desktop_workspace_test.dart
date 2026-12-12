import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/home_overview.dart';
import 'package:flutter_hbb/desktop/widgets/home_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

const labels = {
  'My devices': '我的设备',
  'All devices': '全部设备',
  'Remote assistance': '远程协助',
  'Start assistance': '开始协助',
  'Favorite devices': '收藏设备',
  'Manage devices': '管理设备',
  'Settings': '设置',
};

void main() {
  testWidgets('desktop workspace routes devices, assistance and favorites',
      (tester) async {
    final out = Platform.environment['RD_WORKSPACE_SCREENSHOTS'];
    final font = Platform.environment['RD_WORKSPACE_FONT'];
    final iconFont = Platform.environment['RD_WORKSPACE_ICON_FONT'];
    final cjk = out != null && font != null;
    String l(String k) => cjk ? labels[k] ?? k : k;
    String t(String en, String zh) => cjk ? zh : en;
    if (cjk) {
      await tester.runAsync(() async {
        final loader = FontLoader('WorkspacePreview');
        loader.addFont(File(font)
            .readAsBytes()
            .then((data) => ByteData.sublistView(data)));
        await loader.load();
      });
    }
    if (out != null && iconFont != null) {
      await tester.runAsync(() async {
        final loader = FontLoader('MaterialIcons');
        loader.addFont(File(iconFont)
            .readAsBytes()
            .then((data) => ByteData.sublistView(data)));
        await loader.load();
      });
    }
    final key = GlobalKey();
    final inputs = <String>[];
    String remoteId = '';
    var destination = HomeDestination.devices;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(920, 680);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget devices(bool favoritesOnly, StateSetter change) {
      if (favoritesOnly) {
        return Center(child: Text(t('No favorite devices', '暂无收藏设备')));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
        children: [
          WorkspaceDeviceSection(title: t('This device', '本机'), rows: [
            WorkspaceDeviceRow(
              name: 'Demo Mac',
              detail: t('This device', '本机'),
              action: IconButton(
                icon: const Icon(Icons.chevron_right, size: 18),
                onPressed: () =>
                    change(() => destination = HomeDestination.assist),
              ),
            ),
          ]),
          WorkspaceDeviceSection(title: t('Recent sessions', '最近连接'), rows: [
            WorkspaceDeviceRow(
              name: 'Demo Windows',
              detail: t('Recent sessions · 700001', '最近连接 · 700001'),
              action: TextButton(
                onPressed: () => inputs.add('700001'),
                child: Text(t('Connect', '连接')),
              ),
            ),
          ]),
        ],
      );
    }

    final assistPage = WorkspaceAssistance(
      localDevice: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            dense: true,
            leading: const Icon(Icons.desktop_windows_outlined,
                color: Color(0xFF2468DF)),
            title: Text(t('Your desktop', '你的桌面')),
          ),
          Row(children: [
            Expanded(
              child: DesktopHomeDeviceCard(
                label: 'ID',
                copyLabel: t('Copy', '复制'),
                onCopy: () => inputs.add('copy'),
                idField: const Text('123 456 789'),
              ),
            ),
            Expanded(
                child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t('One-time password', '一次性密码')),
                    Row(children: [
                      const Expanded(child: Text('••••••')),
                      IconButton(
                        tooltip: t('Copy', '复制'),
                        icon: const Icon(Icons.content_copy_outlined, size: 16),
                        onPressed: () => inputs.add('copy password'),
                      ),
                      IconButton(
                        tooltip: t('Refresh', '刷新'),
                        icon: const Icon(Icons.refresh, size: 18),
                        onPressed: () => inputs.add('refresh'),
                      ),
                    ]),
                  ]),
            )),
          ]),
          DesktopHomeNotice(
            title: t('Permissions', '权限'),
            content: t('Allow screen recording to share your desktop.',
                '允许屏幕录制后，对方才能看到你的桌面。'),
            actions: [
              TextButton(
                onPressed: () => inputs.add('configure'),
                child: Text(t('Configure', '配置')),
              ),
            ],
          ),
        ]),
      ),
      remoteDevice: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('Control Remote Desktop', '控制远程桌面'),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
          const SizedBox(height: 12),
          TextField(
            onChanged: (value) => remoteId = value,
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              hintText: t('Enter remote ID', '输入对方 ID'),
            ),
          ),
          const SizedBox(height: 13),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            SizedBox(
              height: 34,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2468DF),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6)),
                ),
                onPressed: () => inputs.add(remoteId),
                child: Text(t('Connect', '连接')),
              ),
            ),
            IconButton(
              tooltip: t('Advanced', '高级'),
              icon: const Icon(Icons.more_horiz),
              onPressed: () => inputs.add('advanced'),
            ),
          ]),
        ]),
      ),
    );

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: cjk ? 'WorkspacePreview' : null,
        dividerColor: const Color(0xFFE5E7EC),
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2468DF)),
      ),
      home: Scaffold(
          body: RepaintBoundary(
        key: key,
        child: StatefulBuilder(
            builder: (context, change) => DesktopWorkspace(
                  destination: destination,
                  onNavigate: (next) => change(() => destination = next),
                  label: l,
                  onSettings: () => inputs.add('settings'),
                  onManage: destination == HomeDestination.devices
                      ? () => change(() => destination = HomeDestination.manage)
                      : null,
                  status: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(t('●  Preview · demo data', '●  界面预览 · 演示数据'),
                          style: const TextStyle(
                              color: Colors.blueGrey, fontSize: 12)),
                    ),
                  ),
                  body: switch (destination) {
                    HomeDestination.devices => devices(false, change),
                    HomeDestination.favorites => devices(true, change),
                    HomeDestination.assist => assistPage,
                    HomeDestination.manage => Text(l('Manage devices')),
                  },
                )),
      )),
    ));

    Future<void> capture(String name) async {
      if (out == null) return;
      await tester.runAsync(() async {
        final layer =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await layer.toImage(pixelRatio: 2);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await Directory(out).create(recursive: true);
        await File('$out/$name.png').writeAsBytes(png.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.pumpAndSettle();
    expect(find.text('Demo Mac'), findsOneWidget);
    await capture('desktop-devices');
    await tester.tap(find.text(t('Connect', '连接')));
    await tester.tap(find.byTooltip(l('Settings')));
    await tester.tap(find.byTooltip(l('Manage devices')));
    await tester.pumpAndSettle();
    expect(find.text(l('Manage devices')), findsNWidgets(2));
    await tester.tap(find.text(l('Start assistance')));
    await tester.pumpAndSettle();
    expect(find.text('123 456 789'), findsOneWidget);
    await capture('desktop-assistance');
    await tester.enterText(find.byType(TextField), '987654');
    await tester.tap(find.text(t('Connect', '连接')));
    await tester.tap(find.text(t('Configure', '配置')));
    await tester.tap(find.byTooltip(t('Advanced', '高级')));
    await tester.tap(find.text(l('Favorite devices')));
    await tester.pumpAndSettle();
    expect(find.text(t('No favorite devices', '暂无收藏设备')), findsOneWidget);
    expect(inputs, ['700001', 'settings', '987654', 'configure', 'advanced']);
    expect(tester.takeException(), isNull);
  });
}
