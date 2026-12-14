import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/pages/account_page.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  bool isDisableSettings({dynamic hint}) => true;
  @override
  bool isDisableAccount({dynamic hint}) => true;
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  testWidgets('Mobile feedback opens Issues without attaching user data',
      (tester) async {
    final mobile = isMobile;
    addTearDown(() => isMobile = mobile);
    isMobile = true;
    platformFFI.setBindingForTesting(_Binding());
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? url;
    messenger.setMockMethodCallHandler(channel, (call) async {
      url = call.arguments['url'];
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MobileAccountPage())));
    await tester.tap(find.text('Help and feedback'));
    await tester.pumpAndSettle();
    expect(url, 'https://github.com/aluvien/MiaoDesk/issues');
  });
}
