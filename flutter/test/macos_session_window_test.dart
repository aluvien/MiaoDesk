import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' show kMacOSPermChannel;
import 'package:flutter_hbb/desktop/pages/macos_session_window.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'showing a hidden remote engine requests native visibility verification',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const multi = MethodChannel('mixin.one/flutter_multi_window');
    final calls = <String>[];
    for (final channel in [multi, kMacOSPermChannel]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final window = WindowController.fromWindowId(1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await showMacOSRemoteWindow(window);
    expect(calls, ['show', 'resumeVisibleSession']);
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await showMacOSRemoteWindow(window);
    expect(calls, ['show']);
  });

  testWidgets('a stationary pointer can restore only the exposed remote canvas',
      (tester) async {
    void enter(PointerEnterEvent event) {}
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(children: [
      Positioned.fill(child: MouseRegion(onEnter: enter)),
      const Positioned(
          left: 0, top: 0, width: 160, height: 50, child: TextField()),
    ]))));
    final context = tester.element(find.byType(Scaffold));
    bool allows(Offset point) =>
        macOSPointerTargetsCanvas(context, point, enter);
    expect(allows(const Offset(300, 200)), isTrue);
    expect(allows(const Offset(30, 20)), isFalse);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(allows(const Offset(300, 200)), isFalse);
  });
}
